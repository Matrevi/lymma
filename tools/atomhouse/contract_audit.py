"""核对手机常规网络适配器与可选 FastAPI 路由。--run 在隔离回环进程中验收。"""
import argparse
import base64
import json
import re
import secrets
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import closing, contextmanager
from http.client import HTTPConnection

from .deploy import ROOT, require

FILES = {
    'Account/AuthAdapter': 5, 'Community/URLSessionCommunityTransport': 13,
    'Community/URLSessionCommunityChatTransport': 8,
    'Inference/InferenceClient': 6, 'Agent/CloudAgentAdapter': 6
}


def inventory():
    # 捕捉其他调用文件或手表新增的直连，不把测试页面的专用地址混入常规路由。
    expected_files = {'ios/Adapters/'+name+'.swift':count for name,count in FILES.items()}
    expected_files.update({'ios/Adapters/Connectivity/NativeTrainingClient.swift':3,
                           'ios/Adapters/Connectivity/PairedCloudRehearsal.swift':1,
                           'ios/Adapters/Connectivity/TrainingBackupQueue.swift':1})
    observed = {}
    for platform in ('ios','watchos'):
        for module in ('App','Features','Adapters','Contracts'):
            for file in (ROOT/'apps'/platform/module).rglob('*.swift'):
                count = len(re.findall(r'"/?(?:api/)?v1/', file.read_text()))
                if count:
                    observed[file.relative_to(ROOT/'apps').as_posix()] = count
    require(expected_files == observed, '客户端接口清单变化，请重新核对路径和演示边界')
    paths = set()
    for name, expected in FILES.items():
        text = (ROOT/'apps/ios/Adapters'/f'{name}.swift').read_text()
        matches = list(re.finditer(r'path: "(v1/[^"]+)"', text))
        require(len(matches) == expected, '调用集合变化 ' + name)
        for m in matches:
            path = re.sub(r'\\\([^)]+\)', '{}', m[1])
            prefix = text[:m.start()].splitlines()[-2]
            tail = text[m.end():m.end()+160]
            if name.startswith('Agent/'):
                method = prefix
            elif name.startswith('Inference/'):
                method = re.search(r'request.httpMethod = "POST"', text)[0]
            else:
                method = re.search(r'(?:method: |httpMethod = )[^\n]+',tail)[0]
            verbs = re.findall(r'"(GET|POST|PATCH|DELETE|PUT)"', method)
            require(verbs, '无法识别请求方法 ' + path)
            paths.update((verb,'/'+path) for verb in verbs)
    routes = set()
    for name in ['community/routes','inference/routes','inference/agent_routes']:
        source = (ROOT/'services'/f'{name}.py').read_text()
        for verb,path in re.findall(r"@app\.(\w+)\('(/v1/[^']+)'",source):
            routes.add((verb.upper(),re.sub(r'\{[^}]+\}', '{}', path)))
    require(len(paths) == 43 and paths <= routes, '请核对手机和后端 ' + str(paths-routes))
    return paths


