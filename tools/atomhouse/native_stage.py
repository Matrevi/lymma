"""受控 Mac 上的私有合成测试网关。每个写操作需显式子命令。"""
import argparse
import base64
import hashlib
import ipaddress
import json
import os
import ssl
import time
from http.client import HTTPSConnection
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from .deploy import WORKSPACE, cli, require

APP = 'lymmanativeqa'
TARGET = ('-w', WORKSPACE, '-a', APP)
HOME = Path.home() / 'Library/Application Support/Lymma/NativeQA'
PORT = 18443
LABEL = 'org.lymma.nativeqa.manual'
ROOT = Path(__file__).resolve().parents[2]


def inspect():
    require(cli('whoami', '--no-upgrade')['base_url'] == 'https://atomhouse.cn', '平台不符')
    workspace = cli('workspace', 'info', *TARGET[:2], '--no-upgrade')
    require(workspace['workspace']['role'] == 'owner' and not workspace['workspace']['read_only'], '工作区不符')
    return next((a for a in workspace['apps'] if a['app'] == APP), None)


def verify():
    app = inspect()
    require(app and app['name'] == 'Lymma Native QA', '应用不符')
    tables = cli('table', 'list', *TARGET)['tables']
    require([t['name'] for t in tables] == ['replays'], '应用应只有一张表')
    table = cli('table', 'describe', 'replays', *TARGET)
    require([c['name'] for c in table['columns']] == ['owner_id','run_id','snapshot','replica']
            and all(c['type_name'] == 'VARCHAR' and not c['nullable'] for c in table['columns'])
            and table['primary_key'] == ['owner_id','run_id'], '云端表结构不符')
    role = next(r for r in cli('app', 'role', 'list', *TARGET)['roles'] if r['name'] == 'member')
    require(not role['covers_every_table'] and role['tables'] == [
            {'can_read': True, 'can_write': True, 'table_name': 'replays'}], '应用角色范围不符')
    require(not cli('site', 'status', *TARGET)['sites'], '存储应用不允许站点')
    print('专用表、主键、凭据角色及无站点约束通过')


def provision():
    if inspect():
        verify()
        return
    require(not (HOME / 'service.token').exists(), '已有服务端配置')
    request = dict(machine_credential={'name':'lymma-native-gateway','role':'member'}, tables=[dict(
        name='replays', columns=[dict(name=k, type='VARCHAR', nullable=False)
        for k in ['owner_id','run_id','snapshot','replica']], primary_key=['owner_id','run_id'])])
    result = cli('app','create','Lymma Native QA','--slug',APP,*TARGET[:2],
                 '--description','Lymma 原生测试网关专用 · 仅合成数据','--json',json.dumps(request))
    token = result['machine_credential']['secret']
    require(token.startswith('atomhouse_app_'), '没有取得应用凭据')
    with (HOME / 'service.token').open('x') as file:
        file.write(token)
    cli('app','update',*TARGET,'--requests-open','false')
    verify()


def address():
    ip = ipaddress.ip_address(subprocess.check_output(['ipconfig','getifaddr','en0'], text=True).strip())
    require(any(ip in ipaddress.ip_network(net) for net in ['192.168.0.0/16','10.0.0.0/8','172.16.0.0/12']),
            '请连接专用局域网后再运行')
    return str(ip)


def prepare():
    verify()
    host = address()
    config = HOME / 'server.json'
    if config.exists():
        require(json.loads(config.read_text()) == {'host':host}, '地址变化，请先停止并轮换本机证书')
        return
    tool = next((p for p in ['/opt/homebrew/opt/openssl/bin/openssl','/usr/local/opt/openssl/bin/openssl']
                 if Path(p).is_file()), None)
    require(tool, '需要 OpenSSL 3')
    with tempfile.TemporaryDirectory(dir=HOME) as folder:
        def run(*args):
            subprocess.run([tool,*args], check=True, cwd=folder, capture_output=True)
        run('req','-x509','-newkey','ec','-pkeyopt','ec_paramgen_curve:P-256','-nodes','-days','30',
            '-keyout','root.key','-out','root.pem','-subj','/CN=Lymma isolated testing root',
            '-addext','subjectKeyIdentifier=hash','-addext','basicConstraints=critical,CA:TRUE,pathlen:0','-addext','keyUsage=critical,keyCertSign,cRLSign')
        run('req','-new','-newkey','ec','-pkeyopt','ec_paramgen_curve:P-256','-nodes','-keyout','server.key',
            '-out','server.csr','-subj','/CN='+host)
        Path(folder,'server.ext').write_text('basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\n'
           'subjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid:always\nextendedKeyUsage=serverAuth\nsubjectAltName=IP:'+host+'\n')
        run('x509','-req','-in','server.csr','-CA','root.pem','-CAkey','root.key','-CAcreateserial',
            '-days','29','-extfile','server.ext','-out','server.pem')
        run('verify','-x509_strict','-CAfile','root.pem','-verify_ip',host,'server.pem')
        run('x509','-in','root.pem','-outform','DER','-out','root.der')
        for filename in ('server.pem','root.pem','root.der','server.key'):
            require(not (HOME / filename).exists(), '已有证书，停止覆盖')
            shutil.move(str(Path(folder,filename)),HOME / filename)
    config.write_text(json.dumps({'host':host}))
    print('私有证书已配置，未修改系统信任')


