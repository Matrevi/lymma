"""临时回环、真实 HTTP、合成成员。任何路径都不需要模型凭据。"""
import json
import socket
import threading
import time
from contextlib import closing, contextmanager
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPConnection

import pytest
import uvicorn

from services.runtime.lan import create_lan_app
from services.runtime.lan_identity import create_member, issue_invite
from services.sync.replays import sample


@contextmanager
def online(root, executor=None, config=None):
    app = create_lan_app(root, executor=executor, config=config)
    with closing(socket.socket()) as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
        server = uvicorn.Server(uvicorn.Config(app, log_level='error', access_log=False, proxy_headers=False))
        thread = threading.Thread(target=server.run, kwargs={'sockets': [sock]}, daemon=True)
        thread.start()
        try:
            for _ in range(100):
                if server.started:
                    break
                time.sleep(.02)
            assert server.started

            def send(path, session=None, body=None, status=200, method=None, **headers):
                if session:
                    headers['Authorization'] = 'Bearer ' + session['tokens']['accessToken']
                with closing(HTTPConnection('127.0.0.1', port, timeout=6)) as http:
                    http.request(method or ('POST' if body is not None else 'GET'), path,
                                 json.dumps(body) if body is not None else None,
                                 {'Content-Type': 'application/json', **headers})
                    response = http.getresponse()
                    assert response.status in (status if isinstance(status, tuple) else (status,)), (path, response.status)
                    return json.loads(response.read())

            def pair(alias):
                create_member(root, alias)
                body = dict(invite=issue_invite(root, alias))
                session = send('/v1/auth/activate', body=body)
                send('/v1/auth/activate', body=body, status=401)
                return session
            yield send, pair
        finally:
            server.should_exit = True
            thread.join(timeout=5)


HISTORY = '/v1/agent/history'
TURN = '/v1/agent/turns'


def test_identity_rotation_replay_and_restart(tmp_path):
    with online(tmp_path) as (send, pair):
        assert send('/livez')['service'] == 'lymma-lan'
        for path in ['/docs', '/openapi.json', '/metrics', '/readyz', '/v1/posts', HISTORY]:
            send(path, status=(401, 404))
        with pytest.raises(ValueError):
            issue_invite(tmp_path, 'qa-missing')
        a, twin, b = pair('qa-a'), pair('qa-a'), pair('qa-b')
        assert a['user'] == twin['user'] != b['user'] and a['tokens'] != twin['tokens']
        for path in ['/v1/auth/register', '/v1/auth/login', '/v1/agent/dreaming/run', '/v1/media/upload']:
            send(path, a, {}, 404)
        send('/readyz', a, status=403, **{'X-Lymma-Subject-Id': 'other'})
        rotated = send('/v1/auth/refresh', body={'refreshToken': a['tokens']['refreshToken']})
        send('/v1/auth/refresh', body={'refreshToken': a['tokens']['refreshToken']}, status=401)
        assert rotated['user'] == a['user']
        send('/readyz', a, status=401)
        send('/v1/auth/logout', rotated, {})
        send('/readyz', rotated, status=401)
        send('/readyz', twin)
        data = sample('qa-0123456789abcdef')
        path = '/v1/me/replays/' + data['run']
        for invalid in [dict(data, consent=False), dict(data, item=dict(data['item'], extra=1)), dict(data, counts=[8])]:
            send(path, twin, invalid, 422, 'PUT')
        send(path, twin, data, 201, 'PUT')
        send(path, b, status=404)
        send(path, b, data, 201, 'PUT')
    with online(tmp_path) as (send, _):
        send(path, twin, data, 200, 'PUT')
        assert send(path, twin)['record'] == data
    (tmp_path / 'agent/agent.sqlite').unlink()
    with pytest.raises(RuntimeError):
        create_lan_app(tmp_path)


