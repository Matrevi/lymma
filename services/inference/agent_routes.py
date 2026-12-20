"""P4 云端 Personal Agent FastAPI 路由层（RFC 9457 错误响应 + SSE 流式推送）。"""

from __future__ import annotations

import hashlib
import json
from typing import Any

from starlette.concurrency import run_in_threadpool
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, StreamingResponse

from .agent_guardrail import AgentProblem
from .agent_service import PersonalAgentService


async def _json_body(request: Request) -> dict[str, Any]:
    try:
        raw = await request.body()
        if not raw.strip():
            return {}
        data = json.loads(raw.decode('utf-8'))
    except (UnicodeDecodeError, ValueError, json.JSONDecodeError) as exc:
        raise AgentProblem(400, 'invalid_json', 'Invalid JSON Body', '请求体必须是有效 JSON 对象') from exc
    if not isinstance(data, dict):
        raise AgentProblem(400, 'invalid_json', 'Invalid JSON Body', '请求体必须是 JSON 对象')
    return data


def _resolve_subject_id(request: Request) -> str:
    """仅从服务端鉴权头解析主体标识，彻底忽略客户端请求体中伪造的 subject_id。"""
    if getattr(request.state, 'member', None):
        return request.state.member
    gateway_subject = request.headers.get('x-lymma-subject-id', '').strip()
    if gateway_subject:
        return gateway_subject[:64]
    auth = request.headers.get('authorization', '').strip()
    if auth.lower().startswith('bearer '):
        token = auth[7:].strip()
        if token:
            digest = hashlib.sha256(token.encode('utf-8')).hexdigest()[:24]
            return f'sub_{digest}'
    client_id = request.headers.get('x-lymma-client-id', '').strip()
    if client_id:
        return f'cli_{client_id[:48]}'
    raise AgentProblem(401, 'unauthorized', 'Unauthorized', '缺少有效认证头（Authorization 或 X-Lymma-Subject-Id）')


def _format_sse(event_name: str, data: dict[str, Any]) -> str:
    return f'event: {event_name}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n'


def register_agent_routes(app: FastAPI, service: PersonalAgentService) -> None:
    """将全部 `/v1/agent/*` 业务端点挂载到 FastAPI 应用。"""

    @app.exception_handler(AgentProblem)
    async def _handle_agent_problem(_request: Request, exc: AgentProblem) -> JSONResponse:
        return JSONResponse(
            status_code=exc.status,
            content=exc.to_problem_dict(),
            media_type='application/problem+json',
        )

    @app.post('/v1/agent/turns')
    async def post_agent_turn(request: Request) -> Any:
        subject_id = _resolve_subject_id(request)
        body = await _json_body(request)
        idem = request.headers.get('idempotency-key')
        accept = request.headers.get('accept', '').lower()

        if 'text/event-stream' in accept and not service.paired:
            # 预先校验隐私字段与非空输入，避免流开始后才报错
            events = await run_in_threadpool(lambda: list(service.stream_turn_events(subject_id, body, idempotency_key=idem)))

            def _gen():
                for evt in events:
                    yield _format_sse(evt['event'], evt['data'])

            return StreamingResponse(_gen(), media_type='text/event-stream')

        return await run_in_threadpool(service.handle_turn, subject_id, body, idempotency_key=idem,
                                       device=getattr(request.state, 'device', None))

    @app.get('/v1/agent/runs/{run_id}')
    async def get_agent_run(run_id: str, request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        return await run_in_threadpool(service.get_run, subject_id, run_id, getattr(request.state, 'device', None))

    @app.delete('/v1/agent/runs/{run_id}')
    async def cancel_agent_run(run_id: str, request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        return await run_in_threadpool(service.cancel_run, subject_id, run_id, getattr(request.state, 'device', None))

    @app.post('/v1/agent/cards/{card_id}/decide')
    async def decide_agent_card(card_id: str, request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        body = await _json_body(request)
        idem = request.headers.get('idempotency-key')
        return await run_in_threadpool(service.decide_card, subject_id, card_id, body, idempotency_key=idem,
                                       device=getattr(request.state, 'device', None))

    @app.post('/v1/agent/proactive/evaluate')
    async def evaluate_proactive(request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        body = await _json_body(request)
        return await run_in_threadpool(service.evaluate_proactive, subject_id, body)

    @app.post('/v1/agent/dreaming/run')
    async def run_dreaming(request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        body = await _json_body(request)
        return await run_in_threadpool(service.run_dreaming, subject_id, body)

    @app.get('/v1/agent/memory')
    async def get_memory(request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        return await run_in_threadpool(service.get_memory, subject_id)

    @app.patch('/v1/agent/memory')
    async def patch_memory(request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        body = await _json_body(request)
        return await run_in_threadpool(service.patch_memory_profile, subject_id, body)

    @app.delete('/v1/agent/memory')
    async def delete_memory(request: Request) -> dict[str, Any]:
        subject_id = _resolve_subject_id(request)
        body = await _json_body(request)
        return await run_in_threadpool(service.delete_memory, subject_id, body)