def serve():
    import uvicorn
    from services.community.native_gateway import application
    host = json.loads((HOME / 'server.json').read_text())['host']
    require(host == address(), '本机地址与服务证书不一致')
    uvicorn.run(application(HOME),host=host,port=PORT,access_log=False,log_level='warning',
                ssl_certfile=str(HOME/'server.pem'),ssl_keyfile=str(HOME/'server.key'),
                proxy_headers=False,limit_concurrency=12,timeout_keep_alive=5)


def start():
    prepare()
    check = subprocess.run(['launchctl','print',f'gui/{os.getuid()}/{LABEL}'],capture_output=True)
    require(check.returncode != 0, '本次登录已有服务，请先核对现有实例')
    env = HOME / 'gateway-venv'
    py = env / 'bin/python'
    if not py.exists():
        subprocess.run([sys.executable, '-m', 'venv', str(env)],check=True)
    subprocess.run([str(py),'-m','pip','install','-q','--disable-pip-version-check',
                    '--only-binary=:all:','--require-hashes','-r',str(ROOT / 'services/runtime/requirements.lock')],
                   check=True)
    # 仅交付网关必需源码。运行不依赖开发目录的当前分支。
    version = subprocess.check_output(['git','rev-parse','--short','HEAD'],text=True).strip()
    files = ('services/community/native_gateway.py','services/community/showcase.py',
                 'services/community/service.py',
                 'services/community/store.py','services/community/seeds.py','tools/atomhouse/native_stage.py',
                 'tools/atomhouse/deploy.py')
    fingerprint = hashlib.sha256()
    for file in files:
        fingerprint.update((ROOT / file).read_bytes())
    bundle = HOME / ('runtime-' + version + '-' + fingerprint.hexdigest()[:12])
    for file in files:
        (bundle / file).parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(ROOT / file, bundle / file)
    # 通过临时用户域任务运行，不安装开机自启文件。
    launch = 'import os,sys,runpy;os.chdir(sys.argv.pop(1));sys.path.insert(0,os.getcwd());runpy.run_module("tools.atomhouse.native_stage",run_name="__main__")'
    subprocess.run(['launchctl','submit','-l',LABEL,'-o',str(HOME/'gateway.log'),'-e',str(HOME/'gateway.log'),
                    '--',str(py),'-B','-c',launch,str(bundle),'serve'],check=True)
    context = ssl.create_default_context(cafile=str(HOME/'root.pem'))
    host = address()
    for _ in range(32):
        con = HTTPSConnection(host, PORT, context=context, timeout=2)
        try:
            con.request('GET','/livez')
            response = con.getresponse()
            if response.status == 200 and json.loads(response.read(256)) == {'environment':'lymma-native-qa'}:
                print('用户域服务 HTTPS 存活验证通过')
                return
        except OSError:
            pass
        finally:
            con.close()
        time.sleep(0.4)
    subprocess.run(['launchctl','remove',LABEL],capture_output=True)
    raise ValueError('服务未通过 HTTPS 存活检查，已请求停止')


def pair(device, bundle):
    from services.community.native_gateway import invite
    require(device and bundle, '请指定已核对的真机与 Bundle ID')
    host = address()
    require(json.loads((HOME / 'server.json').read_text())['host']==host, '地址已变化')
    with tempfile.TemporaryDirectory(dir=HOME) as folder:
        path = Path(folder) / 'lymma-native-qa.json'
        path.write_text(json.dumps({'host':host, 'invite':invite(HOME),
                                    'certificate':base64.b64encode((HOME/'root.der').read_bytes()).decode()}))
        subprocess.run(['xcrun','devicectl','device','copy','to','--device',device,'--source',str(path),
                        '--domain-type','appDataContainer','--domain-identifier',bundle,
                        '--destination','Library/Caches/'+path.name,'--timeout','30'],check=True,capture_output=True)
    print('已向指定测试应用下发公开证书和一次性合成用户邀请')


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=('verify','provision','prepare','start','serve','stop','pair'))
    parser.add_argument('--device')
    parser.add_argument('--bundle')
    arg = parser.parse_args()
    HOME.mkdir(mode=0o700,parents=True,exist_ok=True)
    require(not HOME.is_symlink() and not HOME.stat().st_mode & 0o077, '需要私有本地目录')
    if arg.action == 'pair':
        pair(arg.device,arg.bundle)
    elif arg.action == 'stop':
        subprocess.run(['launchctl','remove',LABEL],check=True)
    else:
        {'verify':verify,'prepare':prepare,'start':start,'serve':serve,'provision':provision}[arg.action]()


if __name__ == '__main__':
    try:
        main()
    except (OSError,KeyError,ValueError,subprocess.SubprocessError) as exc:
        print(str(exc) if type(exc) is ValueError else '执行失败，请核对本机和服务状态，不输出登录信息',file=sys.stderr)
        sys.exit(1)