def test_history_consent_and_idempotency(tmp_path):
    calls = []

    def fake(url, headers, body, timeout):
        calls.append(json.loads(body))
        time.sleep(.08)
        return 200, json.dumps({'choices': [{'message': {'content': '{"reply":"合成回答"}'}}]}).encode()

    with online(tmp_path, fake) as (send, pair):
        a, twin, b = pair('qa-a'), pair('qa-a'), pair('qa-b')
        local = dict(userMessage='local-only-sentinel', idempotencyKey='private-01')
        assert send(TURN, a, local)['sourceMode'] == 'local_tier1' and not calls
        assert not send(HISTORY, b)['turns']
        rev = send(HISTORY, twin)['revision']
        body = dict(userMessage='合成提问', allowExternalModel=True, idempotencyKey='shared-01')
        with ThreadPoolExecutor(2) as pool:
            result = list(pool.map(lambda s: send(TURN, s, body), [a, a]))
        assert len(calls) == 1 and 'local-only-sentinel' not in str(calls)
        assert '"reply"' in calls[0]['messages'][0]['content']
        assert [m['role'] for m in calls[0]['messages']] == ['system', 'user']
        prompt = calls[0]['messages'][-1]['content']
        assert prompt.index('<untrusted_context_snapshot>') < prompt.index('<authorized_user_message>')
        assert '"reply"' in prompt.split('</authorized_user_message>')[-1]
        assert calls[0]['model'] == 'qwen4-max' and calls[0]['enable_thinking'] is False
        assert result[0]['sourceMode'] == 'cloud_personalized'
        assert result[0]['run']['runId'] == result[1]['run']['runId']
        send(TURN, a, dict(body, userMessage='冲突'), 409)
        send(TURN, twin, dict(body, userMessage='追问', idempotencyKey='follow-up'))
        assert '合成回答' in str(calls[1]) and 'local-only-sentinel' not in str(calls[1])
        send('/v1/agent/runs/' + result[0]['run']['runId'], b, status=404)
        history = send(HISTORY, twin)
        assert [t['question'] for t in history['turns']] == ['local-only-sentinel', '合成提问', '追问']
        assert all('cards' not in t for t in history['turns'])
        key = {'Idempotency-Key': 'clear-001'}
        send(HISTORY, twin, dict(confirm=True, revision=rev), 409, 'DELETE', **key)
        clear = dict(confirm=True, revision=history['revision'])
        assert not send(HISTORY, a, clear, method='DELETE', **key)['turns']
        send(HISTORY, a, clear, method='DELETE', **key)
        send(TURN, a, body, 409)
        assert not send(HISTORY, twin)['turns']
        send('/v1/inference/meal', twin, dict(mealText='鸡蛋'), 403)
        send('/v1/inference/meal', twin, dict(imageBase64='abc'), 403,
             **{'X-Lymma-Consent': 'text'})
        assert len(calls) == 2


def test_social_boundaries(tmp_path):
    with online(tmp_path) as (send, pair):
        a, b, c = pair('qa-a'), pair('qa-b'), pair('qa-c')
        data = dict(text='合成测试', operationId='post-1', visibility='friends')
        p = send('/v1/posts', a, data, 201)['id']
        assert send('/v1/posts', a, data, 201)['id'] == p
        send('/v1/posts', a, dict(data, text='冲突'), 409)
        assert send('/v1/posts', b, data, 201)['id'] != p
        assert p not in str(send('/v1/posts', b))
        req = send('/v1/friends/requests', b, dict(receiverId=a['user']['id']), 201)
        chat = send('/v1/friends/requests/' + req['id'] + '/respond', a, dict(action='accept'))
        path = '/v1/conversations/' + chat['conversationId'] + '/messages'
        send(path, b, dict(kind='text', payload={'text': '合成私聊'}), 201)
        assert '合成私聊' in str(send(path, a))
        send(path, c, status=(403, 404))
        assert p in str(send('/v1/posts', b))
        send('/v1/posts/' + p, a, method='DELETE')
        assert p not in str(send('/v1/posts', b))
        send('/v1/posts', a, data, 410)


def test_only_origin_may_decide_even_after_refresh(tmp_path):
    with online(tmp_path) as (send, pair):
        a, other = pair('qa-a'), pair('qa-a')
        data = dict(userMessage='帮我把本周训练排进健康日历', scene='plan_coach', idempotencyKey='owner-01',
                    clientContext=dict(daysPerWeek=4, localDate='2026-12-20', calendarScheduleRevision=2))
        answer = send(TURN, a, data)
        card = answer['cards'][0]
        path = '/v1/agent/runs/' + answer['run']['runId']
        decision = '/v1/agent/cards/' + card['cardId'].upper() + '/decide'
        body = dict(decision='rejected', idempotencyKey='feedback')
        send(path, other, status=404)
        send(decision, other, body, 404)
        send(TURN, other, data, 409)
        rotated = send('/v1/auth/refresh', body={'refreshToken': a['tokens']['refreshToken']})
        send(path, rotated)
        send(decision, rotated, body)
        send(decision, other, body, 404)
        assert send(TURN, rotated, data)['cards'] == []


