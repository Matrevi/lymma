"""独立的合成训练 API。默认社区服务不挂载此模块。"""
import hashlib
import json
import re
import secrets
import sqlite3
import time
from contextlib import closing
from pathlib import Path
from urllib.error import URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

from fastapi import FastAPI, Request as Incoming
from fastapi.responses import JSONResponse
from starlette.concurrency import run_in_threadpool

from .service import CommunityService, ServiceError
from .store import initialize

BASE = 'https://atomhouse.cn/api/v1/workspaces/hbi2cm7g/apps/lymmanativeqa/tables/replays/rows'
RUN = re.compile(r'qa-[0-9a-f]{16}')
OWNER = re.compile(r'usr_[0-9a-f]{32}')


def sample(run):
    return dict(run=run, consent=True, counts=[0, 4, 8], item=dict(
        schema=1, id='00000000-0000-4000-8000-000000000001', exercise='bodyweight-squat',
        finishedAt='2026-01-01T00:00:00Z', reps=8))


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False)


def validate(run, payload):
    if not RUN.fullmatch(run) or canonical(payload) != canonical(sample(run)):
        raise ServiceError(422, 'synthetic_only', '仅允许明确确认的固定合成训练')


def identity(root: Path):
    db = root / 'community.sqlite'
    initialize(db)
    service = CommunityService(db)
    with closing(service._connect()) as conn, conn:
        conn.execute('CREATE TABLE IF NOT EXISTS device_invites (digest TEXT PRIMARY KEY, expires INTEGER NOT NULL)')
    return service


def invite(root: Path):
    service = identity(root)
    code = secrets.token_urlsafe(32)
    with closing(service._connect()) as conn, conn:
        conn.execute('DELETE FROM device_invites WHERE expires <= ?', (time.time(),))
        conn.execute('INSERT INTO device_invites VALUES (?,?)',
                     (hashlib.sha256(code.encode()).hexdigest(), int(time.time()) + 86400))
    return code


def exchange(service, code):
    if not isinstance(code, str) or not re.fullmatch(r'[A-Za-z0-9_-]{43}', code):
        raise ServiceError(401, 'activation', '请重新配对测试服务')
    with closing(service._connect()) as conn, conn:
        used = conn.execute('DELETE FROM device_invites WHERE digest=? AND expires>?',
                            (hashlib.sha256(code.encode()).hexdigest(), time.time()))
        if used.rowcount != 1:
            raise ServiceError(401, 'activation', '请重新配对测试服务')
    return service.register('device-' + secrets.token_hex(16) + '@example.invalid',
                            secrets.token_urlsafe(32), display_name='模拟训练')


def unavailable():
    return ServiceError(503, 'storage_unverified', '尚未核实云端记录，请重试同一份样本')


def checked_row(owner, run, row):
    if not isinstance(row, list) or len(row) != 4 or row[:2] != [owner, run] or row[2] != row[3]:
        raise unavailable()
    try:
        payload = json.loads(row[2])
        validate(run, payload)
    except (TypeError, ValueError, ServiceError, RecursionError):
        raise unavailable() from None
    return payload


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


class AtomStore:
    """只接受专用应用在创建时签发的服务端凭据。"""
    endpoint = BASE

    def __init__(self, path: Path):
        if path.is_symlink() or path.stat().st_mode & 0o077:
            raise ValueError('检查服务端配置权限')
        self._token = path.read_text().strip()
        if not self._token.startswith('atomhouse_app_'):
            raise ValueError('需要限定应用的服务端凭据')

    def _request(self, suffix='', body=None):
        req = Request(self.endpoint + suffix, data=canonical(body).encode() if body is not None else None,
                      headers={'Authorization': 'Bearer ' + self._token, 'Content-Type': 'application/json'})
        with build_opener(ProxyHandler({}), NoRedirect()).open(req, timeout=6) as result:
            raw = result.read(262145)
            if len(raw) > 262144:
                raise ValueError("response too large")
            return json.loads(raw)

    def get(self, owner, run):
        if not OWNER.fullmatch(owner) or not RUN.fullmatch(run):
            raise unavailable()
        query = urlencode({'limit': 2, 'filter': f'owner_id:eq:{owner},run_id:eq:{run}'})
        try:
            reply = self._request('?' + query)
            columns = [c if isinstance(c, str) else c['name'] for c in reply['columns']]
            if columns != ['owner_id', 'run_id', 'snapshot', 'replica'] or reply.get('truncated'):
                raise unavailable()
            rows = reply['rows']
            if not isinstance(rows, list) or len(rows) > 1:
                raise unavailable()
            return checked_row(owner, run, rows[0]) if rows else None
        except (OSError, URLError, KeyError, TypeError, ValueError):
            raise unavailable() from None

    def insert(self, owner, run):
        if not OWNER.fullmatch(owner) or not RUN.fullmatch(run):
            raise unavailable()
        data = canonical(sample(run))
        self._request(body={'values': dict(owner_id=owner, run_id=run, snapshot=data, replica=data)})


