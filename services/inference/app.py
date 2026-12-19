"""网关进程可接受运维探测。

- 当 LYMMA_INFERENCE_API=1 时挂载 P3 `/v1/inference/*` 推理路由；
- 当 LYMMA_AGENT_API=1 时挂载 P4 `/v1/agent/*` Personal Agent 路由（独立 SQLite WAL + FTS5）；
- 默认两者均关闭，保持 provider='disabled'、不创建任何 SQLite 文件且不暴露公开业务路由，
  兼容既有运维探针与 services/runtime/test_http.py 零泄露基线检查。
"""

import os
from pathlib import Path

from runtime import operations


def create_app(
    enable_api: bool | None = None,
    enable_agent: bool | None = None,
    agent_db_path: str | Path | None = None,
):
    should_enable_inference = (
        os.environ.get('LYMMA_INFERENCE_API', '0') == '1'
        if enable_api is None
        else enable_api
    )
    should_enable_agent = (
        os.environ.get('LYMMA_AGENT_API', '0') == '1'
        if enable_agent is None
        else enable_agent
    )

    if not should_enable_inference and not should_enable_agent:
        return operations('inference', lambda: True, provider='disabled')

    from .provider import OpenAICompatibleProvider

    provider = OpenAICompatibleProvider()
    provider_status = 'configured' if provider.is_configured else 'fallback'
    agent_store = None

    if should_enable_agent:
        from .agent_store import AgentStore

        if agent_db_path is None:
            data_dir = Path(os.environ.get('LYMMA_AGENT_DATA') or os.environ.get('LYMMA_DATA') or '/tmp/lymma-agent')
            agent_db_path = data_dir / 'agent.sqlite'
        agent_store = AgentStore(agent_db_path)

    def _ready() -> bool:
        return agent_store.is_healthy() if agent_store is not None else True

    capabilities: dict[str, str] = {'provider': provider_status}
    if should_enable_agent:
        capabilities['agent'] = 'enabled'
    application = operations('inference', _ready, **capabilities)

    if should_enable_inference:
        from .routes import register_routes
        from .service import InferenceService

        inference_service = InferenceService(provider=provider)
        register_routes(application, inference_service)

    if should_enable_agent and agent_store is not None:
        from .agent_routes import register_agent_routes
        from .agent_service import PersonalAgentService

        agent_service = PersonalAgentService(store=agent_store, provider=provider)
        register_agent_routes(application, agent_service)

    return application


app = create_app()
