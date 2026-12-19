"""网关进程可接受运维探测。

当环境变量 LYMMA_INFERENCE_API=1 时挂载 P3 `/v1/inference/*` 推理路由；
默认保持 provider='disabled' 且不暴露公开业务路由，兼容既有运维探针与零泄露基线检查。
"""

import os

from runtime import operations


def create_app(enable_api: bool | None = None):
    should_enable = (
        os.environ.get('LYMMA_INFERENCE_API', '0') == '1'
        if enable_api is None
        else enable_api
    )
    if not should_enable:
        return operations('inference', lambda: True, provider='disabled')

    from .routes import register_routes
    from .service import InferenceService

    service = InferenceService()
    application = operations('inference', lambda: True, provider=service.provider_status)
    register_routes(application, service)
    return application


app = create_app()