def save(store, owner, run):
    if store.get(owner, run) is not None:
        return False
    created = True
    try:
        store.insert(owner, run)
    except (OSError, URLError, ValueError):
        # 写入可能已经提交。竞争冲突和响应丢失都必须回读核实。
        created = False
    if store.get(owner, run) != sample(run):
        raise unavailable()
    return created


def application(root: Path):
    service = identity(root)
    store = AtomStore(root / 'service.token')
    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None, redirect_slashes=False)

    @app.exception_handler(ServiceError)
    async def reject(_request, exc):
        return JSONResponse({'error': exc.code}, status_code=exc.status_code, headers={'Cache-Control': 'no-store'})

    @app.exception_handler(sqlite3.Error)
    async def database_error(_request, _exc):
        return JSONResponse({'error': 'unavailable'}, status_code=503)

    async def body(request):
        size = request.headers.get('content-length', '')
        if not size.isdecimal() or len(size) > 4 or int(size) > 1536:
            raise ServiceError(413, 'size', '请求体过大')
        try:
            data = await request.json()
            if not isinstance(data, dict):
                raise ValueError()
            canonical(data)
            return data
        except (ValueError, RecursionError):
            raise ServiceError(400, 'invalid', '参数不正确') from None

    def token(request):
        value = request.headers.get('authorization', '')
        if not value.startswith('Bearer ') or len(value) > 256:
            raise ServiceError(401, 'credentials', '请先登录')
        return value[7:]

    @app.get('/livez')
    def live():
        return {'environment': 'lymma-native-qa'}

    @app.post('/v1/auth/activate')
    async def activate(request: Incoming):
        data = await body(request)
        session = await run_in_threadpool(exchange, service, data['invite'] if set(data) == {'invite'} else None)
        return JSONResponse(session, headers={'Cache-Control': 'no-store'})

    @app.post('/v1/auth/refresh')
    async def refresh(request: Incoming):
        data = await body(request)
        if set(data) != {'refreshToken'} or not isinstance(data['refreshToken'], str):
            raise ServiceError(400, 'invalid', '参数不正确')
        session = await run_in_threadpool(service.refresh, data['refreshToken'])
        return JSONResponse(session, headers={'Cache-Control': 'no-store'})

    @app.post('/v1/auth/logout')
    def logout(request: Incoming):
        return service.logout(token(request))

    @app.api_route('/v1/me/replays/{run}', methods=['GET', 'PUT'])
    async def replay(run: str, request: Incoming):
        user = await run_in_threadpool(service.authenticate, token(request))
        if not RUN.fullmatch(run):
            raise ServiceError(422, 'invalid_run', '编号不正确')
        owner = user['id']
        status = 200
        if request.method == 'PUT':
            validate(run, await body(request))
            created = await run_in_threadpool(save, store, owner, run)
            status = 201 if created else 200
            record = sample(run)
        else:
            record = await run_in_threadpool(store.get, owner, run)
            if record is None:
                raise ServiceError(404, 'missing', '没有本人的记录')
        return JSONResponse({'environment': 'lymma-native-qa', 'verified': True, 'record': record},
                            status_code=status, headers={'Cache-Control': 'no-store'})
    if (root / 'showcase.token').exists():
        from .showcase import routes
        routes(app, service, root / 'showcase.token', token, body)
    return app
