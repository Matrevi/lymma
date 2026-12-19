"""只在回环 HTTP 与独立临时数据库验证两名合成用户。"""
import json
import secrets

import pytest

from services.runtime.test_http import server  # noqa: F401


@pytest.mark.parametrize("server", [True], indirect=True)
def test_private_posts_and_session_rotation(server):
    _, send, _ = server

    def register(name):
        secret = secrets.token_hex(12)
        status, raw = send('/v1/auth/register', 'POST', dict(
            email=name + '@example.org', password=secret, confirmation=secret))
        assert status == 201
        return json.loads(raw)['tokens']

    first = register('synthetic-a')
    second = register('synthetic-b')
    status, body = send('/v1/posts', 'POST', dict(title='合成记录', text='synthetic-private-marker',
                                                  visibility='privateOnly'), first['accessToken'])
    assert status == 201
    path = '/v1/posts/' + json.loads(body)['id']
    assert send(path, token=first['accessToken'])[0] == 200
    assert send(path, token=second['accessToken'])[0] == 404
    assert send(path)[0] == 404
    status, raw = send('/v1/auth/refresh', 'POST', {'refreshToken': first['refreshToken']})
    assert status == 200
    current = json.loads(raw)['tokens']['accessToken']
    assert send(path, token=first['accessToken'])[0] == 401
    assert send(path, token=current)[0] == 200
    assert send('/v1/auth/logout', 'POST', token=current)[0] == 200
    assert send(path, token=current)[0] == 401
