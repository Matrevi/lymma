"""只提供运维端点。业务数据和凭据由服务各自管理。"""

from collections.abc import Callable

from fastapi import FastAPI
from fastapi.responses import JSONResponse, PlainTextResponse


def operations(service: str, ready: Callable[[], bool], **capabilities: str) -> FastAPI:
    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)

    @app.get('/livez')
    def live():
        return {'service': service, 'status': 'alive'}

    @app.get('/readyz')
    def readiness():
        ok = ready()
        return JSONResponse({'service': service, 'status': 'ready' if ok else 'unavailable',
                             **capabilities}, status_code=200 if ok else 503)

    @app.get('/metrics')
    def metrics():
        return PlainTextResponse(
            '# HELP lymma_service_ready Local infrastructure readiness only.\n'
            '# TYPE lymma_service_ready gauge\n'
            f'lymma_service_ready {int(ready())}\n',
            media_type='text/plain; version=0.0.4')

    return app