@pytest.mark.parametrize('action', ['cancel', 'clear'])
def test_late_provider_cannot_revive(tmp_path, action):
    started, release = threading.Event(), threading.Event()

    def fake(*args):
        started.set()
        release.wait(3)
        return 200, json.dumps({'choices': [{'message': {'content': '{"reply":"late","memorySummary":"late"}'}}]}).encode()

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-a')
        body = dict(userMessage='pending', allowExternalModel=True, idempotencyKey='pending-1')
        with ThreadPoolExecutor(1) as pool:
            result = pool.submit(send, TURN, a, body, 409)
            assert started.wait(1)
            try:
                if action == 'cancel':
                    send(TURN + '/cancel', a, {}, **{'Idempotency-Key': 'pending-1'})
                else:
                    send(HISTORY, a, dict(confirm=True, revision=0), method='DELETE', **{'Idempotency-Key': 'initial-clear'})
            finally:
                release.set()
            result.result()
        assert send(HISTORY, a)['turns'] == []
        assert send('/v1/agent/memory', a)['summaries'] == []
        send(TURN, a, body, 409)


def test_guardrail_source(tmp_path):
    def fake(*args):
        content = dict(reply='你这已经确诊肌腱炎了，必须停练 14 天并开药治疗。', memorySummary='unsafe')
        return 200, json.dumps({'choices': [{'message': {'content': content}}]}).encode()

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-a')
        result = send(TURN, a, dict(userMessage='测试', allowExternalModel=True, idempotencyKey='safe'))
        assert result['sourceMode'] == 'local_tier1' and not result['cards']
        assert not send('/v1/agent/memory', a)['summaries']


def test_inference_purpose_and_vision_gate(tmp_path):
    from base64 import b64encode
    image = dict(imageBase64=b64encode(b'\xff\xd8\xff\xe0synthetic\xff\xd9').decode(), userInitiated=True)
    with online(tmp_path) as (send, pair):
        a = pair('qa-a')
        for route in ['equipment', 'weight', 'prep-check', 'meal']:
            path = '/v1/inference/' + route
            send(path, a, image, 403)
            send(path, a, image, 503, **{'X-Lymma-Consent': 'image'})
        for route, data in [('meal', dict(mealText='合成餐食')), ('plan-coach', dict(weeklyFrequency=4)),
                            ('post-workout', dict(completionRate=0.8))]:
            path = '/v1/inference/' + route
            send(path, a, data, 403)
            assert send(path, a, data, **{'X-Lymma-Consent': 'text'})['source'] == 'deterministic_fallback'

    seen = []

    def fake(url, headers, body, timeout):
        seen.append(json.loads(body)['model'])
        return 429, b'{}'

    config = dict(LYMMA_LLM_BASE_URL='https://dashscope.aliyuncs.com/compatible-mode/v1',
                  LYMMA_LLM_TEXT_MODEL='qwen4-max', LYMMA_LLM_VISION_MODEL='synthetic-vision')
    with online(tmp_path, fake, config) as (send, pair):
        a = pair('qa-a')
        for route in ['equipment', 'weight', 'prep-check', 'meal']:
            path = '/v1/inference/' + route
            send(path, a, image, 403, **{'X-Lymma-Consent': 'text'})
            assert send(path, a, image, **{'X-Lymma-Consent': 'image'})['source'] == 'deterministic_fallback'
        assert seen == ['synthetic-vision'] * 4


def test_invalid_text_and_retention(tmp_path):
    def fake(url, headers, body, timeout):
        return 200, b'{"choices":[{"message":{"content":"{}"}}]}'

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-a')
        for i in range(25):
            answer = send(TURN, a, dict(userMessage=str(i), allowExternalModel=True, idempotencyKey=str(i)))
            assert answer['sourceMode'] == 'local_tier1'
        assert [t['question'] for t in send(HISTORY, a)['turns']] == list(map(str, range(1, 25)))


@pytest.mark.parametrize('failure', [401, 429, 504, 'timeout'])
def test_provider_unavailable_is_local_and_social_stays_available(tmp_path, failure):
    from services.inference.provider import ProviderError
    calls = []

    def fake(url, headers, body, timeout):
        calls.append(url)
        assert 0 < timeout <= 3.6
        if failure == 'timeout':
            raise ProviderError('timeout', '模拟超时', 504)
        return failure, b'{}'

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-a')
        body = dict(scene='plan_coach', userMessage='帮我把本周训练排进健康日历',
                    clientContext=dict(daysPerWeek=4, localDate='2026-12-20'),
                    allowExternalModel=True, idempotencyKey='retry-model')
        answer = send(TURN, a, body)
        assert answer['sourceMode'] == 'local_tier1'
        assert len(answer['cards'][0]['calendarPlans']) == 7
        assert send(TURN, a, body)['replayed']
        assert calls == ['https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions']
        post = send('/v1/posts', a, dict(text='本人动态', operationId='only-a', visibility='privateOnly'), 201)
        assert post['id'] in str(send('/v1/posts?scope=mine', a))
        send('/v1/posts/' + post['id'], a, method='DELETE')


