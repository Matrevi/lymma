"""仅测试应用级别的合成数据，禁止本用例连外网。"""
import json
from unittest.mock import Mock

import pytest

from services.community import native_gateway as gateway
from services.community.service import ServiceError

RUN = 'qa-0000000000000001'
A, B = 'usr_' + 'a' * 32, 'usr_' + 'b' * 32


def test_replay_contract():
    payload = gateway.sample(RUN)
    gateway.validate(RUN, payload)
    for change in ({'owner_id': A}, {'consent': False}, {'counts': [0, 4, 7]},
                   {'item': dict(payload['item'], bpm=60)}, {'run': 'qa-0000000000000002'},
                   {'item': dict(payload['item'], schema=True)}):
        with pytest.raises(ServiceError):
            gateway.validate(RUN, dict(payload, **change))


def test_verification_and_lost_ack(tmp_path):
    with pytest.raises((OSError, ValueError)):
        gateway.AtomStore(tmp_path / 'missing')
    store = Mock(spec=gateway.AtomStore)
    store.get.side_effect = [None, None]
    with pytest.raises(ServiceError):
        gateway.save(store, A, RUN)
    store.get.side_effect = [None, gateway.sample(RUN)]
    store.insert.side_effect = OSError()
    assert gateway.save(store, A, RUN) is False
    snap = json.dumps(gateway.sample(RUN))
    assert gateway.checked_row(A, RUN, [A, RUN, snap, snap]) == gateway.sample(RUN)
    for row in ([B, RUN, snap, snap], [A, RUN, snap, '{}'], [A, RUN, '{}', '{}']):
        with pytest.raises(ServiceError):
            gateway.checked_row(A, RUN, row)


def test_exchanges_once_and_rotates(tmp_path):
    service = gateway.identity(tmp_path)
    ticket = gateway.invite(tmp_path)
    session = gateway.exchange(service, ticket)
    with pytest.raises(ServiceError):
        gateway.exchange(service, ticket)
    tokens = session['tokens']
    next_session = service.refresh(tokens['refreshToken'])
    assert next_session['user']['id'] == session['user']['id']
    with pytest.raises(ServiceError):
        service.authenticate(tokens['accessToken'])
    service.logout(next_session['tokens']['accessToken'])
    with pytest.raises(ServiceError):
        service.authenticate(next_session['tokens']['accessToken'])
