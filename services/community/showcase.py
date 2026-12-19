"""手机不可指定主体、房间或自由文本。已配对设备仅发送预审动作。"""
import hashlib
import re
from contextlib import closing
from threading import Lock

from .native_gateway import AtomStore, OWNER, unavailable
from .service import ServiceError

BASE = 'https://atomhouse.cn/api/v1/workspaces/hbi2cm7g/apps/lymmashowcase/fn/social'
STORIES = ('studio morning climb swim coast core court jog table trail shuttle stretch coffee boxing rope pull '
           'tennis sprint relay boulder route spikes blocks chalk gym riverside rain pass bike rally shuttlecock bell push')
POST = '(?:' + '|'.join(STORIES.split()) + '|new[0-9a-f]{32})'
PERSON = 'd[0-9a-f]{24}'
AUTHOR = '(?:nan|he|qiao|kai|chuan|lu|hao|ye|ji|yu|yang|chen|che|ning|' + PERSON + ')'
TOGGLE = 'on|off'
ACTIONS = {
    'publish': ('', 'run|lift'), 'withdraw': (POST, ''), 'like': (POST, TOGGLE),
    'comment': (POST, '[012]'), 'bookmark': (POST, TOGGLE), 'hide': (POST, ''),
    'report': (POST, ''), 'follow': (AUTHOR, TOGGLE), 'block': (AUTHOR, TOGGLE),
    'join': ('sprint|climb|running|cycling|racket|strength', TOGGLE),
    'checkin': ('', ''), 'answer': ('quiz_d0[1-8]_q[1-3]', '[012]'),
    'invite': (PERSON, ''), 'respond': (PERSON, TOGGLE), 'send': (PERSON, '[012]'), 'seen': ('', '')
}
LOCK = Lock()


def command(data):
    if (isinstance(data, dict) and set(data) == {'id','action','target','value'}
            and all(isinstance(v, str) for v in data.values())
            and re.fullmatch('[0-9a-f]{32}', data['id']) and data['action'] in ACTIONS):
        target, value = ACTIONS[data['action']]
        if re.fullmatch(target, data['target']) and re.fullmatch(value, data['value']):
            return data['id'], {k: data[k] for k in ('action','target','value')}
    raise ServiceError(422, 'synthetic_only', '演示只允许预设操作')


def subject(owner):
    if not OWNER.fullmatch(owner):
        raise unavailable()
    return 'd' + hashlib.sha256(('showcase:' + owner).encode()).hexdigest()[:24]


class Showcase(AtomStore):
    endpoint = BASE

    def call(self, payload):
        try:
            data = self._request(body=payload)
        except (OSError, ValueError, RecursionError):
            raise unavailable() from None
        if not isinstance(data, dict) or data.get('environment') != 'showcase':
            raise unavailable()
        if 'error' in data:
            if data['error'] in ('rejected', 'conflict'):
                raise ServiceError(409, data['error'], '操作冲突，请刷新')
            if data['error'] == 'capacity':
                raise ServiceError(429, 'capacity', '演示容量已满')
            raise unavailable()
        return data

    def run(self, owner, room, data):
        who = subject(owner)
        if not re.fullmatch('demo|test[0-9a-f]{24}', room):
            raise unavailable()
        key, op = command(data) if data is not None else ('', None)
        request = dict(who=who, room=room, id=key, op=op)
        with LOCK:
            receipt = None
            if key:
                try:
                    receipt = self.call(dict(request, action='write'))
                except ServiceError as exc:
                    if exc.status_code != 503:
                        raise
                    # 写回执丢失时，只有独立读取到同号、同主体、同载荷操作才算成功。
            result = self.call(dict(request, action='read'))
            view = result.get('view')
            if (result.get('receipt') != key or not isinstance(view, dict) or view.get('me') != who
                    or not isinstance(view.get('posts'),list) or not isinstance(result.get('seq'), int)
                    or not re.fullmatch('[0-9a-f]{20}', str(result.get('version')))
                    or receipt is not None and (receipt.get('version') != result['version']
                        or receipt.get('receipt') != key or not isinstance(receipt.get('seq'),int)
                        or receipt['seq'] > result['seq'])):
                raise unavailable()
            return result


def routes(app, service, path, token, body):
    from fastapi import Request
    from fastapi.responses import JSONResponse
    from starlette.concurrency import run_in_threadpool
    store = Showcase(path)
    with closing(service._connect()) as conn, conn:
        conn.execute('CREATE TABLE IF NOT EXISTS showcase_tests (user_id TEXT PRIMARY KEY, room TEXT NOT NULL)')

    def room_for(owner):
        with closing(service._connect()) as conn:
            row = conn.execute('SELECT room FROM showcase_tests WHERE user_id=?', (owner,)).fetchone()
        return row[0] if row else 'demo'

    @app.api_route('/v1/showcase', methods=['GET','POST'])
    async def showcase(request: Request):
        user = await run_in_threadpool(service.authenticate, token(request))
        data = await body(request) if request.method == 'POST' else None
        room = await run_in_threadpool(room_for, user['id'])
        result = await run_in_threadpool(store.run, user['id'], room, data)
        return JSONResponse(result, headers={'Cache-Control':'no-store'})