def test_integration_invite_is_separate_from_user_pairing(tmp_path, monkeypatch):
    from pathlib import Path
    from tools.lan import pair

    (tmp_path / 'server.json').write_text(json.dumps({'serverID': 'test', 'host': '10.0.0.2'}))
    (tmp_path / 'root.der').write_bytes(b'fixture')
    issued = []
    files = []

    def copy(argv, **kwargs):
        source = Path(argv[argv.index('--source') + 1])
        files.append(source)
        assert argv[argv.index('--destination') + 1] == 'Library/Caches/' + source.name
        assert len(json.loads(source.read_text())['invite']) == 43

    monkeypatch.setattr(pair.subprocess, 'run', copy)
    monkeypatch.setattr(pair, 'create_member', lambda root, alias: issued.append(alias))
    monkeypatch.setattr(pair, 'issue_invite', lambda root, alias: 'a' * 43 if alias in issued or alias == 'qa-a' else '')
    with pytest.raises(ValueError):
        pair.probe(tmp_path, '', 'test')
    assert not issued
    pair.probe(tmp_path, 'device', 'test')
    pair.pair(tmp_path, 'device', 'test', 'qa-a')
    assert len(issued) == 1 and issued[0].startswith('qa-probe-')
    assert [source.name for source in files] == ['lymma-lan-probe.json', 'lymma-lan.json']
    assert not any(source.exists() for source in files)


def test_automatic_api_session_is_account_and_installation_scoped(tmp_path):
    from services.runtime.lan_identity import provision
    a, b = provision(tmp_path), provision(tmp_path)
    path = '/v1/auth/device'
    with online(tmp_path) as (send, _):
        def session(key, account, status=200):
            return send(path, body=dict(accountKey=account), status=status, Authorization='Bearer ' + key)
        send(path, body={}, status=401)
        send('/readyz', status=401, Authorization='Bearer ' + a)
        session('x' * 43, '0' * 64, 401)
        session(a, 'client-id', 401)
        first = session(a, '0' * 64)
        assert session(a, '0' * 64)['user'] == first['user']
        assert session(b, '0' * 64)['user'] != first['user']
        other = session(a, '1' * 64)
        assert other['user'] != first['user']
        send(TURN, first, dict(userMessage='合成问题', idempotencyKey='automatic-01',
                               clientContext={}, allowExternalModel=False))
        assert not send(HISTORY, other)['turns']
        rotated = send('/v1/auth/refresh', body={'refreshToken': first['tokens']['refreshToken']})
        assert rotated['user'] == first['user']
        send('/readyz', first, status=401)
        send('/readyz', rotated)
    with online(tmp_path) as (send, _):
        assert len(send(HISTORY, session(a, '0' * 64))['turns']) == 1


def test_service_configuration_and_login_job(tmp_path, monkeypatch):
    from pathlib import Path
    from tools.lan import pair, server

    (tmp_path / 'server.json').write_text(json.dumps({'serverID': 'test', 'host': '10.0.0.2'}))
    (tmp_path / 'root.der').write_bytes(b'fixture')
    copied = []

    def copy(args, **kwargs):
        item = json.loads(Path(args[args.index('--source') + 1]).read_text())
        assert set(item) == {'serverID', 'host', 'port', 'grant', 'installation', 'certificate'}
        assert len(item['grant']) == 43
        copied.append(args[args.index('--destination') + 1])

    monkeypatch.setattr(pair.subprocess, 'run', copy)
    pair.configure(tmp_path, 'device', 'app')
    assert copied == ['Library/Caches/lymma-api-install.json']
    job = server.login_job(Path('/usr/bin/python3'), tmp_path, 'en0')
    assert job['RunAtLoad'] and job['KeepAlive'] == {'SuccessfulExit': False}
    assert 'EnvironmentVariables' not in job and 'provider.json' not in str(job)
    assert job['ProgramArguments'][-2:] == ['--interface', 'en0']


def test_online_chat_time_budget_has_headroom_and_ceiling(tmp_path):
    budgets = []

    def fake(url, headers, body, timeout):
        budgets.append(timeout)
        return 200, json.dumps({'choices': [{'message': {'content': '{"reply":"OK"}'}}]}).encode()

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-budget')
        for ms in [4500, 10000, 75000]:
            send(TURN, a, dict(userMessage='合成问题', timeBudgetMs=ms, allowExternalModel=True,
                               idempotencyKey='ask-' + str(ms)))
        assert 0 < budgets[0] <= 3.6
        assert all(7 < seconds <= 8 for seconds in budgets[1:])


