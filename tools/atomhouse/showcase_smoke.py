"""用随机隔离房间验证真实网关和云端。只删除本轮主体在本房间的事件。"""
import argparse
import json
import secrets
import ssl
from contextlib import closing
from http.client import HTTPSConnection

from services.community.native_gateway import identity, invite
from services.community.showcase import subject
from .deploy import cli, require
from .native_stage import HOME, PORT, address
from .showcase import TARGET, build


def check():
    host = address()
    ctx = ssl.create_default_context(cafile=str(HOME/'root.pem'))
    room = 'test' + secrets.token_hex(12)
    service = identity(HOME)
    users = {}
    _, version, _ = build()

    def send(token=None, data=None, expected=200, route='/v1/showcase'):
        headers = {'Content-Type':'application/json'}
        if token:
            headers['Authorization'] = 'Bearer ' + token
        with closing(HTTPSConnection(host, PORT, context=ctx, timeout=25)) as conn:
            conn.request('POST' if data is not None else 'GET', route,
                         json.dumps(data) if data is not None else None, headers=headers)
            res = conn.getresponse()
            obj = json.loads(res.read(262144))
        require(res.status == expected, f'HTTP 期望 {expected} 实际 {res.status}，动作 '
                + (data or {}).get('action','read'))
        if expected == 200 and route == '/v1/showcase':
            require(obj['version'] == version and obj['receipt'] == (data or {}).get('id',''),
                    '版本或操作回执不符')
            return obj['view']
        return obj

    def act(token, action, target='', value='', expected=200, key=None):
        return send(token, dict(id=key or secrets.token_hex(16), action=action,
                                target=target, value=value), expected)

    def events():
        data = cli('table','read','events',*TARGET,'--limit','60','--count','--filters',
                   json.dumps([dict(column='room',op='eq',value=room)]))
        require(not data['truncated'] and data['total'] == len(data['rows']), '结果截断')
        for space, seq, raw in data['rows']:
            item = json.loads(raw)
            require(space == room and item['seq'] == seq and item['who'] in [subject(u) for u in users],
                    '未知来源，停止清理')
        return data['rows']

    def find(view, target):
        return next(p for p in view['posts'] if p['id'] == target)

    send(expected=401)
    require(not events(), '房间已存在')
    try:
        for _ in range(3):
            result = send(data={'invite':invite(HOME)},route='/v1/auth/activate')
            uid = result['user']['id']
            users[uid] = result['tokens']['accessToken']
            with closing(service._connect()) as conn, conn:
                conn.execute('INSERT INTO showcase_tests VALUES (?,?)',(uid,room))
        a,b,c = users.values()
        first, second = send(a), send(b)
        x, y = first['me'], second['me']
        require(x != y and len(first['posts']) == 33 and len(first['cards']) == 12 and
                len(first['questions']) == 3, '内容或主体异常')
        send(a, {'owner':y},422)
        act(a,'publish','','unapproved',422)
        op = secrets.token_hex(16)
        story = act(a,'publish','','run',key=op)['posts'][0]['id']
        act(a,'publish','','run',key=op)
        act(a,'publish','','lift',409,op)
        require(len(send(b)['posts']) == 34, '重放或跨主体发布异常')
        act(b,'withdraw',story,'',409)
        act(b,'like',story,'on')
        act(b,'bookmark',story,'on')
        act(b,'comment',story,'1')
        p = find(send(a),story)
        require(p['likes']==1 and not p['liked'] and not p['bookmarked'] and
                len(p['comments'])==1, '点赞、收藏或评论异常')
        require(x in act(b,'follow',x,'on')['following'], '关注失败')
        require('running' in act(b,'join','running','on')['joined'], '加入失败')
        require(find(act(b,'report',story),story)['reported'] and not find(send(a),story)['reported'],
                '举报泄露')
        require(act(a,'checkin')['checked'] and not send(b)['checked'], '签到隔离失败')
        quiz = first['questions'][0]['id']
        require(act(a,'answer',quiz,'0')['questions'][0]['correct'] is not None, '答题失败')
        act(a,'answer',quiz,'1',409)
        act(b,'send',x,'0',409)
        act(b,'invite',x)
        require(y in act(a,'respond',y,'on')['friends'], '同意失败')
        act(b,'send',x,'2')
        require(send(a)['unread']==1 and not send(c)['messages'] and not act(a,'seen')['unread'],
                '会话隔离或已读失败')
        act(a,'block',y,'on')
        act(b,'send',x,'1',409)
        require(not send(b)['messages'] and all(p['id']!=story for p in send(b)['posts']), '屏蔽失败')
        act(a,'block',y,'off')
        act(a,'withdraw',story)
        act(a,'publish','','run',key=op)
        require(len(send(b)['posts'])==33, '撤回后重放复现')
        rows = events()
        require(len(rows)==16, '云端操作数量不符 ' + str(len(rows)))
        print('HTTPS 三方合成联测通过，核对 33 篇、12 卡、今日 3 题及',len(rows),'次有效写入')
    finally:
        rows = events()
        if rows:
            cli('table','delete','events',*TARGET,'--keys',json.dumps(
                [dict(room=r[0],seq=r[1]) for r in rows]))
        require(not events(),'本轮事件残留')
        for uid in users:
            service.delete_account(uid)
            with closing(service._connect()) as conn, conn:
                conn.execute('DELETE FROM showcase_tests WHERE user_id=? AND room=?',(uid,room))
        print('本次房间已清理，临时账号已注销')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run', action='store_true', required=True)
    parser.parse_args()
    check()
