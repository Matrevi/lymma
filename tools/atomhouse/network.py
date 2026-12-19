"""独立的 AtomHouse 跨网络联测。首次创建与常规发布分离。"""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile

from . import deploy, device_site, showcase
from .deploy import WORKSPACE, cli, require
from .showcase import digest, dump

APP = 'lymmalink'
NAME = 'Lymma Link'
TARGET = ('-w', WORKSPACE, '-a', APP)
FLAGS = (*TARGET, '-s', APP)
URL = f'https://{WORKSPACE}-{APP}.web.atomhouse.cn/'
TABLES = {**showcase.TABLES, 'replays': (['owner_id', 'run_id', 'counts'], ['owner_id', 'run_id'])}
MARKER = b'<title>Lymma Link</title>'


def target(create=False):
    info = deploy.workspace(owner_only=create)
    app = next((item for item in info['apps'] if item['app'] == APP), None)
    if app is None:
        require(create, '先由所有者创建私有联测应用')
        tables = [dict(name=name, primary_key=keys, columns=[
            dict(name=c, type='INTEGER' if c == 'seq' else 'VARCHAR', nullable=False) for c in columns])
                  for name, (columns, keys) in TABLES.items()]
        cli('app', 'create', NAME, '--slug', APP, *TARGET[:2], '--description',
            'Lymma 内部跨网络测试，仅合成数据', '--json', dump(dict(tables=tables)))
        result = cli('app', 'update', *TARGET, '--requests-open', 'false')
        require(result.get('requests_open') is False, '未确认关闭访问申请')
        return target(True)
    require(app['workspace'] == WORKSPACE and app['name'] == NAME and not app.get('requests_open'),
            '联测应用不符')
    showcase.check_schema(TARGET, TABLES)
    sites = cli('site', 'status', *TARGET)['sites']
    if not sites and create:
        cli('site', 'publish', *TARGET, '--slug', APP, '--title', NAME, '--index-file', 'index.html')
        sites = cli('site', 'status', *TARGET)['sites']
    require(len(sites) == 1 and sites[0]['slug'] == APP, '私有站点不符')
    if create:
        device_site.status(FLAGS, URL)
        print('已确认私有站点', URL)


def build():
    records, _, engine = showcase.build()
    template = Path(__file__).with_suffix('.js').read_text()
    require(template.count('__ENGINE__') == template.count('__REVISION__') == 1, '联测模板不符')
    code = template.replace('__ENGINE__', engine)
    revision = digest(code)
    require(len(code.encode()) < 256 * 1024, '函数超限')
    return records, revision, code.replace('__REVISION__', revision)


def page(revision):
    text = Path(__file__).with_suffix('.html').read_text()
    # 两个私有页面共享同一套平台 CSRF 选择和合成包校验。
    device = Path(__file__).with_name('device').joinpath('index.html').read_text()
    start = device.index('function readCookie(')
    helpers = device[start:device.index('async function request(', start)]
    require(text.count('__SITE_HELPERS__') == 1 and 'function packet(' in helpers, '联测解码器不符')
    text = text.replace('__SITE_HELPERS__', helpers)
    require(text.count('__REVISION__') == 1 and MARKER in text.encode() and
            not any(k in text for k in ('atomhouse_sess_', 'atomhouse_app_', '<script src=')), '页面不符')
    return text.replace('__REVISION__', revision).encode()


def call(body, path=None):
    args = ('test', 'relay', '--file', str(path)) if path else ('call', 'relay')
    response = cli('fn', *args, *TARGET, '--method', 'POST', '--body', dump(body))
    require(response['status'] == 200 and (not path or response['dry_run'] and
            not response['suppressed_writes']), '函数预检或调用失败')
    return response['body']


def check_anonymous():
    url = f'{deploy.ORIGIN}/api/v1/workspaces/{WORKSPACE}/apps/{APP}/fn/relay'
    status = subprocess.check_output(['curl', '-q', '-sS', '--max-time', '12', '-o', os.devnull,
                                      '-w', '%{http_code}', url], timeout=15)
    require(status in (b'401', b'403'), '未确认匿名访问被拒')


def release(mode):
    require(mode in ('check', 'apply', 'verify'), '未知联测操作')
    records, revision, source = build()
    html = page(revision)
    target()
    device_site.publish_page('verify' if mode == 'verify' else 'check', html, FLAGS, URL, MARKER)
    funcs = cli('fn', 'list', *TARGET)['functions']
    require(all(f['name'] == 'relay' and f['method'] == 'post' and not f['ai_tool'] and
                re.fullmatch(r'Lymma link [0-9a-f]{20}', f['ai_tool_description'] or '')
                for f in funcs), '函数清单不符')
    expected = dict(environment='link', revision=revision, count=33, cards=12, questions=24)
    probe = dict(action='health')
    current = call(probe) if funcs else None
    if funcs:
        require(current.get('environment') == 'link' and re.fullmatch('[0-9a-f]{20}', current.get('revision',''))
                and 'error' not in current, '现有联测函数状态异常')
        check_anonymous()

    def stories():
        filters = [dict(column='edition', op='eq', value=records[0]['edition'])]
        result = cli('table', 'read', 'stories', *TARGET, '--limit', '40', '--count',
                     '--filters', dump(filters))
        require(not result['truncated'] and result['total'] == len(result['rows']), '内容截断')
        return sorted(result['rows'])

    saved = stories()
    if not saved and mode == 'check':
        subprocess.run(['node', '--check', '-'], input=source.encode(), check=True, timeout=10)
        print(APP, '待追加合成故事，发布时先回读并模拟')
        return
    if mode == 'apply':
        require(cli('app', 'update', *TARGET, '--requests-open', 'false').get('requests_open') is False,
                '未确认关闭访问申请')
        if not saved:
            cli('table', 'insert', 'stories', *TARGET, '--json', dump(records))
            saved = stories()
    require(saved == sorted([r['edition'],r['story'],r['payload']] for r in records), '故事回读不符')
    if mode != 'verify':
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'relay.js'
            path.write_text(source)
            require(call(probe, path) == expected, '模拟预检未通过')
            if mode == 'check':
                print(APP, revision, '预检通过', '版本一致' if current == expected else '函数待更新')
                return
            if current != expected:
                cli('fn', 'deploy', 'relay', *TARGET, '--file', str(path), '--method', 'post',
                    '--no-ai-tool', '--description', 'Lymma link ' + revision)
                current = call(probe)
                check_anonymous()
    require(current == expected, '线上联测函数漂移')
    view = call(dict(action='read'))
    require(view.get('revision') == revision and isinstance(view.get('seq'), int) and
            re.fullmatch(r'd[0-9a-f]{24}', view.get('view', {}).get('me','')), '共享状态不可用')
    if mode == 'apply':
        device_site.publish_page('apply', html, FLAGS, URL, MARKER)
    print(APP, revision, '已核对云端函数、故事与个人视图', URL)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['provision','check','apply','verify'], nargs='?', default='check')
    mode = parser.parse_args().mode
    if mode == 'provision':
        target(True)
    else:
        release(mode)