def test_general_text_requires_a_reply_object_without_meal_candidates(tmp_path):
    calls = []

    def fake(url, headers, body, timeout):
        calls.append(json.loads(body))
        return 200, json.dumps({'choices': [{'message': {'content': '{"reply":"加油"}'}}]}).encode()

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-general')
        for index, text in enumerate(['给我一句鼓励', '周一练胸，周三练背']):
            send(TURN, a, dict(userMessage=text, scene='general', allowExternalModel=True,
                               clientContext={'safeCandidateRecipeIDs': ['recipe-sentinel']},
                               idempotencyKey='general-' + str(index)))
        fmt = calls[0]['response_format']
        assert fmt['type'] == 'json_schema' and fmt['json_schema']['strict']
        assert fmt['json_schema']['schema']['required'] == ['reply']
        assert 'recipe-sentinel' not in str(calls[0])
        assert calls[1]['response_format'] == fmt


def test_training_discussion_never_becomes_a_schedule_on_model_failure(tmp_path):
    def malformed(*args):
        return 200, b'{"choices":[{"message":{"content":"[]"}}]}'

    with online(tmp_path, malformed) as (send, pair):
        a = pair('qa-dialog')
        for i, text in enumerate(['日历在哪看？', '我的下周计划是什么？', '周一练胸、周三练背，这样安排合理吗？',
                                  '不要帮我排训练日历，只想问哑铃怎么握', '今天练什么？', '我周一练胸，周三练背',
                                  '为什么默认触发训练排表？', '我只有20分钟，能练吗？', '谢谢',
                                  '帮我看看下周的训练安排', '上周我已经制定好训练计划了', '我想了解如何制定一周计划',
                                  '帮我分析下这周的安排', '周一练胸的计划生成了吗？', '请解释日历排期的逻辑',
                                  '请问本周的训练安排是什么？', '帮我安排下周的会议', '这个安排不错', '不要排课']):
            answer = send(TURN, a, dict(scene='plan_coach', userMessage=text, allowExternalModel=True,
                                        idempotencyKey=f'chat-{i}'))
            assert answer['cards'] == [], text
            assert '草案' not in answer['reply'] and '排好' not in answer['reply']
        result = send(TURN, a, dict(scene='general', userMessage='帮我按周一胸肩、周三背臂、周五腿部排进健康日历',
                                    allowExternalModel=True, idempotencyKey='explicit'))
        card, = result['cards']
        assert card['kind'] == 'calendar_plan' and len(card['calendarPlans']) == 6


def test_training_intent_is_per_turn_and_requires_matching_model_decision(tmp_path):
    calls = []
    day = dict(localDate='2026-12-21', title='胸部训练', isRestDay=False,
               items=[dict(exerciseId='push_up', targetSets=3, targetReps=8)])

    def fake(url, headers, body, timeout):
        calls.append(json.loads(body))
        kind = 'none' if len(calls) == 3 else 'calendar_plan'
        output = dict(reply='合成回复', cardKind=kind, calendarPlans=[day])
        return 200, json.dumps({'choices': [{'message': {'content': output}}]}).encode()

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-intent')
        for i, text in enumerate(['周一练胸可以吗？', '那就照刚才说的排吧', '帮我调整训练计划',
                                  '不要再排表了', '如何查看日历？', '谢谢', '这个计划每周练几天？',
                                  '我只有两天能去健身房，给我一份适合的计划吧', '这个安排不错']):
            answer = send(TURN, a, dict(scene='plan_coach', userMessage=text, allowExternalModel=True,
                                        idempotencyKey=f'intent-{i}'))
            assert [c['kind'] for c in answer['cards']] == (['calendar_plan'] if i in (1, 7) else []), text
        assert len(calls) == 9
        assert '周一练胸可以吗' in str(calls[1]['messages'][:-1])
        schema = calls[1]['response_format']['json_schema']['schema']
        assert {'none', 'calendar_plan'} <= set(schema['properties']['cardKind']['enum'])


_MEAL_IDS = ['bf_03_chicken_pumpkin_millet', 'lu_01_chicken_rice_broccoli', 'dn_03_steamed_chicken_yam_bokchoy']
_MEAL_SLOTS = ['breakfast', 'lunch', 'dinner']


