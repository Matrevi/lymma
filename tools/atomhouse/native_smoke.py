"""只验证本机测试网关和两个新建合成身份。绝不接受外部令牌或真实数据。"""
import argparse
import json
import os
import secrets
import ssl
from http.client import HTTPSConnection

from services.community.native_gateway import invite, sample, identity, checked_row
from .native_stage import HOME, PORT, TARGET, address, verify
from .deploy import cli, require


def check():
    verify()
    host = address()
    ctx = ssl.create_default_context(cafile=str(HOME / 'root.pem'))
    run = 'qa-' + secrets.token_hex(8)
    path = '/v1/me/replays/' + run
    users = {}

    def send(method, route, expected, token=None, body=None):
        headers = {'Content-Type': 'application/json'}
        if token:
            headers['Authorization'] = 'Bearer ' + token
        connection = HTTPSConnection(host, PORT, context=ctx, timeout=25)
        try:
            connection.request(method, route, body=json.dumps(body) if body is not None else None, headers=headers)
            response = connection.getresponse()
            result = json.loads(response.read(8192))
            require(response.status == expected, f'{method} {expected} 预期未达，实际 {response.status}')
            return result
        finally:
            connection.close()

    def rows():
        filters = json.dumps([dict(column='run_id', op='eq', value=run)])
        data = cli('table','read','replays',*TARGET,'--filters', filters, '--limit','3','--count')
        require(not data['truncated'] and data['total'] == len(data['rows']), '结果不完整')
        for row in data['rows']:
            require(row[0] in users, '出现未知归属，停止清理')
            checked_row(row[0], run, row)
        return data['rows']

    require(send('GET', '/livez', 200)['environment'] == 'lymma-native-qa', '网关不符')
    require(not rows(), '编号已存在')
    payload = sample(run)
    try:
        for _ in range(2):
            ticket = invite(HOME)
            session = send('POST','/v1/auth/activate',200,body={'invite':ticket})
            users[session['user']['id']] = session['tokens']
        require(len(users)==2, '测试主体不独立')
        a, b = users.values()
        first, second = a['accessToken'], b['accessToken']
        send('GET',path,401)
        send('PUT',path,422,first,dict(payload,consent=False))
        send('PUT',path,422,first,dict(payload,owner_id='untrusted'))
        for method, code in [('PUT',201),('PUT',200),('GET',200)]:
            reply = send(method,path,code,first,payload if method=='PUT' else None)
            require(reply['verified'] is True and reply['record'] == payload, '回读内容不匹配')
        send('GET',path,404,second)
        require(len(rows()) == 1, '重放产生重复记录')
        send('PUT',path,201,second,payload)
        require({r[0] for r in rows()} == set(users), '同号跨账号隔离未证实')
        rotated = send('POST','/v1/auth/refresh',200,body={'refreshToken':a['refreshToken']})['tokens']
        send('GET',path,401,first)
        send('GET',path,200,rotated['accessToken'])
        send('POST','/v1/auth/logout',200,rotated['accessToken'])
        send('GET',path,401,rotated['accessToken'])
        print('已核对 HTTPS、两名合成用户、重复写入、独立读回、权限拒绝、续期及退出')
    finally:
        owned = rows()
        if owned:
            keys = [dict(owner_id=r[0],run_id=run) for r in owned]
            cli('table','delete','replays',*TARGET,'--keys',json.dumps(keys))
        require(not rows(),'合成记录未清理')
        for uid in users:
            identity(HOME).delete_account(uid)
        print('仅本轮测试键和测试身份已清理')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--run',action='store_true',required=True)
    parser.parse_args()
    os.umask(0o077)
    check()
