"""只管理 Lymma 合成验收应用的预发布函数。请先用默认模式预检。"""

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

from .deploy import WORKSPACE, SEED, cli, require

APP = 'lymmacoretest'
TARGET = ('-w', WORKSPACE, '-a', APP)
FOLDER = Path(__file__).with_name('core')
TABLES = {
    'requests': (['owner_id', 'operation_id', 'payload'], ['owner_id', 'operation_id']),
    'results': (['owner_id', 'snapshot'], ['owner_id']),
    'journal': (['version', 'snapshot'], ['version']),
}
ENTRY = {'selfcheck': 'run', 'processor': 'health', 'member': 'session', 'training': 'session'}


def questions():
    quiz = []
    for line in SEED.read_text(encoding='utf-8').splitlines():
        if line.startswith('| `quiz_'):
            key, _, prompt, answer, _ = [x.strip() for x in line.strip('|').split('|')]
            index = len(quiz)
            require(key == f'`quiz_d{index // 3 + 1:02}_q{index % 3 + 1}`' and prompt and answer
                    and len(answer) <= 80, '请核对题库顺序与字段')
            quiz.append(dict(id=key.strip('`'), prompt=prompt, answer=answer))
    require(len(quiz) == 24, '预期 24 道题')
    for index, q in enumerate(quiz):
        if q['answer'] in ('正确', '错误'):
            q['options'] = ['正确', '错误']
        else:
            options = [other['answer'] for other in quiz if other['answer'] not in
                       ('正确', '错误', q['answer'])]
            options = options[index % (len(options) - 1):][:2]
            options.insert(index % 3, q['answer'])
            q['options'] = options
    return quiz


def build():
    def read(name):
        return (FOLDER / (name + '.js')).read_text(encoding='utf-8')
    common = read('common')
    domain = read('community').replace('__QUIZ__', json.dumps(questions(), ensure_ascii=False))
    sources = {'training': common + read('training'), 'member': common + read('member'), 'processor': common + domain + read('processor')}
    sources['selfcheck'] = common + domain + read('contracts') + read('selfcheck')
    version = hashlib.sha256(json.dumps(sources, sort_keys=True).encode()).hexdigest()[:20]
    require(all(len(s.encode()) < 256 * 1024 for s in sources.values()), '函数过大')
    return version, {k: s.replace('__REVISION__', version) for k, s in sources.items()}


def schema(name):
    result = cli('table', 'describe', name, *TARGET)
    cols, primary = TABLES[name]
    require(result['name'] == name and result['primary_key'] == primary
            and [c['name'] for c in result['columns']] == cols
            and all(not c['nullable'] and c['type_name'] == ('INTEGER' if c['name'] == 'version'
                    else 'VARCHAR') for c in result['columns']), '表结构变化 ' + name)


def training_schema(mode):
    table = 'training_log'
    keys = ['owner_id', 'seq', 'part']
    columns = [dict(name=k, type='INTEGER' if k == 'seq' else 'VARCHAR', nullable=False)
               for k in keys + ['snapshot']]
    if not any(t['name'] == table for t in cli('table', 'list', *TARGET)['tables']):
        if mode == 'check':
            print('首次发布需新增专用表，预检仅检查训练接口输入')
            return False
        require(mode == 'apply', '缺少训练表')
        cli('table', 'create', table, *TARGET, '--columns', json.dumps(columns),
            '--primary-key', ','.join(keys))
    remote = cli('table', 'describe', table, *TARGET)
    require(remote['name'] == table and remote['primary_key'] == keys and
            [dict(name=c['name'], type=c['type_name'], nullable=c['nullable'])
             for c in remote['columns']] == columns, '训练表结构不符')
    return True


def policy():
    roles = cli('app', 'role', 'list', *TARGET)['roles']
    participant = next((r for r in roles if r['name'] == 'participant'), None)
    require(participant and participant['covers_every_table'] is False, '缺少隔离角色')
    tables = {t['table_name']: t for t in participant['tables']}
    require(set(tables) == {'requests', 'results'}, '参与者权限表异常')
    rule = 'owner_id = {user_id}'
    require(all(t['can_read'] and t['read_filter'] == rule for t in tables.values()) and
            tables['requests']['can_write'] and tables['requests']['write_filter'] == rule and
            tables['results']['can_write'] is False, '参与者权限异常')