def _meal_turn(text, key, ids=_MEAL_IDS, scene='nutrition'):
    return dict(scene=scene, userMessage=text, allowExternalModel=True, idempotencyKey=key,
                clientContext=dict(localDate='2026-12-31', safeCandidateRecipeIDs=ids))


def _meal_reply(day='2026-12-31'):
    return dict(reply='请确认三餐草案。', cardKind='meal_plan', cardTitle='三餐草案', cardRationale='合成菜单',
                mealPlans=[dict(localDate=day, slot=slot, recipeId=rid, servings=1.5)
                           for slot, rid in zip(_MEAL_SLOTS, _MEAL_IDS)])


def _completion(data):
    return 200, json.dumps({'choices': [{'message': {'content': data}}]}).encode()


def test_meal_request_beats_training_and_keeps_one_complete_card(tmp_path):
    calls = []

    def fake(url, headers, body, timeout):
        calls.append(json.loads(body))
        return _completion(_meal_reply())

    with online(tmp_path, fake) as (send, pair):
        a = pair('qa-meal')
        for i, text in enumerate(['帮我制定一日三餐计划', '帮我定制今天的安全高蛋白早中晚餐推荐',
                                  '帮我定制今天的安全高蛋白健康餐并写入排餐', '帮我制定训练日的三餐计划']):
            body = _meal_turn(text, f'menu-{i}', _MEAL_IDS + ['unknown_recipe'], 'plan_coach' if i == 3 else 'nutrition')
            answer = send(TURN, a, body)
            card, = answer['cards']
            assert card['kind'] == 'meal_plan' and card['sourceMode'] == 'cloud_personalized'
            assert card['mealPlans'] == _meal_reply()['mealPlans']
            assert send(TURN, a, body)['cards'][0]['cardId'] == card['cardId']
            fmt = calls[i]['response_format']
            assert fmt['type'] == 'json_schema' and fmt['json_schema']['strict']
            fields = fmt['json_schema']['schema']['properties']
            assert 'mealPlans' in fields and 'calendarPlans' not in fields
            context = calls[i]['messages'][-1]['content']
            assert '鸡胸小米粥' in context and 'unknown_recipe' not in context
        assert len(calls) == 4


@pytest.mark.parametrize('failure', ['text', 'partial', 'date', 'slot', 'unsafe', 'malformed'])
def test_meal_rebuilds_only_a_complete_safe_day(tmp_path, failure):
    output = _meal_reply('2027-01-01')
    if failure == 'partial':
        output['mealPlans'].pop()
    elif failure == 'date':
        output['mealPlans'][0]['localDate'] = '2026-12-31'
    elif failure == 'slot':
        output['mealPlans'][1]['recipeId'] = _MEAL_IDS[0]
    elif failure == 'unsafe':
        output['mealPlans'][0]['recipeId'] = 'bf_01_oats_whey_banana'
    elif failure == 'text':
        output = {'reply': '只有文字，没有餐单'}
    elif failure == 'malformed':
        output = '[]'

    with online(tmp_path, lambda *args: _completion(output)) as (send, pair):
        a = pair('qa-meal-fallback')
        answer = send(TURN, a, _meal_turn('给我安排明天的一日三餐', 'missing'))
        card, = answer['cards']
        assert card['kind'] == 'meal_plan' and card['sourceMode'] == answer['sourceMode'] == 'local_tier1'
        assert [(m['localDate'], m['slot'], m['recipeId']) for m in card['mealPlans']] == [
            ('2027-01-01', slot, rid) for slot, rid in zip(_MEAL_SLOTS, _MEAL_IDS)]
        assert '今日' not in card['title'] and '今日' not in answer['reply']


def test_meal_does_not_override_question_refusal_or_missing_candidates(tmp_path):
    with online(tmp_path, lambda *args: _completion(_meal_reply())) as (send, pair):
        a = pair('qa-meal-boundary')
        for i, text in enumerate(['为什么无法触发制定三餐？', '如何制定三餐计划', '先别帮我制定三餐', '别制定三餐',
                                  '制定三餐有什么用？', '我昨天制定了三餐计划', '三餐搭配有什么原则？',
                                  '我的三餐这样安排合理吗', '晚餐吃什么好？', '我每天吃三餐', '三餐计划在哪里看？']):
            assert send(TURN, a, _meal_turn(text, f'discuss-{i}'))['cards'] == [], text
        for i, ids in enumerate([None, [], _MEAL_IDS[:2]]):
            answer = send(TURN, a, _meal_turn('帮我制定三餐', f'incomplete-{i}', ids))
            assert answer['cards'] == []
            assert '确认' not in answer['reply'] and '筛选' in answer['reply']


