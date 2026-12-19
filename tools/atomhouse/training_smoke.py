"""专用空表内进行一次合成同步与私有对象恢复演练。"""
import argparse
import base64
import json
import re
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

from .core_release import TARGET, build, call, cli, release, require
from .deploy import CLI

MARKER = 'LYMMA_SYNTHETIC_REQUEST='
TABLE = 'training_log'


def fixture(run):
    require(isinstance(run, str) and re.fullmatch(r'qa-[0-9a-f]{16}', run), '演练编号异常')
    return dict(action='put', generation=1, operation_id=run + '-put', run=run, condition='*',
                item=dict(schema=1, id='00000000-0000-4000-8000-000000000001',
                          exercise='bodyweight-squat', finishedAt='2026-01-01T00:00:00Z', reps=8))


def from_log(log):
    payloads = [line.split(MARKER, 1)[1].strip() for line in log.splitlines() if MARKER in line]
    require(len(payloads) == 1 and len(payloads[0]) < 1024, '需一条手机合成用例输出')
    data = json.loads(base64.b64decode(payloads[0], validate=True))
    require(isinstance(data, dict), '格式异常')
    expected = fixture(data.get('run'))
    require(json.dumps(data, sort_keys=True) == json.dumps(expected, sort_keys=True), '只接受固定样本')
    return expected


def read():
    result = cli('table', 'read', TABLE, *TARGET, '--limit', '100', '--count')
    require(not result['truncated'] and len(result['rows']) == result['total'], '未完整读取，停止')
    return result['rows']


def owned(run):
    rows = read()
    require(len({r[0] for r in rows}) <= 1, '存在其他主体，停止')
    for _, seq, part, payload in rows:
        data = json.loads(payload)
        if part == 'fence':
            require(isinstance(data, list) and data[:2] == [run, seq], '版本归属不符')
        else:
            require(part in ('live', 'backup') and isinstance(data, dict) and
                    data.get('run') == run and data.get('seq') == seq, '快照归属不符')
    return rows


def remove(rows):
    keys = [dict(owner_id=actor, seq=seq, part=part) for actor, seq, part, _ in rows]
    if keys:
        cli('table', 'delete', TABLE, *TARGET, '--keys', json.dumps(keys))


def cleanup(run):
    remove(owned(run))
    require(not read(), '演练表仍有数据')


def objects(key):
    return cli('object', 'list', *TARGET, '--prefix', key, '--limit', '2')['objects']


def restore(run, version, invoke, expected):
    rows = [row for row in owned(run) if row[1] == version]
    require(sorted(row[2] for row in rows) == ['backup', 'fence', 'live'], '缺少同版副本')
    live = next(row for row in rows if row[2] == 'live')
    backup = next(row for row in rows if row[2] == 'backup')
    require(live[3] == backup[3], '副本不一致')
    key = 'lymma-qa/' + secrets.token_hex(16) + '/state.json'
    require(not objects(key), '对象键已占用')
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / 'verified.json'
        body = live[3].encode()
        try:
            cli('object', 'put', key, *TARGET, '--content', live[3],
                '--visibility', 'private', '--content-type', 'application/json')
            found = objects(key)
            require(len(found) == 1 and found[0]['key'] == key and
                    found[0]['visibility'] == 'private', '私有对象权限异常')
            subprocess.run(['node', str(CLI), 'object', 'get', key, *TARGET, '--out', str(path)],
                           capture_output=True, check=True, timeout=35)
            require(path.read_bytes() == body, '备份内容不一致')
            require(live in owned(run), '待恢复的行已改变')
            remove([live])
            check = invoke(dict(action='list', generation=1), 200)
            require(check['degraded'] and check['items'] == expected, '降级读取失败')
            cli('table', 'insert', TABLE, *TARGET, '--json', json.dumps([dict(
                owner_id=live[0], seq=version, part='live', snapshot=path.read_text(encoding='utf-8'))]))
            check = invoke(dict(action='list', generation=1), 200)
            require(not check['degraded'] and check['items'] == expected, '恢复回读失败')
        finally:
            if any(obj['key'] == key for obj in objects(key)):
                cli('object', 'delete', key, *TARGET)
            require(not objects(key), '对象未清理')
    print('同版副本、私有对象下载、降级读取、恢复和清理通过')


def exercise(put):
    release('verify')
    revision = build()[0]
    run = put['run']
    require(not read(), '演练仅允许空表')
    print('合成验收编号', run, flush=True)

    def invoke(request, code):
        result = call('training', request)
        require(result.get('environment') == 'synthetic' and result.get('revision') == revision
                and result.get('code') == code, '响应异常 ' + request['action'] + ' ' + str(result.get('code')))
        return result

    def command(action, **fields):
        return dict(action=action, generation=1, run=run, operation_id=run + '-' + action, **fields)

    try:
        invoke(put, 403)
        invoke(command('allow'), 200)
        created = invoke(put, 201)
        require(invoke(put, 201).get('replayed') is True, '未去重')
        changed = dict(put, item=dict(put['item'], reps=9))
        invoke(changed, 409)
        changed['operation_id'] = run + '-edit'
        invoke(changed, 412)
        changed['condition'] = created['etag']
        edited = invoke(changed, 200)
        query = dict(action='list', generation=1)
        items = invoke(query, 200)['items']
        require(len(items) == 1 and items[0]['item'] == changed['item'], '读回内容不符')
        restore(run, edited['version'], invoke, items)
        invoke(command('delete', id=put['item']['id'], condition=edited['etag']), 204)
        invoke(dict(put, operation_id=run + '-late'), 410)
        deleted = invoke(query, 200)['items'][0]
        require(deleted.get('deleted') is True and 'item' not in deleted, '删除标记异常')
        require(invoke(command('erase'), 202)['generation'] == 2, '世代未改变')
        invoke(put, 409)
        invoke(dict(query, generation=2), 403)
        print('授权、去重、条件修改、墓碑、撤销与旧世代重放通过')
    finally:
        cleanup(run)
        print('训练表已回读为空')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run', action='store_true', required=True)
    parser.add_argument('--phone-log', type=Path)
    args = parser.parse_args()
    try:
        exercise(from_log(args.phone_log.read_text(errors='replace')) if args.phone_log else
                 fixture('qa-' + secrets.token_hex(8)))
    except Exception as exc:
        print(str(exc) if type(exc) is ValueError else type(exc).__name__, file=sys.stderr)
        sys.exit(1)
