"""P2 社区、认证与私聊 FastAPI / WebSocket 路由层。"""

from __future__ import annotations

import asyncio
import json
from typing import Any

from fastapi import FastAPI, Query, Request, Response, WebSocket, WebSocketDisconnect
from fastapi.responses import JSONResponse

from .service import CommunityService, ServiceError


class CommunityWebSocketHub:
    """轻量 WebSocket 变更广播中心（仅推送 scope/objectId/version/type 通知）。"""

    def __init__(self) -> None:
        self._connections: dict[WebSocket, str | None] = {}
        self._loop: asyncio.AbstractEventLoop | None = None

    async def connect(self, websocket: WebSocket, user_id: str | None) -> None:
        await websocket.accept()
        self._loop = asyncio.get_running_loop()
        self._connections[websocket] = user_id

    def disconnect(self, websocket: WebSocket) -> None:
        self._connections.pop(websocket, None)

    def publish_from_sync(self, event: dict[str, Any]) -> None:
        if not self._loop or self._loop.is_closed() or not self._connections:
            return
        self._loop.call_soon_threadsafe(lambda: asyncio.create_task(self.broadcast(event)))

    async def broadcast(self, event: dict[str, Any]) -> None:
        recipients = event.get('recipients')
        payload = {k: v for k, v in event.items() if k != 'recipients'}
        dead: list[WebSocket] = []
        for ws, user_id in list(self._connections.items()):
            if recipients is not None and user_id not in recipients:
                continue
            try:
                await ws.send_json(payload)
            except Exception:
                dead.append(ws)
        for ws in dead:
            self._connections.pop(ws, None)


def _extract_bearer(request: Request) -> str | None:
    header = request.headers.get('authorization', '')
    if header.lower().startswith('bearer '):
        token = header[7:].strip()
        return token or None
    return None


def _require_user(service: CommunityService, request: Request) -> dict[str, Any]:
    token = _extract_bearer(request)
    if not token:
        raise ServiceError(401, 'unauthorized', '缺少认证令牌')
    return service.authenticate(token)


def _optional_user_id(service: CommunityService, request: Request) -> str | None:
    token = _extract_bearer(request)
    if not token:
        return None
    return service.authenticate(token)['id']


async def _json_body(request: Request) -> dict[str, Any]:
    try:
        data = await request.json()
    except (ValueError, json.JSONDecodeError) as exc:
        raise ServiceError(400, 'invalid_json', '请求体必须是有效 JSON 对象') from exc
    if not isinstance(data, dict):
        raise ServiceError(400, 'invalid_json', '请求体必须是 JSON 对象')
    return data


