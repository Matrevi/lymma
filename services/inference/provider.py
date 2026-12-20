"""OpenAI 兼容视觉/文本推理上游适配器（纯标准库实现，零新增第三方依赖）。

行为规范：
1. 优先使用 response_format={"type": "json_schema", "json_schema": {..., "strict": True}}；
2. 若上游返回 HTTP 400 且不支持 json_schema，自动降级为 {"type": "json_object"} 重试一次；
3. 严格执行视觉 10.0 s / 文本 4.5 s 超时；
4. 任何错误消息或日志绝不包含 API Key 或原始图片字节。
"""

from __future__ import annotations

import json
import os
import re
import socket
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Any, Callable


class ProviderError(Exception):
    """上游模型调用异常（脱敏错误码，不含密钥）。"""

    def __init__(self, code: str, message: str, status_code: int = 502) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code


@dataclass(frozen=True)
class ProviderResponse:
    parsed: dict[str, Any]
    used_fallback_format: bool
    model: str


# 可注入 HTTP 执行器签名: (url, headers, body_bytes, timeout_seconds) -> (status_code, response_bytes)
HTTPExecutor = Callable[[str, dict[str, str], bytes, float], tuple[int, bytes]]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def default_http_executor(
    url: str,
    headers: dict[str, str],
    body: bytes,
    timeout: float,
) -> tuple[int, bytes]:
    req = urllib.request.Request(url=url, data=body, headers=headers, method='POST')
    try:
        with urllib.request.build_opener(NoRedirect).open(req, timeout=timeout) as resp:
            return int(resp.status), resp.read(1048576)
    except urllib.error.HTTPError as exc:
        try:
            err_body = exc.read(4096)
        except Exception:
            err_body = b''
        return int(exc.code), err_body
    except (urllib.error.URLError, TimeoutError, socket.timeout) as exc:
        raise ProviderError('upstream_timeout', '推理上游请求超时或不可达', status_code=504) from exc


