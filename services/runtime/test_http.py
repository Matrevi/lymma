"""用真实回环 HTTP 验证运维入口，子进程仅接收临时数据目录。"""

import json
import os
import socket
import sqlite3
import subprocess
import sys
import time
from http.client import HTTPConnection
from pathlib import Path

import pytest


@pytest.fixture
def server(tmp_path, request):
    enable_api = getattr(request, "param", False)
    service = Path.cwd().name
    database = tmp_path / 'community.sqlite'
    listener = socket.socket()
    listener.bind(('127.0.0.1', 0))
    listener.listen()
    port = listener.getsockname()[1]
    log = tmp_path / 'server.log'
    with log.open('wb') as stream:
        process = subprocess.Popen(
            [sys.executable, '-m', 'uvicorn', service + '.app:app', '--fd', str(listener.fileno()),
             '--no-access-log'], cwd='..', pass_fds=(listener.fileno(),),
            env={'LYMMA_DATA': str(tmp_path), 'LYMMA_COMMUNITY_API': '1' if enable_api else '0'}, stdout=stream, stderr=stream)
    listener.close()

    def send(path, method="GET", payload=None, token=None):
        conn = HTTPConnection('127.0.0.1', port, timeout=2)
        try:
            headers = {'Content-Type': 'application/json'}
            if token:
                headers['Authorization'] = 'Bearer ' + token
            conn.request(method, path, body=json.dumps(payload) if payload is not None else None, headers=headers)
            resp = conn.getresponse()
            return resp.status, resp.read()
        finally:
            conn.close()

    try:
        for _ in range(100):
            if process.poll() is not None:
                pytest.fail(log.read_text())
            try:
                if send('/livez')[0] == 200:
                    break
            except OSError:
                pass
            time.sleep(0.05)
        else:
            pytest.fail('未能启动服务')
        yield service, send, database
    finally:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=10)
        assert 'synthetic-private-marker' not in log.read_text()


def test_probes_and_no_public_routes(server):
    service, request, database = server
    assert request('/livez')[0] == 200
    status, body = request('/readyz')
    assert status == 200 and service.encode() in body
    assert request('/v1/posts?q=synthetic-private-marker')[0] == 404
    assert request('/v1/inference/plan-coach')[0] == 404
    assert request('/docs')[0] == 404
    status, data = request('/metrics')
    assert status == 200 and b'lymma_service_ready 1' in data
    assert b'synthetic-private-marker' not in data
    if service == 'inference':
        assert b'disabled' in body and not database.exists()
    else:
        with sqlite3.connect(database) as db:
            assert db.execute('PRAGMA journal_mode').fetchone() == ('wal',)


def test_dependency_failure(server):
    service, request, database = server
    if service == 'community':
        with sqlite3.connect(database) as writer:
            writer.execute('BEGIN IMMEDIATE')
            assert request('/readyz')[0] == 503
            assert request('/livez')[0] == 200
        writer.close()
        assert request('/readyz')[0] == 200
        database.unlink()
        assert request('/readyz')[0] == 503
        assert not database.exists()
        database.write_bytes(b'synthetic damage')
        assert request('/readyz')[0] == 503
        assert database.read_bytes() == b'synthetic damage'
        assert b'lymma_service_ready 0' in request('/metrics')[1]
    else:
        assert request('/openapi.json')[0] == 404
        assert not list(database.parent.glob('*.sqlite*'))
    assert request('/livez')[0] == 200
