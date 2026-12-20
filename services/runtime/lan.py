"""仅供本机局域网使用的组合 API。独立服务入口保持原有默认开关。"""
import json
import logging
import secrets
import sqlite3
import time
from collections import deque
from contextlib import asynccontextmanager, closing
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from starlette.concurrency import run_in_threadpool

from services.community import routes as community
from services.community.service import ServiceError
from services.community.store import ready
from services.inference import routes as inference
from services.inference.agent_routes import register_agent_routes
from services.inference.agent_service import PersonalAgentService
from services.inference.agent_store import AgentStore
from services.inference.provider import OpenAICompatibleProvider
from services.inference.service import InferenceService
from services.runtime.lan_identity import activate, device_session, identity
from services.sync.replays import register_replays

BASE = 'https://dashscope.aliyuncs.com/compatible-mode/v1'
PUBLIC = {('GET', '/livez'), ('POST', '/v1/auth/device'), ('POST', '/v1/auth/activate'), ('POST', '/v1/auth/refresh')}
# 按现有端点名显式授权。增加业务路由不会自动对局域网开放。
ENABLED = set("""
auth_refresh auth_logout list_posts create_post get_post update_visibility delete_post
like_post unlike_post bookmark_post unbookmark_post list_comments create_comment list_circles
join_circle leave_circle follow_user unfollow_user submit_report list_blocks block_user
unblock_user list_knowledge get_today_quiz submit_quiz leaderboard_checkin get_leaderboard
send_friend_request list_friend_requests mark_friend_requests_seen respond_friend_request
list_conversations list_messages send_message mark_conversation_read
post_agent_turn get_agent_run cancel_agent_run decide_agent_card evaluate_proactive
get_memory patch_memory delete_memory recognize_equipment recognize_weight estimate_meal
post_workout_advice plan_coach prep_check
""".split())


def provider(config, executor):
    if config and (config.get('LYMMA_LLM_BASE_URL') != BASE or config.get('LYMMA_LLM_TEXT_MODEL') != 'qwen4-max'):
        raise ValueError('请核对 Mac 百炼地址与文本模型')
    return OpenAICompatibleProvider(
        base_url=BASE, text_model='qwen4-max', response_format_mode='json_object', disable_thinking=True,
        api_key='synthetic' if executor else config.get('LYMMA_LLM_API_KEY', ''), http_executor=executor,
        vision_model=config.get('LYMMA_LLM_VISION_MODEL') or 'disabled')