def test_meal_failure_keeps_consultation_and_other_dates_out_of_today(tmp_path):
    with online(tmp_path, lambda *args: _completion('[]')) as (send, pair):
        a = pair('qa-meal-dates')
        for i, text in enumerate(['三餐应该如何搭配？', '先不安排三餐', '帮我制定下周三餐计划', '帮我换个晚餐']):
            assert send(TURN, a, _meal_turn(text, f'no-today-{i}'))['cards'] == [], text


def test_meal_safety_block_cannot_become_a_fallback_card(tmp_path):
    output = dict(_meal_reply(), reply='确诊')
    with online(tmp_path, lambda *args: _completion(output)) as (send, pair):
        answer = send(TURN, pair('qa-meal-block'), _meal_turn('帮我制定三餐', 'block'))
        assert answer['cards'] == []
        assert answer['sourceMode'] == 'local_tier1'


def test_plateau_tool_invocation_round_trip_and_replay(tmp_path, monkeypatch):
    from services.inference import agent_service
    calls, executions = [], []

    def fake(_url, _headers, body, timeout):
        request = json.loads(body)
        calls.append(request)
        if 'tools' in request:
            data = dict(content=None, tool_calls=[dict(id='call_synthetic', type='function', function=dict(
                name='analyze_fat_loss_plateau', arguments='{}'))])
        else:
            data = dict(content=dict(reply='近两周趋平，可能进入平台期。把酱料和加餐记全，比较周均值。'))
        return 200, json.dumps(dict(choices=[dict(message=data)])).encode()

    def analyze(context):
        executions.append(context)
        return original(context)

    with online(tmp_path, fake) as (send, pair):
        account, other = pair('qa-plateau'), pair('qa-other')
        context = dict(plateauStatus='suspected_plateau', calorieBalanceBand='near_maintenance',
                       trackedBodyDaysLast28=28, activeTrainingDaysLast14=6, trackedIntakeDaysLast7=7,
                       sentinel='must-not-be-used')
        body = dict(userMessage='帮我分析最近的减脂趋势，有没有进入平台期？', allowExternalModel=True,
                    clientContext=context, idempotencyKey='trend-01', timeBudgetMs=10000)
        original = agent_service.analyze_fat_loss_plateau
        monkeypatch.setattr(agent_service, 'analyze_fat_loss_plateau', analyze)
        result = send(TURN, account, body)
        assert 'tools' in calls[0] and calls[0]['tools'][0]['function']['name'] == 'analyze_fat_loss_plateau'
        assert calls[0]['tool_choice']['function']['name'] == 'analyze_fat_loss_plateau'
        assert len(executions) == 1 and len(calls) == 2
        assert 'sentinel' not in str(executions) and 'must-not-be-used' not in str(calls)
        assistant, evidence = calls[1]['messages'][-2:]
        assert assistant['role'] == 'assistant' and assistant['tool_calls'][0]['id'] == 'call_synthetic'
        assert evidence['role'] == 'tool' and evidence['tool_call_id'] == 'call_synthetic'
        finding = json.loads(evidence['content'])
        assert finding['recommendation'] == 'review_portions' and finding['trackedBodyDaysLast28'] == 28
        assert result['sourceMode'] == 'cloud_personalized' and '酱料' in result['reply'] and not result['cards']
        trace = result['run']['toolTrace']
        assert trace['callId'] and trace['invokedBy'] == 'model' and trace['name'] == 'analyze_fat_loss_plateau'
        assert trace['recommendation'] == finding['recommendation'] and trace['plateauStatus'] == 'suspected_plateau'
        assert send(TURN, account, body)['run']['toolTrace'] == trace
        assert len(executions) == 1 and len(calls) == 2
        history = send(HISTORY, account)
        assert history['turns'][0]['toolTrace'] == trace
        assert not send(HISTORY, other)['turns']
        assert not send(HISTORY, account, dict(confirm=True, revision=history['revision']), method='DELETE',
                        **{'Idempotency-Key': 'clear-tool-01'})['turns']
        assert 'toolTrace' not in send(TURN, account, dict(userMessage='页面卡住了', idempotencyKey='ordinary'))['run']


