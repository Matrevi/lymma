"""P3 云端 AI 推理网关 FastAPI 路由层。"""

from __future__ import annotations

import json
from typing import Any

from starlette.concurrency import run_in_threadpool
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

from .service import InferenceError, InferenceService


async def _json_body(request: Request) -> dict[str, Any]:
    try:
        data = await request.json()
    except (ValueError, json.JSONDecodeError) as exc:
        raise InferenceError(400, 'invalid_json', '请求体必须是有效 JSON 对象') from exc
    if not isinstance(data, dict):
        raise InferenceError(400, 'invalid_json', '请求体必须是 JSON 对象')
    return data


def _client_key(request: Request) -> str:
    if getattr(request.state, 'member', None):
        return request.state.member
    explicit = request.headers.get('x-lymma-client-id', '').strip()
    if explicit:
        return explicit[:64]
    if request.client and request.client.host:
        return request.client.host
    return 'anonymous'


def register_routes(app: FastAPI, service: InferenceService) -> None:
    """将全部 6 个 `/v1/inference/*` 业务端点挂载到 FastAPI 应用。"""

    @app.exception_handler(InferenceError)
    async def _handle_inference_error(_request: Request, exc: InferenceError) -> JSONResponse:
        return JSONResponse(status_code=exc.status_code, content={'error': exc.code, 'message': exc.message})

    @app.post('/v1/inference/equipment')
    async def recognize_equipment(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return await run_in_threadpool(service.recognize_equipment, body, client_key=_client_key(request))

    @app.post('/v1/inference/weight')
    async def recognize_weight(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return await run_in_threadpool(service.recognize_weight, body, client_key=_client_key(request))

    @app.post('/v1/inference/meal')
    async def estimate_meal(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return await run_in_threadpool(service.estimate_meal, body, client_key=_client_key(request))

    @app.post('/v1/inference/post-workout')
    async def post_workout_advice(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return await run_in_threadpool(service.post_workout_advice, body, client_key=_client_key(request))

    @app.post('/v1/inference/plan-coach')
    async def plan_coach(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return await run_in_threadpool(service.plan_coach, body, client_key=_client_key(request))

    @app.post('/v1/inference/prep-check')
    async def prep_check(request: Request) -> dict[str, Any]:
        body = await _json_body(request)
        return await run_in_threadpool(service.prep_check, body, client_key=_client_key(request))
