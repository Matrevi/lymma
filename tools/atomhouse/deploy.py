"""向固定的 AtomHouse 私有预发布应用更新知识卡。无参数时仅模拟。"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[2]
SEED = ROOT / 'docs/specs/community-seed-v1.md'
TEMPLATE = Path(__file__).with_name('knowledge.js')
WORKSPACE, APP, NAME = 'hbi2cm7g', 'lymmastage', 'knowledge'
TARGET = ('-w', WORKSPACE, '-a', APP)
CLI = Path(os.environ.get('ATOMHOUSE_CLI', '~/.codex/skills/atomhouse/scripts/atomhouse.mjs')).expanduser()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def parse_cards(markdown):
    cards = []
    for line in markdown.splitlines():
        if not line.startswith('| `know_'):
            continue
        fields = [v.strip() for v in line.strip('|').split('|')]
        require(len(fields) == 7 and all(fields), '种子表字段异常')
        key, category, muscle, title, credit, link, summary = fields
        require(re.fullmatch(r'`know_%02d_[a-z0-9_]+`' % (len(cards) + 1), key), '知识卡编号异常')
        require(re.fullmatch(r'<https://[^<>\s]+>', link), '来源必须使用 HTTPS')
        url = urlsplit(link[1:-1])
        require(url.netloc in {'www.bilibili.com', 'm.douyin.com', 'pubmed.ncbi.nlm.nih.gov',
                                'fe.xiaohongshu.com'}, '新增来源域名须审阅')
        cards.append(dict(id=key[1:-1], category=category, muscles=muscle.split('、'),
                          title=title, credit=credit, url=link[1:-1], summary=summary))
    require(len(cards) == 12, '知识卡数量变化，需重新核对规格')
    return cards


def build():
    cards = parse_cards(SEED.read_text(encoding='utf-8'))
    template = TEMPLATE.read_text(encoding='utf-8')
    require(template.count('__CARDS__') == template.count('__REVISION__') == 1, '模板占位符异常')
    payload = json.dumps(cards, ensure_ascii=False, separators=(',', ':'))
    revision = hashlib.sha256((template + payload).encode()).hexdigest()[:20]
    source = template.replace('__REVISION__', revision).replace('__CARDS__', payload)
    require(len(source.encode()) <= 256 * 1024, '函数体超出限制')
    return cards, revision, source


ORIGIN = 'https://atomhouse.cn'


def command(*args):
    # 官方 CLI 的环境令牌优先于命名账号，混用会把操作归到另一身份。
    require(not os.environ.get('ATOMHOUSE_TOKEN'), '请取消 ATOMHOUSE_TOKEN 并使用个人 CLI 登录')
    require(os.environ.get('ATOMHOUSE_BASE_URL', ORIGIN).rstrip('/') == ORIGIN, '平台地址不符')
    profile = os.environ.get('LYMMA_ATOMHOUSE_ACCOUNT', 'default')
    if '--account' in args:  # 既有隔离测试可显式选择临时配置
        index = args.index('--account')
        profile = args[index + 1]
        args = args[:index] + args[index + 2:]
    require(re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_-]{0,63}', profile), '本机账号配置名无效')
    return ['node', str(CLI), *args, '--base-url', ORIGIN, '--account', profile]


def execute(*args):
    return subprocess.run(command(*args), capture_output=True, timeout=35,
                          env={**os.environ, 'ATOMHOUSE_NO_AUTO_UPGRADE': '1'})


def cli(*args):
    result = execute(*args)
    require(result.returncode == 0, 'CLI 执行失败，请检查登录、网络与权限 ' + ' '.join(args[:2]))
    return json.loads(result.stdout)


def workspace(owner_only=False):
    login = cli('whoami', '--no-upgrade')
    require(login['base_url'] == ORIGIN, '平台地址不符')
    expected = os.environ.get('LYMMA_ATOMHOUSE_EXPECT')
    if expected is not None:
        require(expected and login.get('account', {}).get('atom_id') == expected, '当前原子 ID 与预期不符')
    info = cli('workspace', 'info', '-w', WORKSPACE, '--no-upgrade')
    ws = info['workspace']
    roles = ('owner',) if owner_only else ('owner', 'admin')
    require(ws['slug'] == WORKSPACE and ws['role'] in roles and ws['read_only'] is False,
            '需要目标工作区的可写权限 ' + ' / '.join(roles))
    return info


def check_target(owner_only=False):
    info = workspace(owner_only)
    require(any(a['app'] == APP and a['workspace'] == WORKSPACE and a['name'] == 'Lymma Staging'
                for a in info['apps']), '预发布应用不符')


def cases(cards):
    yield {}, dict(items=cards)
    first = cards[0]
    yield dict(category=first['category'], muscle=first['muscles'][0], q=first['title']), dict(items=[first])
    yield dict(q='lymma-absent'), dict(items=[])
    yield dict(q='x' * 65), dict(error='invalid_query')
    yield dict(extra='x'), dict(error='invalid_query')


def verify(cards, revision, file=None):
    args = ('test', NAME, '--file', str(file)) if file else ('call', NAME)
    for query, expected in cases(cards):
        result = cli('fn', *args, *TARGET, '--method', 'GET', '--query', json.dumps(query, ensure_ascii=False))
        if file:
            require(result['dry_run'] and result['suppressed_writes'] == [], '模拟发现写入')
        require(result['status'] == 200 and result['body'] == dict(revision=revision, **expected),
                f'{args[0]} 响应与本地版本不符，请核对线上版本')


def live_version():
    functions = cli('fn', 'list', *TARGET)['functions']
    current = next((f for f in functions if f['name'] == NAME), None)
    if not current:
        return None
    match = re.fullmatch('Lymma knowledge ([0-9a-f]{20})', current['ai_tool_description'] or '')
    require(current['method'] == 'get' and current['ai_tool'] is False and match,
            '同名函数与托管约定不符，停止操作')
    # 已有函数更新后，清单可能继续显示初次创建时的描述。
    probe = cli('fn', 'call', NAME, *TARGET, '--method', 'GET', '--query', '{"q":"lymma-absent"}')
    version = probe['body'].get('revision', '')
    require(probe['status'] == 200 and probe['body'].get('items') == [] and
            re.fullmatch('[0-9a-f]{20}', version), '线上版本不明')
    return version


def check_private():
    url = f'https://atomhouse.cn/api/v1/workspaces/{WORKSPACE}/apps/{APP}/fn/{NAME}'
    response = subprocess.run(['curl', '-q', '-sS', '--max-time', '10', '-o', os.devnull,
                               '-w', '%{http_code}', url], capture_output=True, timeout=15)
    require(response.returncode == 0 and response.stdout in (b'401', b'403'),
            '未确认匿名请求遭拒，立即检查访问范围和网络')


def verify_live(cards, revision):
    require(live_version() == revision, '线上函数版本不符')
    check_private()
    verify(cards, revision)
    print('匿名访问被拒，线上回读通过')


def run(action):
    cards, revision, source = build()
    print(f'{WORKSPACE}/{APP}/{NAME} 版本 {revision}，共 {len(cards)} 张卡')
    check_target()
    require(action in ('verify', 'check', 'apply'), '未知操作')
    if action == 'verify':
        verify_live(cards, revision)
        return
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder) / 'knowledge.js'
        file.write_text(source, encoding='utf-8')
        verify(cards, revision, file)
        print('模拟检查通过')
        if action == 'check':
            return
        current = live_version()
        if current:
            check_private()
        if current == revision:
            print('版本相同，跳过发布')
        else:
            cli('fn', 'deploy', NAME, *TARGET, '--file', str(file), '--method', 'get',
                '--no-ai-tool', '--description', 'Lymma knowledge ' + revision)
            print('已提交函数，核对线上响应')
        verify_live(cards, revision)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    options = parser.add_mutually_exclusive_group()
    options.add_argument('--apply', action='store_true', help='预检后更新并回读')
    options.add_argument('--verify', action='store_true', help='只回读线上版本')
    args = parser.parse_args()
    try:
        run('apply' if args.apply else 'verify' if args.verify else 'check')
    except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError) as exc:
        print(str(exc) if type(exc) is ValueError else '请核对 CLI 安装、网络、平台响应与在线版本',
              file=sys.stderr)
        sys.exit(1)