def create_lan_app(root: Path, *, config=None, executor=None) -> FastAPI:
    config = config or {}
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    accounts, memory, replays = [root / name for name in (
        'community/community.sqlite', 'agent/agent.sqlite', 'sync/replays.sqlite')]
    files = (accounts, memory, replays)
    marker = root / '.initialized'
    if marker.exists():
        for path in files:
            if not path.is_file() or not path.stat().st_size:
                raise RuntimeError('缺少已初始化的数据文件，拒绝重建')
            with closing(sqlite3.connect(path.as_uri() + '?mode=ro', uri=True)) as db:
                if db.execute('PRAGMA quick_check').fetchone() != ('ok',):
                    raise RuntimeError('数据校验失败')
    users = identity(root)
    store = AgentStore(memory)
    model = provider(config, executor)
    agent = PersonalAgentService(store, model, paired=True, default_timeout_seconds=3.6, online_timeout_seconds=8.0)

    @asynccontextmanager
    async def lifespan(app):
        try:
            yield
        finally:
            store.close()

    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None, redirect_slashes=False, lifespan=lifespan)
    community.register_routes(app, users)
    users._on_event = None
    inference.register_routes(app, InferenceService(model))
    register_agent_routes(app, agent)
    app.router.routes[:] = [route for route in app.routes if route.name in ENABLED]
    register_replays(app, replays)
    marker.touch()
    attempts = deque()
    vision = model.is_configured and model.vision_model != 'disabled'

    @app.get('/livez')
    async def live():
        return dict(service='lymma-lan', version=1)

    @app.get('/readyz')
    def health():
        ok = ready(accounts) and ready(replays) and memory.exists() and store.is_healthy()
        return JSONResponse(dict(ready=ok, text=model.is_configured, vision=vision), 200 if ok else 503)

    @app.post('/v1/auth/device')
    async def sign_in_device(request: Request):
        return await run_in_threadpool(device_session, users, community._extract_bearer(request),
                                       (await request.json()).get('accountKey'))

    @app.post('/v1/auth/activate')
    async def exchange(request: Request):
        return await run_in_threadpool(activate, users, (await request.json()).get('invite'))

    @app.post('/v1/agent/turns/cancel')
    def stop(request: Request):
        key = request.headers.get('idempotency-key', '').strip()
        if not key or len(key) > 96:
            raise ServiceError(422, 'invalid_key', '缺少请求编号')
        if not store.stop_turn(request.state.member, key, request.state.device):
            raise ServiceError(404, 'missing', '未找到请求')
        return dict(canceled=True)

    @app.get('/v1/agent/history')
    def history(request: Request):
        return store.history(request.state.member)

    def clear(subject, body, key):
        if body.get('confirm') is not True or type(body.get('revision')) is not int or not key or len(key) > 128:
            raise ServiceError(422, 'confirmation', '请确认清除当前版本')
        result = store.clear_history(subject, body['revision'], key)
        if result is None:
            raise ServiceError(409, 'stale', '历史已更新，请刷新')
        return result

    @app.delete('/v1/agent/history')
    async def delete_history(request: Request):
        return await run_in_threadpool(clear, request.state.member, await request.json(),
                                       request.headers.get('idempotency-key'))

    @app.middleware('http')
    async def gate(request: Request, call_next):
        started = time.monotonic()
        path = request.url.path
        headers = request.headers

        def error(status, code):
            return JSONResponse({'error': code}, status)

        if any(key in request.query_params for key in ('access_token', 'token', 'authorization')):
            return error(400, 'token_in_url')
        if any(k in headers for k in ('x-lymma-client-id', 'x-lymma-subject-id')):
            return error(403, 'untrusted_identity')
        limit = 760000 if path.startswith('/v1/inference/') else 128000
        length = headers.get('content-length', '0')
        if 'transfer-encoding' in headers or len(length) > 9 or not length.isdecimal() or int(length) > limit:
            return error(413, 'too_large')
        if (request.method, path) not in PUBLIC:
            token = community._extract_bearer(request)
            if not token:
                return error(401, 'credentials')
            try:
                user = await run_in_threadpool(users.authenticate, token)
                request.state.member = user['id']
                request.state.device = user['device']
            except ServiceError:
                return error(401, 'credentials')
            except sqlite3.Error:
                return error(503, 'storage')
        elif request.method == 'POST':
            while attempts and attempts[0] < started - 60:
                attempts.popleft()
            if len(attempts) >= 60:
                return error(429, 'retry_later')
            attempts.append(started)
        try:
            body = await request.json() if int(length) else {}
            if not isinstance(body, dict):
                return error(400, 'invalid_json')
            if path.startswith('/v1/inference/'):
                image = path.split('/')[-1] in ('equipment', 'weight', 'prep-check') or bool(body.get('imageBase64'))
                if headers.get('x-lymma-consent') != ('image' if image else 'text'):
                    return error(403, 'consent')
                if image and not vision:
                    return error(503, 'vision_disabled')
            if path == '/v1/posts' and request.method == 'POST' and (body.get('mediaIds') or not body.get('operationId')):
                return error(422, 'text_operation_required')
            response = await call_next(request)
        except (ValueError, RecursionError, TypeError):
            return error(400, 'invalid_request')
        except sqlite3.Error:
            return error(503, 'storage')
        tag = secrets.token_hex(8)
        response.headers['X-Request-ID'] = tag
        response.headers['Cache-Control'] = 'no-store'
        logging.getLogger('lymma.lan').info('request=%s endpoint=%s status=%d ms=%d', tag,
            getattr(request.scope.get('route'), 'name', 'unknown'), response.status_code,
            int((time.monotonic() - started) * 1000))
        return response

    return app