@contextmanager
def loopback(module):
    with tempfile.TemporaryDirectory() as folder, closing(socket.socket()) as listener:
        listener.bind(('127.0.0.1',0))
        listener.listen()
        port = listener.getsockname()[1]
        # 不继承开发机供应商配置、用户目录或数据库位置。
        env = dict(LYMMA_DATA=folder, LYMMA_AGENT_DATA=folder, LYMMA_COMMUNITY_API='1',
                   LYMMA_INFERENCE_API='1', LYMMA_AGENT_API='1', PYTHONDONTWRITEBYTECODE='1')
        proc = subprocess.Popen([sys.executable,'-m','uvicorn',module+'.app:app','--fd',
                                 str(listener.fileno()),'--no-access-log'],cwd=ROOT/'services',
                                env=env, pass_fds=(listener.fileno(),),stderr=subprocess.DEVNULL)
        listener.close()
        try:
            for _ in range(80):
                if proc.poll() is not None:
                    raise RuntimeError('回环进程启动失败 ' + module)
                try:
                    with closing(HTTPConnection('127.0.0.1',port,timeout=1)) as c:
                        c.request('GET','/livez')
                        if c.getresponse().status == 200:
                            break
                except OSError:
                    time.sleep(.08)
            else:
                raise RuntimeError('回环未就绪')
            yield port
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def run():
    expected = inventory()
    verified = set()

    def send(method, path, token=None, data=None, args=()):
        headers = {'Content-Type':'application/json'}
        if token:
            headers['Authorization'] = 'Bearer '+token
        if isinstance(data,bytes):
            headers['Content-Type']='image/jpeg'
            raw=data
        else:
            raw=json.dumps(data).encode() if data is not None else None
        with closing(HTTPConnection('127.0.0.1',port,timeout=5)) as c:
            c.request(method,path.format(*args),raw,headers)
            res=c.getresponse()
            require(200<=res.status<300, f'{method} {path} 返回 {res.status}')
            verified.add((method,path))
            return json.loads(res.read() or b'{}')

    with loopback('community') as port:
        a,b = [],[]
        for name,current in [('first',a),('second',b)]:
            payload=dict(email=name+'@example.invalid',password=secrets.token_hex(14))
            user=send('POST','/v1/auth/register',data=dict(payload,confirmation=payload['password']))
            login=send('POST','/v1/auth/login',data=payload)
            send('POST','/v1/auth/logout',login['tokens']['accessToken'])
            access=send('POST','/v1/auth/refresh',data=dict(refreshToken=user['tokens']['refreshToken']))
            current.extend([user['user']['id'],access['tokens']['accessToken']])
        uid,first=a
        _,second=b
        media=send('POST','/v1/media/upload',first,b'\xff\xd8\xff\xe0synthetic\xff\xd9')
        post=send('POST','/v1/posts',first,dict(title='合成',text='合成分享',mediaIds=[media['mediaId']]))
        key=(post['id'],)
        send('PATCH','/v1/posts/{}/visibility',first,dict(visibility='everyone'),key)
        require(any(p['id']==key[0] for p in send('GET','/v1/posts',second)['items']),'动态未读到')
        for path,arg in [('/v1/posts/{}/like',key),('/v1/posts/{}/bookmark',key),
                         ('/v1/follows/{}',(uid,)),('/v1/circles/{}/join',('strength',))]:
            for method in ('POST','DELETE'):
                send(method,path,second,args=arg)
        send('POST','/v1/posts/{}/comments',second,dict(text='一起坚持'),key)
        send('POST','/v1/reports',second,dict(targetType='post',targetId=key[0],reason='合成举报'))
        send('GET','/v1/knowledge',second)
        request=send('POST','/v1/friends/requests',second,dict(receiverId=uid,message='一起训练'))
        send('GET','/v1/friends/requests',first)
        send('POST','/v1/friends/requests/mark-seen',first)
        chat=send('POST','/v1/friends/requests/{}/respond',first,dict(action='accept'),(request['id'],))
        chat_id=(chat['conversationId'],)
        send('GET','/v1/conversations',second)
        send('POST','/v1/conversations/{}/messages',second,dict(kind='text',payload=dict(text='一起坚持')),chat_id)
        send('GET','/v1/conversations/{}/messages',first,args=chat_id)
        send('POST','/v1/conversations/{}/mark-read',first,args=chat_id)
        for method in ('POST','DELETE'):
            send(method,'/v1/blocks/{}',second,args=(uid,))
        send('DELETE','/v1/posts/{}',first,args=key)
        for token in [first,second]:
            send('DELETE','/v1/me',token)
        print('临时本地账号、社群、好友和消息通过',len(verified),'个方法与路径组合')
    with loopback('inference') as port:
        fixture=dict(imageBase64=base64.b64encode(b'\xff\xd8\xff\xe0synthetic\xff\xd9').decode(),userInitiated=True)
        token=secrets.token_hex(16)
        for name,body in [('equipment',fixture),('weight',fixture),('meal',dict(mealText='鸡蛋')),
                          ('post-workout',dict(goal='hypertrophy')),('plan-coach',dict(daysPerWeek=3)),
                          ('prep-check',fixture)]:
            response=send('POST','/v1/inference/'+name,token,body)
            require(response.get('source')=='deterministic_fallback','未使用确定性降级 '+name)
        turn=send('POST','/v1/agent/turns',token,dict(scene='plan_coach',userMessage='在家训练计划',
                  clientContext=dict(daysPerWeek=3,weeklyPlanRevision=1),idempotencyKey='synthetic-turn-1'))
        run_id=turn['run']['runId']
        cards=turn.get('cards') or turn['run']['cards']
        send('POST','/v1/agent/cards/{}/decide',token,dict(decision='rejected',
             idempotencyKey='synthetic-decision-1'),(cards[0]['cardId'],))
        send('DELETE','/v1/agent/runs/{}',token,args=(run_id,))
        send('POST','/v1/agent/proactive/evaluate',token,dict(triggerKind='daily_brief',
             localDate='2026-12-19',localHour=9,userReportedDiscomfort=True))
        send('GET','/v1/agent/memory',token)
        send('DELETE','/v1/agent/memory',token,dict(clearAll=True))
    require(verified==expected, '未核对的组合 ' + str(expected^verified))
    print('完整回环 HTTP',len(verified),'项，推理使用离线降级，未调用付费模型')


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run',action='store_true')
    parser.add_argument('--cloud', action='store_true', help='核对云端版本并在专用房间读写合成数据')
    args = parser.parse_args()
    if args.cloud and not args.run:
        parser.error('--cloud 必须和 --run 一起使用')
    if args.run:
        run()
        if args.cloud:
            from . import native_smoke, release, showcase_smoke
            release.run('verify')
            native_smoke.check()
            showcase_smoke.check()
    else:
        for key in sorted(inventory()):
            print(*key)
