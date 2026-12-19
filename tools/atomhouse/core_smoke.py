"""空白测试应用的一次性验收，仅处理当前运行的合成记录。"""

import argparse
import json
import secrets
import sys
import time
from .core_release import TABLES, TARGET, call, cli, release, require


def read(table):
    result = cli('table', 'read', table, *TARGET, '--limit', '500', '--count')
    require(len(result['rows']) == result['total'] and not result['truncated'], '未能完整读取验收夹具')
    return result['rows']


def clear(prefix):
    requests = read('requests')
    journal = read('journal')
    results = read('results')
    owners = {r[0] for r in requests}
    require(all(op.startswith(prefix) for _, op, _ in requests), '检测到其他请求，暂停清理')
    require(all(row[0] in owners for row in results), '检测到其他视图，暂停清理')
    for version, blob in journal:
        state = json.loads(blob)
        require(state['version'] == version and state['receipts'] and
                all(m['owner'] in owners for m in state['members']) and
                all(r['id'].startswith(prefix) for r in state['receipts']), '检测到其他版本，暂停清理')
    for table, keys in [
        ('results', [dict(owner_id=row[0]) for row in results]),
        ('journal', [dict(version=row[0]) for row in journal]),
        ('requests', [dict(owner_id=row[0], operation_id=row[1]) for row in requests])
    ]:
        if keys:
            cli('table', 'delete', table, *TARGET, '--keys', json.dumps(keys))
    require(not any(read(t) for t in TABLES), '合成数据清理未完成')
    print('验收夹具已清理并回读空表', flush=True)


def run():
    release('verify')
    require(not any(read(t) for t in TABLES), '仅支持空的专用验收环境')
    prefix = 'sample-' + secrets.token_hex(8) + '-'
    second = prefix + 'actor'
    print('验收编号', prefix, flush=True)

    def invoke(name, **data):
        for attempt in range(3):
            try:
                return call(name, data)
            except (ValueError, TimeoutError):
                if attempt == 2 or data.get('action') in ('review', 'team'):
                    raise
                time.sleep(2 ** attempt)

    def admin(**data):
        result = invoke('processor', **data)
        require('error' not in result, '处理失败 ' + result.get('error', ''))
        return result

    def view():
        return invoke('member', action='read')['view']

    def submit(key, cmd, expected, peer=False):
        op = prefix + key
        if peer:
            row = dict(owner_id=second, operation_id=op, payload=json.dumps(cmd, ensure_ascii=False))
            cli('table', 'insert', 'requests', *TARGET, '--json', json.dumps([row]))
        else:
            receipt = invoke('member', operation_id=op, command=cmd)
            require(receipt.get('status') == 'received', '请求未受理 ' + receipt.get('error', ''))
        out = admin(action='process', operation_id=op)
        require(out['status'] == expected, '处理结果不符 ' + key)
        print(key, expected, flush=True)

    try:
        submit('first', dict(action='enroll'), 'active')
        submit('second', dict(action='enroll'), 'active', True)
        require(view()['member'] == 1 and len(view()['receipts']) == 1, '主体视图不符')
        post = dict(action='post', scope='public', text='一起坚持')
        submit('post', post, 'pending', True)
        require(not view()['feed'], '未审核内容异常')
        admin(action='review', target=1, comment=0, approve=True)
        require(len(view()['feed']) == 1, '审核结果异常')
        submit('like', dict(action='like', target=1, enabled=True), 'updated')
        submit('like', dict(action='like', target=1, enabled=True), 'updated')
        conflict = invoke('member', operation_id=prefix + 'like', command=dict(action='checkin'))
        require(conflict.get('error') == 'operation_mismatch', '冲突检查异常')
        require(view()['feed'][0]['likes'] == 1, '重放结果异常')
        submit('block', dict(action='block', member=2, enabled=True), 'updated')
        require(not view()['feed'], '屏蔽后仍显示')
        submit('unblock', dict(action='block', member=2, enabled=False), 'updated')
        submit('withdraw', dict(action='withdraw', target=1), 'withdrawn', True)
        admin(action='process', operation_id=prefix + 'post')
        previous = view()
        require(not previous['feed'], '撤回内容复现')
        admin(action='rebuild')
        require(view() == previous, '重建视图不一致')
        submit('close', dict(action='close', confirm='close-sandbox-account'), 'closed')
        require(view()['status'] == 'closed' and not view().get('receipts'), '停用视图不符')
        print('合成主体业务联测通过', flush=True)
    finally:
        clear(prefix)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run', action='store_true', required=True)
    parser.parse_args()
    try:
        run()
    except Exception as exc:
        print(str(exc) if type(exc) is ValueError else type(exc).__name__, file=sys.stderr)
        sys.exit(1)
