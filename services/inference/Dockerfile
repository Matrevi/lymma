FROM python:3.13-slim-bookworm@sha256:f0fa218d5b06f9b9235024fa061cde2cb141f726de52134471053d2d9b5324a3
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /opt/lymma
COPY runtime/requirements.lock runtime/
RUN python -m pip install --no-cache-dir --only-binary=:all: --require-hashes -r runtime/requirements.lock
COPY runtime/__init__.py runtime/
COPY inference/app.py inference/provider.py inference/service.py inference/routes.py inference/agent_store.py inference/agent_guardrail.py inference/agent_service.py inference/agent_routes.py inference/
USER 10001:10001
EXPOSE 8000
CMD ["python", "-m", "uvicorn", "inference.app:app", "--host", "0.0.0.0", "--port", "8000", "--no-access-log", "--no-proxy-headers"]