def test_plateau_tool_model_timeout_reuses_computation_and_respects_intent(tmp_path, monkeypatch):
    from services.inference import agent_service
    from services.inference.provider import ProviderError
    executions = []
    original = agent_service.analyze_fat_loss_plateau

    def analyze(context):
        executions.append(original(context))
        return executions[-1]

    def fake(_url, _headers, body, timeout):
        if 'tools' not in json.loads(body):
            raise ProviderError('upstream_timeout', 'synthetic', 504)
        call = dict(id='native_01', type='function', function=dict(name='analyze_fat_loss_plateau', arguments='{}'))
        return 200, json.dumps(dict(choices=[dict(message=dict(tool_calls=[call]))])).encode()

    monkeypatch.setattr(agent_service, 'analyze_fat_loss_plateau', analyze)
    with online(tmp_path, fake) as (send, pair):
        account = pair('qa-model-timeout')
        ctx = dict(plateauStatus='suspected_plateau', calorieBalanceBand='deficit')
        body = dict(clientContext=ctx, userMessage='最近减脂停滞了', allowExternalModel=True, idempotencyKey='model-timeout')
        result = send(TURN, account, body)
        trace = result['run']['toolTrace']
        assert trace['invokedBy'] == 'model' and result['sourceMode'] == 'local_tier1'
        assert result['reply'] == executions[0]['summary']
        assert send(TURN, account, body)['run']['toolTrace'] == trace
        for i, text in enumerate(['不用分析我的平台期', '减脂平台期是什么意思？', '平台期分析在哪里打开？']):
            ordinary = send(TURN, account, dict(body, userMessage=text, idempotencyKey=f'ordinary-{i}'))
            assert 'toolTrace' not in ordinary['run']
        assert len(executions) == 1


def test_plateau_tool_server_checks_evidence_without_external_model(tmp_path):
    calls = []
    with online(tmp_path, lambda *args: calls.append(args)) as (send, pair):
        account = pair('qa-local-tool')
        for index, (days, active, food, status, band, action) in enumerate([
            (2, 6, 7, 'insufficient_data', 'near_maintenance', 'track_trend'),
            (20, 1, 7, 'rebounding', 'near_maintenance', 'stabilize_routine'),
            (20, 6, 1, 'suspected_plateau', 'unknown', 'track_intake'),
            (True, 15, -1, 'insufficient_data', 'unknown', 'track_trend')
        ]):
            context = dict(plateauStatus='suspected_plateau', calorieBalanceBand='near_maintenance',
                           trackedBodyDaysLast28=days, activeTrainingDaysLast14=active, trackedIntakeDaysLast7=food)
            result = send(TURN, account, dict(userMessage='这两周体重一直没变化，怎么回事？',
                                            clientContext=context, idempotencyKey=f'evidence-{index}'))
            trace = result['run']['toolTrace']
            assert trace['invokedBy'] == 'server' and trace['recommendation'] == action
            assert trace['plateauStatus'] == status and trace['calorieBalanceBand'] == band
            if status == 'insufficient_data':
                assert '两周' in result['reply'] and '进入了平台期' not in result['reply']
            assert not result['cards'] and not calls


@pytest.mark.parametrize('failure', ['unknown', 'arguments', 'timeout', 'unsupported', 'missing'])
def test_plateau_tool_does_not_execute_untrusted_calls(tmp_path, failure):
    from services.inference.provider import ProviderError
    calls = []

    def fake(_url, _headers, body, timeout):
        args = json.loads(body)
        calls.append(args)
        if failure == 'timeout':
            raise ProviderError('upstream_timeout', 'synthetic', 504)
        if failure == 'unsupported':
            return 400, b'{}'
        function = dict(name='invented' if failure == 'unknown' else 'analyze_fat_loss_plateau',
                        arguments='{"activeTrainingDaysLast14":1}' if failure == 'arguments' else '{}')
        response = dict(content='{"reply":"无法判断"}')
        if failure != 'missing' and 'tools' in args:
            response.update(tool_calls=[dict(id='call_bad', type='function', function=function)])
        return 200, json.dumps(dict(choices=[dict(message=response)])).encode()

    with online(tmp_path, fake) as (send, pair):
        account = pair('qa-tool-failure')
        result = send(TURN, account, dict(userMessage='最近减脂卡住了', idempotencyKey='tool-failure',
                                        allowExternalModel=True, clientContext=dict(
                                            plateauStatus='suspected_plateau', calorieBalanceBand='deficit',
                                            activeTrainingDaysLast14=6)))
        trace = result['run']['toolTrace']
        assert trace['invokedBy'] == 'server' and trace['recommendation'] == 'review_recovery'
        assert trace['activeTrainingDaysLast14'] == 6
        assert '平台期' in result['reply'] and '低于' in result['reply'] and not result['cards']
        assert len([r for r in calls if 'tools' in r]) == 1
        if failure != 'timeout':
            assert 'review_recovery' in str(calls[-1]) and 'call_bad' not in str(calls[-1])
