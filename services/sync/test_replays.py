"""仅测试应用级别的合成数据，禁止本用例连外网。"""
import pytest

from services.sync import replays as gateway
from services.community.service import ServiceError

RUN = 'qa-0000000000000001'
A = 'usr_' + 'a' * 32


def test_replay_contract():
    payload = gateway.sample(RUN)
    gateway.validate(RUN, payload)
    for change in ({'owner_id': A}, {'consent': False}, {'counts': [0, 4, 7]},
                   {'item': dict(payload['item'], bpm=60)}, {'run': 'qa-0000000000000002'},
                   {'item': dict(payload['item'], schema=True)}):
        with pytest.raises(ServiceError):
            gateway.validate(RUN, dict(payload, **change))