def register_routes(app: FastAPI, service: CommunityService) -> CommunityWebSocketHub:
    """将全部 P2 认证、公开广场、好友私聊与 WebSocket 路由挂载到 FastAPI 应用。"""
    hub = CommunityWebSocketHub()
    service._on_event = hub.publish_from_sync

    @app.exception_handler(ServiceError)
    async def _handle_service_error(_request: Request, exc: ServiceError) -> JSONResponse:
        return JSONResponse(status_code=exc.status_code, content={'error': exc.code, 'message': exc.message})

    # --- P2-1: Auth ---

    @app.post('/v1/auth/register', status_code=201)
    async def auth_register(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return service.register(
            email=str(body.get('email', '')),
            password=str(body.get('password', '')),
            confirmation=body.get('confirmation'),
            display_name=body.get('displayName'),
        )

    @app.post('/v1/auth/login')
    async def auth_login(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return service.login(email=str(body.get('email', '')), password=str(body.get('password', '')))

    @app.post('/v1/auth/refresh')
    async def auth_refresh(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return service.refresh(refresh_token=str(body.get('refreshToken', '')))

    @app.post('/v1/auth/logout')
    async def auth_logout(request: Request) -> dict[str, Any]:
        token = _extract_bearer(request)
        if not token:
            raise ServiceError(401, 'unauthorized', '缺少认证令牌')
        return service.logout(token)

    @app.delete('/v1/me')
    async def delete_me(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.delete_account(user['id'])

    # --- P2-2: Posts / Circles / Interactions / Safety ---

    @app.get('/v1/posts')
    async def list_posts(
        request: Request,
        scope: str = Query(default='recommended'),
        circleId: str | None = Query(default=None),
        cursor: str | None = Query(default=None),
        limit: int = Query(default=20),
        fallbackSample: bool = Query(default=False),
    ) -> dict[str, Any]:
        viewer_id = _optional_user_id(service, request)
        return service.list_posts(
            scope=scope,
            viewer_id=viewer_id,
            circle_id=circleId,
            cursor=cursor,
            limit=limit,
            include_samples_when_empty=fallbackSample,
        )

    @app.post('/v1/posts', status_code=201)
    async def create_post(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.create_post(user['id'], body)

    @app.get('/v1/posts/{post_id}')
    async def get_post(post_id: str, request: Request) -> dict[str, Any]:
        viewer_id = _optional_user_id(service, request)
        return service.get_post(post_id, viewer_id=viewer_id)

    @app.patch('/v1/posts/{post_id}/visibility')
    async def update_visibility(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.update_post_visibility(post_id, user['id'], str(body.get('visibility', '')))

    @app.delete('/v1/posts/{post_id}')
    async def delete_post(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.delete_post(post_id, user['id'])

    @app.post('/v1/posts/{post_id}/like')
    async def like_post(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_like(post_id, user['id'], True)

    @app.delete('/v1/posts/{post_id}/like')
    async def unlike_post(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_like(post_id, user['id'], False)

    @app.post('/v1/posts/{post_id}/bookmark')
    async def bookmark_post(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_bookmark(post_id, user['id'], True)

    @app.delete('/v1/posts/{post_id}/bookmark')
    async def unbookmark_post(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_bookmark(post_id, user['id'], False)

    @app.get('/v1/posts/{post_id}/comments')
    async def list_comments(post_id: str, request: Request) -> dict[str, Any]:
        viewer_id = _optional_user_id(service, request)
        return {'items': service.list_comments(post_id, viewer_id=viewer_id)}

    @app.post('/v1/posts/{post_id}/comments', status_code=201)
    async def create_comment(post_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.add_comment(post_id, user['id'], str(body.get('text', '')))

    @app.get('/v1/circles')
    async def list_circles(request: Request) -> dict[str, Any]:
        viewer_id = _optional_user_id(service, request)
        return {'items': service.list_circles(viewer_id=viewer_id)}

    @app.post('/v1/circles/{circle_id}/join')
    async def join_circle(circle_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_circle_membership(user['id'], circle_id, True)

    @app.delete('/v1/circles/{circle_id}/join')
    async def leave_circle(circle_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_circle_membership(user['id'], circle_id, False)

    @app.post('/v1/follows/{target_user_id}')
    async def follow_user(target_user_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_follow(user['id'], target_user_id, True)

    @app.delete('/v1/follows/{target_user_id}')
    async def unfollow_user(target_user_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_follow(user['id'], target_user_id, False)

    @app.post('/v1/reports', status_code=201)
    async def submit_report(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.create_report(
            reporter_id=user['id'],
            target_type=str(body.get('targetType', '')),
            target_id=str(body.get('targetId', '')),
            reason=str(body.get('reason', '')),
        )

    @app.get('/v1/blocks')
    async def list_blocks(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return {'blockedUserIds': service.list_blocks(user['id'])}

    @app.post('/v1/blocks/{target_user_id}')
    async def block_user(target_user_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_block(user['id'], target_user_id, True)

    @app.delete('/v1/blocks/{target_user_id}')
    async def unblock_user(target_user_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.set_block(user['id'], target_user_id, False)

    # --- Knowledge / Quiz / Leaderboard / Media ---

    @app.get('/v1/knowledge')
    async def list_knowledge(category: str | None = Query(default=None)) -> dict[str, Any]:
        return {'items': service.list_knowledge(category=category)}

    @app.get('/v1/quiz/today')
    async def get_today_quiz(request: Request, localDate: str = Query(...)) -> dict[str, Any]:
        viewer_id = _optional_user_id(service, request)
        return service.get_today_quiz(local_date=localDate, viewer_id=viewer_id)

    @app.post('/v1/quiz/submit')
    async def submit_quiz(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.submit_quiz_answer(
            user_id=user['id'],
            quiz_id=str(body.get('quizId', '')),
            local_date=str(body.get('localDate', '')),
            selected_index=int(body.get('selectedIndex', -1)),
        )

    @app.post('/v1/leaderboard/checkin')
    async def leaderboard_checkin(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.checkin_leaderboard(
            user_id=user['id'],
            scope=str(body.get('scope', 'global')),
            local_date=str(body.get('localDate', '')),
            score=int(body.get('score', 1)),
        )

    @app.get('/v1/leaderboard')
    async def get_leaderboard(scope: str = Query(default='global'), limit: int = Query(default=20)) -> dict[str, Any]:
        return {'scope': scope, 'items': service.get_leaderboard(scope=scope, limit=limit)}

    @app.post('/v1/media/upload', status_code=201)
    async def upload_media(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        content_type = request.headers.get('content-type', 'application/octet-stream')
        raw = await request.body()
        return service.store_media(user['id'], content_type, raw)

    @app.get('/v1/media/{media_id}')
    async def download_media(media_id: str) -> Response:
        content_type, raw = service.load_media(media_id)
        return Response(content=raw, media_type=content_type)

    # --- P2-4: Friend Requests & Rich Chat ---

    @app.post('/v1/friends/requests', status_code=201)
    async def send_friend_request(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.send_friend_request(
            sender_id=user['id'],
            receiver_id=str(body.get('receiverId', '')),
            message=str(body.get('message', '')),
        )

    @app.get('/v1/friends/requests')
    async def list_friend_requests(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.list_friend_requests(user['id'])

    @app.post('/v1/friends/requests/mark-seen')
    async def mark_friend_requests_seen(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.mark_friend_requests_seen(user['id'])

    @app.post('/v1/friends/requests/{request_id}/respond')
    async def respond_friend_request(request_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.respond_friend_request(user['id'], request_id, str(body.get('action', '')))

    @app.get('/v1/conversations')
    async def list_conversations(request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return {'items': service.list_conversations(user['id'])}

    @app.get('/v1/conversations/{conversation_id}/messages')
    async def list_messages(conversation_id: str, request: Request, limit: int = Query(default=50)) -> dict[str, Any]:
        user = _require_user(service, request)
        return {'items': service.list_messages(conversation_id, user['id'], limit=limit)}

    @app.post('/v1/conversations/{conversation_id}/messages', status_code=201)
    async def send_message(conversation_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        body = await _json_body(request)
        return service.send_message(
            conversation_id=conversation_id,
            sender_id=user['id'],
            kind=str(body.get('kind', '')),
            payload=body.get('payload') if isinstance(body.get('payload'), dict) else {},
        )

    @app.post('/v1/conversations/{conversation_id}/mark-read')
    async def mark_conversation_read(conversation_id: str, request: Request) -> dict[str, Any]:
        user = _require_user(service, request)
        return service.mark_conversation_read(conversation_id, user['id'])

    # --- WebSocket ---

    @app.websocket('/ws/community')
    async def community_ws(websocket: WebSocket) -> None:
        token = websocket.query_params.get('token')
        user_id: str | None = None
        if token:
            try:
                user_id = service.authenticate(token)['id']
            except ServiceError:
                await websocket.close(code=4401)
                return
        await hub.connect(websocket, user_id)
        try:
            while True:
                incoming = await websocket.receive_text()
                if incoming.strip().lower() == 'ping':
                    await websocket.send_json({'type': 'pong'})
        except WebSocketDisconnect:
            hub.disconnect(websocket)
        except Exception:
            hub.disconnect(websocket)

    return hub
