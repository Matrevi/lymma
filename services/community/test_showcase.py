import pytest
from unittest.mock import Mock

from services.community.showcase import Showcase, command, subject, ServiceError

OWNER = 'usr_' + '0'*32
OP = dict(action='publish', id='a'*32, target='', value='run')


def test_only_preapproved_inputs():
    assert command(OP)[0] == OP['id']
    for changed in (dict(owner=OWNER),dict(room='demo'),dict(target='private'),dict(value='free'),
                    dict(action='message'),dict(id=True),dict(id=''),dict(value=None)):
        with pytest.raises(ServiceError):
            command(dict(OP,**changed))


def test_independent_receipt():
    store = Showcase.__new__(Showcase)
    store._request = Mock()
    good = dict(environment='showcase', version='a'*20, seq=1, receipt=OP['id'],
                view=dict(me=subject(OWNER), posts=[]))
    store._request.side_effect = [TimeoutError(), good]
    assert store.run(OWNER,'demo',OP) == good
    for changed in (dict(receipt=''),dict(view=dict(me='wrong',posts=[])),dict(version='a'*19),
                    dict(environment='wrong'),dict(seq=0)):
        store._request.side_effect = [good,dict(good,**changed)]
        with pytest.raises(ServiceError):
            store.run(OWNER,'demo',OP)


def test_all_quiz_ids_match_gateway():
    from tools.atomhouse.core_release import questions
    for q in questions():
        assert command(dict(OP,action='answer',target=q['id'],value='0'))[1]['target'] == q['id']