class OpenAICompatibleProvider:
    """兼容 OpenAI Chat Completions 协议的视觉/文本结构化推理客户端。"""

    def __init__(
        self,
        base_url: str | None = None,
        api_key: str | None = None,
        vision_model: str | None = None,
        text_model: str | None = None,
        http_executor: HTTPExecutor | None = None,
        response_format_mode: str | None = None,
        disable_thinking: bool | None = None,
    ) -> None:
        self.base_url = (base_url or os.environ.get('LYMMA_LLM_BASE_URL', '')).rstrip('/')
        self.api_key = api_key if api_key is not None else os.environ.get('LYMMA_LLM_API_KEY', '')
        self.vision_model = vision_model or os.environ.get('LYMMA_LLM_VISION_MODEL', 'gpt-4o-mini')
        self.text_model = text_model or os.environ.get('LYMMA_LLM_TEXT_MODEL', 'gpt-4o-mini')
        self._executor = http_executor or default_http_executor
        raw_mode = (response_format_mode or os.environ.get('LYMMA_LLM_RESPONSE_FORMAT', 'auto')).strip().lower()
        self.response_format_mode = raw_mode if raw_mode in ('auto', 'json_object', 'json_schema') else 'auto'
        if disable_thinking is None:
            env_flag = os.environ.get('LYMMA_LLM_DISABLE_THINKING', '0').strip().lower()
            self.disable_thinking = env_flag in ('1', 'true', 'yes', 'on')
        else:
            self.disable_thinking = bool(disable_thinking)

    @property
    def is_configured(self) -> bool:
        return bool(self.base_url and self.api_key)

    def request_readonly_tool(self, *, name: str, description: str, question: str, timeout: float) -> str | None:
        """只接受单一指定函数的空参数调用。模型无权提供用户身份或分析样本。"""
        if not self.is_configured:
            return None
        payload = {
            'model': self.text_model,
            'messages': [{'role': 'user', 'content': question[:800]}],
            'tools': [{'type': 'function', 'function': {
                'name': name, 'description': description,
                'parameters': {'type': 'object', 'properties': {}, 'additionalProperties': False},
            }}],
            'tool_choice': {'type': 'function', 'function': {'name': name}},
            'max_tokens': 96,
        }
        if self.disable_thinking:
            payload['enable_thinking'] = False
        status, raw = self._executor(
            f'{self.base_url}/chat/completions',
            {'Content-Type': 'application/json', 'Authorization': f'Bearer {self.api_key}'},
            json.dumps(payload, ensure_ascii=False).encode('utf-8'), timeout,
        )
        if not 200 <= status < 300:
            return None
        try:
            calls = json.loads(raw)['choices'][0]['message']['tool_calls']
            if not isinstance(calls, list) or len(calls) != 1:
                return None
            call = calls[0]
            function = call['function']
            if (call['type'] == 'function' and function['name'] == name
                    and json.loads(function['arguments']) == {} and re.fullmatch(r'[\w-]{1,128}', call['id'], re.ASCII)):
                return call['id']
        except (ValueError, TypeError, KeyError, IndexError, RecursionError):
            pass
        return None

    def complete_structured(
        self,
        *,
        schema_name: str,
        json_schema: dict[str, Any],
        messages: list[dict[str, Any]],
        is_vision: bool,
        timeout: float,
    ) -> ProviderResponse:
        if not self.is_configured:
            raise ProviderError('provider_disabled', '未配置上游推理密钥或地址', status_code=503)

        model = self.vision_model if is_vision else self.text_model
        endpoint = f'{self.base_url}/chat/completions'
        headers = {
            'Content-Type': 'application/json',
            'Authorization': f'Bearer {self.api_key}',
        }

        base_payload: dict[str, Any] = {
            'model': model,
            'temperature': 0.2,
            'messages': messages,
        }
        if self.disable_thinking:
            base_payload['enable_thinking'] = False

        if self.response_format_mode == 'json_object' and schema_name not in ('personal_agent_reply', 'personal_training_turn', 'personal_meal_turn'):
            used_fallback = True
            direct_payload = {**base_payload, 'response_format': {'type': 'json_object'}}
            status, raw = self._executor(
                endpoint,
                headers,
                json.dumps(direct_payload, ensure_ascii=False).encode('utf-8'),
                timeout,
            )
        else:
            strict_payload = {
                **base_payload,
                'response_format': {
                    'type': 'json_schema',
                    'json_schema': {
                        'name': schema_name,
                        'strict': True,
                        'schema': json_schema,
                    },
                },
            }

            started = time.monotonic()
            status, raw = self._executor(
                endpoint,
                headers,
                json.dumps(strict_payload, ensure_ascii=False).encode('utf-8'),
                timeout,
            )
            used_fallback = False

            # 若兼容网关返回 400 不支持 json_schema，自动降级为 json_object 重试一次
            if status == 400 and self.response_format_mode == 'auto':
                remaining = timeout - (time.monotonic() - started)
                if remaining <= 0:
                    raise ProviderError('upstream_timeout', '推理上游请求超时', status_code=504)
                used_fallback = True
                fallback_payload = {**base_payload, 'response_format': {'type': 'json_object'}}
                status, raw = self._executor(
                    endpoint,
                    headers,
                    json.dumps(fallback_payload, ensure_ascii=False).encode('utf-8'),
                    remaining,
                )

        if status < 200 or status >= 300:
            raise ProviderError('upstream_error', f'推理上游返回异常状态码: {status}', status_code=502)

        parsed = self._extract_json_content(raw)
        return ProviderResponse(parsed=parsed, used_fallback_format=used_fallback, model=model)

    @staticmethod
    def _extract_json_content(raw: bytes) -> dict[str, Any]:
        try:
            envelope = json.loads(raw.decode('utf-8'))
            content = envelope['choices'][0]['message']['content']
            if isinstance(content, dict):
                return content
            if isinstance(content, str):
                cleaned = content.strip()
                if cleaned.startswith('```'):
                    lines = [line for line in cleaned.splitlines() if not line.strip().startswith('```')]
                    cleaned = '\n'.join(lines).strip()
                parsed = json.loads(cleaned)
                if isinstance(parsed, dict):
                    return parsed
        except (UnicodeDecodeError, json.JSONDecodeError, KeyError, IndexError, TypeError) as exc:
            raise ProviderError('invalid_upstream_json', '推理上游返回非合法结构化 JSON', status_code=502) from exc
        raise ProviderError('invalid_upstream_json', '推理上游未返回 JSON 对象', status_code=502)
