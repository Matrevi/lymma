"""登录会话内的 Lymma HTTPS 服务。只绑定指定私网地址。"""
import argparse
import hashlib
import ipaddress
import json
import logging
import os
import re
import plistlib
import shutil
import socket
import sqlite3
import ssl
import subprocess
import sys
import tempfile
import time
import uuid
from http.client import HTTPSConnection
from importlib.metadata import version
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOME = Path.home() / 'Library/Application Support/Lymma/LAN'
PORT = 18443
LABEL = 'org.lymma.lan'
PLIST = Path.home() / 'Library/LaunchAgents' / (LABEL + '.plist')
DOMAIN = f'gui/{os.getuid()}'
TOOL = next((p for p in ['/opt/homebrew/opt/openssl/bin/openssl', '/usr/local/opt/openssl/bin/openssl']
             if Path(p).is_file()), None)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def address(interface):
    require(re.fullmatch(r'en[0-9]+', interface), '请指定 Mac 局域网网卡')
    ip = ipaddress.ip_address(subprocess.check_output(['ipconfig', 'getifaddr', interface], text=True).strip())
    require(any(ip in ipaddress.ip_network(net) for net in ['192.168.0.0/16', '10.0.0.0/8', '172.16.0.0/12']),
            '请连接可信局域网')
    return str(ip)


def verify_permissions(path):
    info = path.stat()
    require(not path.is_symlink() and info.st_uid == os.getuid() and not info.st_mode & 0o077,
            '运行目录或配置权限不正确')


def check_port(host):
    with socket.socket() as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind((host, PORT))


def doctor(host):
    require(TOOL, '需要 OpenSSL 3')
    with sqlite3.connect(':memory:') as db:
        db.execute('CREATE VIRTUAL TABLE test USING fts5(body)')
    lock = (ROOT / 'services/runtime/requirements.lock').read_text()
    for package, pinned in re.findall(r'^([\w-]+)==(\S+)', lock, re.M):
        require(version(package) == pinned, '请同步依赖锁 ' + package)
    check_port(host)
    print('Python', sys.version.split()[0], '依赖锁、FTS5、TLS 工具和私网端口可用')


def verify_tls(host):
    require(TOOL, '需要 OpenSSL 3')
    verify_permissions(HOME / 'server.key')
    require(json.loads((HOME / 'server.json').read_text())['host'] == host, '地址变化，请停服并轮换证书')
    subprocess.run([TOOL, 'verify', '-x509_strict', '-CAfile', 'root.pem', '-verify_ip', host, 'server.pem'],
                   check=True, cwd=HOME, capture_output=True)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(HOME / 'server.pem', HOME / 'server.key')


def prepare(host):
    HOME.mkdir(parents=True, mode=0o700, exist_ok=True)
    verify_permissions(HOME)
    config = HOME / 'server.json'
    if config.exists():
        verify_tls(host)
        return
    require(TOOL, '需要 OpenSSL 3')
    with tempfile.TemporaryDirectory(dir=HOME) as folder:
        def run(*args):
            subprocess.run([TOOL, *args], check=True, cwd=folder, capture_output=True)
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
    config.write_text(json.dumps({'host': host, 'serverID': str(uuid.uuid4())}))
    verify_tls(host)


def status(host):
    verify_tls(host)
    con = HTTPSConnection(host, PORT, context=ssl.create_default_context(cafile=str(HOME / 'root.pem')), timeout=2)
    try:
        con.request('GET', '/livez')
        result = con.getresponse()
        require(result.status == 200 and json.loads(result.read(512)) == {'service': 'lymma-lan', 'version': 1},
                '服务身份不符')
    finally:
        con.close()


def serve(host):
    import uvicorn
    from services.runtime.lan import create_lan_app
    prepare(host)
    check_port(host)
    credentials = HOME / 'provider.json'
    if credentials.exists():
        verify_permissions(credentials)
        config = json.loads(credentials.read_text())
    else:
        config = {key: value for key, value in os.environ.items() if key.startswith('LYMMA_LLM_')}
    logging.basicConfig(level=logging.INFO, format='%(asctime)s %(message)s')
    app = create_lan_app(HOME / 'data', config=config)
    uvicorn.run(app, host=host, port=PORT, access_log=False, log_level='warning', proxy_headers=False,
                ssl_certfile=str(HOME/'server.pem'), ssl_keyfile=str(HOME/'server.key'),
                limit_concurrency=24, timeout_keep_alive=5, ws='none')