def target():
    require(cli('whoami', '--no-upgrade')['base_url'] == 'https://atomhouse.cn', '目标平台不符')
    info = cli('workspace', 'info', '-w', WORKSPACE, '--no-upgrade')
    ws = info['workspace']
    require(ws['role'] == 'owner' and not ws['read_only'] and ws['slug'] == WORKSPACE and
            any(a['app'] == APP and a['workspace'] == WORKSPACE and a['name'] == 'Lymma Core Test'
                for a in info['apps']), '应用或所有者身份不符')
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        jobs = [pool.submit(schema, name) for name in TABLES] + [pool.submit(policy)]
        for job in jobs:
            job.result()


def call(name, body, file=None, account=None):
    args = ('test', name, '--file', str(file)) if file else ('call', name)
    user = ('--account', account) if account else ()
    data = cli('fn', *args, *TARGET, '--method', 'POST', '--body', json.dumps(body), *user)
    require(data['status'] == 200 and isinstance(data['body'], dict), '函数调用失败 ' + name)
    if file:
        require(data['dry_run'] and not data['suppressed_writes'], '预检不允许写入')
    return data['body']


def check(name, version, file=None):
    body = call(name, dict(action=ENTRY[name]), file)
    require(body.get('revision') == version and body.get('environment') == 'synthetic' and
            (body.get('authenticated') is True if name == 'member' else 'error' not in body and (name == 'selfcheck' or isinstance(body.get('version'), int))),
            '函数核验失败 ' + name)
    if name == 'training':
        require(body.get('code') == 200 and body.get('authenticated') is True and
                body.get('native_login') is False and body.get('degraded') is False,
                '训练授权或快照异常')
    if name == 'selfcheck':
        require(body['checks'] == ['community', 'backup', 'inference', 'alerts'], '合成验收未通过')
    if not file:
        url = f'https://atomhouse.cn/api/v1/workspaces/{WORKSPACE}/apps/{APP}/fn/{name}'
        result = subprocess.run(['curl', '-q', '-sS', '--max-time', '12', '-o', os.devnull,
                                 '-w', '%{http_code}', url], capture_output=True, timeout=15)
        require(result.returncode == 0 and result.stdout in (b'401', b'403', b'405'), '匿名 GET 异常')


def inventory():
    versions = {}
    for item in cli('fn', 'list', *TARGET)['functions']:
        name = item['name']
        match = re.fullmatch(r'Lymma sandbox ([a-f0-9]{20})', item['ai_tool_description'] or '')
        require(name in ENTRY and item['method'] == 'post' and not item['ai_tool'] and match,
                '函数清单或归属发生变化')
        # 平台更新源代码时可能保留初次发布的描述，实际版本取自无写入调用。
        body = call(name, dict(action=ENTRY[name]))
        revision = body.get('revision', '')
        require(body.get('environment') == 'synthetic' and re.fullmatch('[0-9a-f]{20}', revision),
                '线上版本不可识别')
        versions[name] = revision
    return versions


def release(mode):
    require(mode in ('check', 'verify', 'apply'), '未知模式')
    version, sources = build()
    print(APP, version, flush=True)
    target()
    current = inventory()
    ready = training_schema(mode)
    if mode != 'verify':
        with tempfile.TemporaryDirectory() as path:
            for name in ENTRY:
                file = Path(path) / (name + '.js')
                file.write_text(sources[name], encoding='utf-8')
                if name == 'training' and not ready:
                    probe = call(name, {}, file)
                    require(probe.get('code') == 400 and probe.get('revision') == version,
                            '训练模拟校验失败')
                else:
                    check(name, version, file)
            print('权限、结构与模拟通过', flush=True)
            if mode == 'check':
                return
            for name in ENTRY:
                if current.get(name) != version:
                    cli('fn', 'deploy', name, *TARGET, '--file', str(Path(path) / (name + '.js')),
                        '--method', 'post', '--no-ai-tool', '--description', 'Lymma sandbox ' + version)
                    print('更新', name, flush=True)
    observed = inventory() if mode == 'apply' else current
    require(observed == dict.fromkeys(ENTRY, version), '版本不一致，暂停调用并重新发布同一提交')
    for name in ENTRY:
        check(name, version)
    print('预发布核验通过')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--apply', action='store_true')
    group.add_argument('--verify', action='store_true')
    opts = parser.parse_args()
    try:
        release('apply' if opts.apply else 'verify' if opts.verify else 'check')
    except (ValueError, KeyError, TypeError, OSError, subprocess.TimeoutExpired) as error:
        print(str(error) if type(error) is ValueError else '检查平台响应及网络，停止发布', file=sys.stderr)
        sys.exit(1)
