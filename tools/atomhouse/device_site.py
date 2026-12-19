"""预发布私有站点。仅管理已创建的单文件合成联测页面。"""
from pathlib import Path
import subprocess
import tempfile

from .core_release import TARGET, build, cli, require
from .deploy import execute

SITE = 'lymmadevice'
URL = 'https://hbi2cm7g-lymmadevice.web.atomhouse.cn/'
FLAGS = (*TARGET, '-s', SITE)


def source():
    html = Path(__file__).with_name('device').joinpath('index.html').read_text(encoding='utf-8')
    require(html.count('__REVISION__') == 1 and 'atomhouse_sess_' not in html and
            'atomhouse_app_' not in html and '<script src=' not in html, '核对页面模板')
    return html.replace('__REVISION__', build()[0])


def status(flags=FLAGS, url=URL):
    info = cli('site', 'status', *flags)
    require(len(info['sites']) == 1 and len(info['checks']) == 1 and info['checks'][0]['ok'],
            '请先核对私有站点检查结果')
    site = info['sites'][0]
    require(site['slug'] == flags[-1] and site['url'] == url and site['index_file'] == 'index.html'
            and site['enabled'] and site['file_count'] in (0, 1), '站点配置不符')
    verify = subprocess.run(['curl', '-q', '-sS', '--max-time', '12', '-o', '/dev/null',
                             '-w', '%{http_code} %{redirect_url}', url], capture_output=True, timeout=15)
    require(verify.returncode == 0 and verify.stdout.startswith(b'303 https://atomhouse.cn/api/v1/site-auth?'),
            '匿名未被引导至登录页，停止')
    return site['file_count']


def download(path, flags=FLAGS):
    result = execute('site', 'download', 'index.html', *flags, '--out', str(path))
    require(result.returncode == 0, '无法回读联测页面')
    return path.read_bytes()


def publish(mode):
    publish_page(mode, source().encode(), FLAGS, URL, b'<title>Lymma')


def publish_page(mode, content, flags, url, marker):
    require(mode in ('check', 'apply', 'verify'), '未知站点操作')
    with tempfile.TemporaryDirectory() as folder:
        previous = download(Path(folder) / 'remote.html', flags) if status(flags, url) else None
        if previous == content:
            print('联测页面与版本一致，登录检查通过')
            return
        require(previous is None or marker in previous, '站点包含未知页面，停止')
        if mode == 'check':
            print('待更新私有联测页面')
            return
        require(mode == 'apply', '联测页面版本不符')
        file = Path(folder) / 'index.html'
        file.write_bytes(content)
        cli('site', 'upload', 'index.html', *flags, '--file', str(file))
        require(status(flags, url) == 1 and download(Path(folder) / 'verify.html', flags) == content, '联测页面回读不符')
        print('私有联测页面已更新，匿名访问仍需登录')