def login_job(py, bundle, interface):
    return dict(Label=LABEL, RunAtLoad=True, KeepAlive={'SuccessfulExit': False}, ThrottleInterval=30,
                WorkingDirectory=str(bundle), StandardOutPath=str(HOME/'service.log'),
                StandardErrorPath=str(HOME/'service.log'),
                ProgramArguments=[str(py), '-B', '-m', 'tools.lan.server', 'serve', '--interface', interface])


def stop():
    verify_permissions(PLIST)
    job = plistlib.loads(PLIST.read_bytes())
    require(job.get('Label') == LABEL and job.get('ProgramArguments', [None])[0] == str(HOME/'venv/bin/python'),
            '任务归属不符')
    target = DOMAIN + '/' + LABEL
    if subprocess.run(['launchctl', 'print', target], capture_output=True).returncode == 0:
        subprocess.run(['launchctl', 'bootout', target], check=True)
    PLIST.unlink()


def start(host, interface):
    doctor(host)
    prepare(host)
    check = subprocess.run(['launchctl', 'print', f'gui/{os.getuid()}/{LABEL}'], capture_output=True)
    require(check.returncode != 0, '已有服务，请先核对实例')
    env = HOME / 'venv'
    py = env / 'bin/python'
    if not py.exists():
        subprocess.run([sys.executable, '-m', 'venv', str(env)], check=True)
    subprocess.run([str(py), '-m', 'pip', 'install', '-q', '--disable-pip-version-check',
                    '--only-binary=:all:', '--require-hashes', '-r', str(ROOT / 'services/runtime/requirements.lock')],
                   check=True)
    sources = {'services/community': 'service store routes seeds',
               'services/inference': 'service routes provider agent_routes agent_service agent_store agent_guardrail',
               'services/runtime': '__init__ lan lan_identity', 'services/sync': 'replays', 'tools/lan': 'server'}
    files = [Path(folder, name + '.py') for folder, names in sources.items() for name in names.split()]
    digest = hashlib.sha256()
    for file in files:
        digest.update((ROOT / file).read_bytes())
    bundle = HOME / ('runtime-' + digest.hexdigest()[:16])
    for file in files:
        target = bundle / file
        if target.exists():
            require(target.read_bytes() == (ROOT / file).read_bytes(), '运行副本内容不符')
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / file, target)
    PLIST.parent.mkdir(exist_ok=True, parents=True)
    with PLIST.open('xb') as file:
        plistlib.dump(login_job(py, bundle, interface), file)
    try:
        subprocess.run(['launchctl', 'bootstrap', DOMAIN, str(PLIST)], check=True)
    except subprocess.CalledProcessError:
        PLIST.unlink()
        raise
    for _ in range(40):
        try:
            status(host)
            print('用户域 Lymma LAN v1 HTTPS 通过', bundle.name)
            return
        except OSError:
            time.sleep(.4)
    subprocess.run(['launchctl', 'remove', LABEL], capture_output=True)
    raise ValueError('HTTPS 存活验证失败，请核对服务日志')


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('serve', 'start', 'stop', 'status', 'doctor', 'pair', 'member', 'probe', 'configure'))
    parser.add_argument('--interface', default=os.getenv('INTERFACE') or 'en0')
    args = parser.parse_args()
    if args.action == 'stop':
        stop()
        return
    host = address(args.interface)
    if args.action == 'doctor':
        doctor(host)
    elif args.action == 'serve':
        serve(host)
    elif args.action == 'start':
        start(host, args.interface)
    else:
        verify_permissions(HOME)
        status(host)
        if args.action == 'member':
            from services.runtime.lan_identity import create_member
            create_member(HOME / 'data', os.getenv('MEMBER', ''))
            print('合成成员已就绪')
        elif args.action == 'configure':
            from tools.lan.pair import configure
            configure(HOME, os.getenv('DEVICE'), os.getenv('BUNDLE'))
        elif args.action == 'pair':
            from tools.lan.pair import pair
            pair(HOME, os.getenv('DEVICE'), os.getenv('BUNDLE'), os.getenv('MEMBER'))
        elif args.action == 'probe':
            from tools.lan.pair import probe
            probe(HOME, os.getenv('DEVICE'), os.getenv('BUNDLE'))
        else:
            print('Lymma LAN v1 HTTPS 在线，端口', PORT)


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error) if isinstance(error, ValueError) else '启动或配对失败，请核对端口、证书和设备连接')
