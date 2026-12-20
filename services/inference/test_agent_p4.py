"""P4 云端 Personal Agent 全链路单元测试（纯标准库 unittest，零第三方依赖）。

覆盖验收条件：
1. SQLite WAL + FTS5 零向量检索（中文 Bigram + 英文词元 + alternates + RRF）与多主体硬隔离；
2. 多轮对话持久化、Idempotency-Key 去重、SSE 分阶段流与 Run 取消阻断关联卡片审批（409）；
3. 双层 Guardrail：递归隐私黑名单（422 RFC 9457）、医学诊断禁词清洗、动作 ID 防幻觉白名单与静态 System Prompt；
4. Proactive 主动关怀：SourceKey 同日去重、22:00-08:00 静默退让、不适熔断、每日至多 1 条；
5. Dreaming 规则自进化：显式 1 次成 active、隐式 2 次由 clue 晋升 active、单用户 active 上限 20 条淘汰；
6. 透明化记忆管理（查看、版本乐观锁更新、删单条、一键清空连同 FTS5）与优先级调度器 P0 抢占 P2。
"""

from __future__ import annotations

import json
import sqlite3
import tempfile
import threading
import time
import unittest
from pathlib import Path
from typing import Any
from unittest.mock import patch

from services.inference import agent_service
from services.inference.agent_guardrail import (
    STATIC_SYSTEM_PROMPT,
    AgentProblem,
    assemble_cache_friendly_messages,
)
from services.inference.agent_service import (
    PRIORITY_BACKGROUND,
    PRIORITY_LIVE_TURN,
    PersonalAgentService,
    PriorityScheduler,
)
from services.inference.agent_store import MAX_LEARNED_RULES, AgentStore
from services.inference.provider import OpenAICompatibleProvider, ProviderError


def _llm_json_bytes(obj: dict[str, Any]) -> bytes:
    return json.dumps(
        {'choices': [{'message': {'content': json.dumps(obj, ensure_ascii=False)}}]},
        ensure_ascii=False,
    ).encode('utf-8')


class PersonalAgentP4Tests(unittest.TestCase):
    load_sets = dict(mat_chest=9, mat_shoulders=6, mat_back=4, mat_legs=10, mat_abs=2, mat_arms=5)

    def _load_turn(self, message, *, output=None, key=None, input_kind='text', session_id=None, **changes):
        context = dict(localDate='2026-12-20', daysPerWeek=3, muscleLoadSource='reference',
                       muscleLoadLevels={'mat_chest': 'red', 'mat_shoulders': 'orange', 'mat_back': 'yellow',
                                         'mat_legs': 'red', 'mat_abs': 'green', 'mat_arms': 'yellow'})
        context.update(changes)
        self.messages = []
        def respond(_url, _headers, body, _timeout):
            self.messages = json.loads(body)['messages']
            if isinstance(output, ProviderError):
                raise output
            return 200, _llm_json_bytes(output)
        provider = OpenAICompatibleProvider(base_url='https://example.invalid/v1',
                                            api_key='fixture' if output else '', http_executor=respond)
        service = PersonalAgentService(store=self.store, provider=provider, paired=True)
        payload = dict(userMessage=message, inputKind=input_kind, clientContext=context, allowExternalModel=True)
        if session_id:
            payload['sessionId'] = session_id
        return service.handle_turn('muscles', payload, device='isolated',
                                   idempotency_key=key or 'load-' + str(time.time_ns()))

    def _today_turn(self, message, *, date='2026-12-20', status='empty', exercises=(), **changes):
        snapshot = dict(localDate=date, status=status, exerciseIDs=list(exercises))
        context = dict(localDate=date, todayCalendar=snapshot, muscleLoadSets=self.load_sets, calendarScheduleRevision=4)
        return self._load_turn(message, **(context | changes))

    def test_today_calendar_advice_and_voice_followup(self):
        with patch.object(agent_service, 'read_training_calendar', wraps=agent_service.read_training_calendar) as read:
            first = self._today_turn('我今天见什么部位呢', input_kind='voice_transcript', output=dict(reply='今天练腿。'))
            self.assertEqual(read.call_count, 1)
            followup = dict(key='retry', session_id=first['sessionId'], output=dict(reply='我没有权限调用日历。'))
            second = self._today_turn('你怎么没有调日历？', **followup)
            self.assertEqual(read.call_count, 2)
            replay = self._today_turn('你怎么没有调日历？', **followup)
            self.assertEqual(read.call_count, 2)
        self.assertEqual(first['sessionId'], second['sessionId'])
        self.assertIn('日历', first['reply'])
        self.assertIn('17%', first['reply'])
        self.assertIn('卷腹', first['reply'])
        self.assertEqual(first['cards'], [])
        self.assertNotRegex(second['reply'], '没有权限|没权限|无权|缺少权限')
        self.assertRegex(second['reply'], '刚才.*查.*日历.*还没写入')
        self.assertNotRegex(second['reply'], '卷腹|17%')
        self.assertIn('确认', second['reply'])
        card, = second['cards']
        self.assertEqual(card['rationale'], '卷腹 2 组，每组 10 次。')
        self.assertEqual(card['kind'], 'calendar_plan')
        self.assertEqual(card['expectedCalendarRevision'], 4)
        self.assertEqual(card['status'], 'pending')
        day, = card['calendarPlans']
        self.assertEqual(day['localDate'], '2026-12-20')
        self.assertEqual(day['items'][0]['exerciseId'], 'crunch')
        self.assertTrue(replay['replayed'])
        self.assertEqual(replay['cards'], [card])
        self.assertEqual(replay['run']['toolTrace'], second['run']['toolTrace'])
        traces = [t['toolTrace'] for t in self.store.history('muscles')['turns']]
        self.assertEqual(traces, [first['run']['toolTrace'], second['run']['toolTrace']])
        self.assertNotEqual(traces[0]['callId'], traces[1]['callId'])
        for trace in traces:
            self.assertTrue(trace['callId'])
            self.assertEqual(trace['name'], 'read_training_calendar')
            self.assertEqual(trace['invokedBy'], 'server')
            self.assertEqual(trace['localDate'], day['localDate'])
            self.assertEqual(trace['status'], 'empty')
            for field in ('plateauStatus', 'calorieBalanceBand', 'recommendation'):
                self.assertEqual(trace[field], '')

    def test_today_calendar_respects_existing_plan_and_rest_on_recheck(self):
        for status, exercises, hint in [('training', ['push_up'], '胸|俯卧撑'),
                                         ('training', [], '训练'), ('rest', [], '休息')]:
            with self.subTest(status=status, exercises=exercises):
                first = self._today_turn('我今天练什么部位呢', status=status, exercises=exercises)
                self.assertRegex(first['reply'], hint)
                self.assertEqual(first['cards'], [])
                self._today_turn('今天练什么？')
                second = self._today_turn('你怎么没有调日历？', status=status, exercises=exercises,
                                          calendarScheduleRevision=5)
                self.assertRegex(second['reply'], hint)
                self.assertNotIn('卷腹', second['reply'])
                self.assertEqual(second['cards'], [])
                self.assertEqual(second['run']['toolTrace']['status'], status)

    def test_today_calendar_followup_after_nonempty_or_unavailable_day_is_read_only(self):
        for previous, current in [('training', 'training'), ('training', 'empty'), ('rest', 'rest'),
                                  ('rest', 'empty'), (None, 'empty')]:
            with self.subTest(previous=previous, current=current):
                first = self._today_turn('今天练什么？', status=previous) if previous else self._load_turn('今天练什么？')
                second = self._today_turn('你怎么没有调日历？', session_id=first['sessionId'], status=current)
                self.assertEqual(second['cards'], [])
                self.assertEqual(second['run']['toolTrace']['status'], current)

    def test_today_calendar_explicit_request_only_proposes_today(self):
        context = dict(calendarScheduleRevision=0, avoidZones=['mat_abs'], highLoadZones48h=['mat_back'])
        direct = self._today_turn('今天练什么部位，顺便排进日历', **context)
        self.assertNotIn('刚才', direct['reply'])
        self.assertIn('确认', direct['reply'])
        advice = self._today_turn('今天练什么？', **context)
        self.assertIn('手臂', advice['reply'])
        followup = self._today_turn('那就把刚才的建议排进日历', **context)
        for result in (direct, followup):
            card, = result['cards']
            self.assertNotIn('哑铃弯举', result['reply'])
            self.assertEqual(card['rationale'], '哑铃弯举 2 组，每组 10 次。')
            self.assertEqual(card['status'], 'pending')
            self.assertEqual(card['expectedCalendarRevision'], 0)
            day, = card['calendarPlans']
            self.assertEqual(day['localDate'], '2026-12-20')
            self.assertIn('手臂', result['reply'])
            self.assertEqual(day['items'][0]['exerciseId'], 'dumbbell_bicep_curl')
            self.assertEqual(result['run']['toolTrace']['status'], 'empty')

    def test_today_calendar_equipment_context_keeps_explicit_scheduling(self):
        for request, date in [('帮我安排明天的训练计划', '2026-12-21'),
                              ('帮我安排 20 分钟训练计划并排进日历', '2026-12-20')]:
            result = self._today_turn('今天在家只有一对哑铃，' + request)
            card, = result['cards']
            self.assertEqual(card['kind'], 'calendar_plan', request)
            self.assertEqual([day['localDate'] for day in card['calendarPlans']], [date], request)

    def test_today_calendar_missing_or_invalid_snapshot_is_not_empty(self):
        reply = '上次主要练了哪些部位？'
        legacy = self._load_turn('今天练什么？', muscleLoadSource=None, muscleLoadLevels={}, output=dict(reply=reply))
        self.assertEqual(legacy['reply'], reply)
        self.assertNotIn('toolTrace', legacy['run'])
        self.assertEqual(legacy['cards'], [])
        for snapshot in [None, dict(localDate='2026-02-30', status='empty', exerciseIDs=[]),
                         dict(localDate='2026-12-19', status='empty', exerciseIDs=[]),
                         dict(localDate='2026-12-20', status='empty', exerciseIDs=['push_up']),
                         dict(localDate='2026-12-20', status='wrong', exerciseIDs=[])]:
            with self.subTest(snapshot=snapshot):
                changes = dict(calendarScheduleRevision=4, muscleLoadSets=self.load_sets)
                if snapshot is not None:
                    changes['todayCalendar'] = snapshot
                advice = self._load_turn('今天练什么？', **changes)
                followup = self._load_turn('你怎么没有调日历？', **changes)
                for result in (advice, followup):
                    self.assertNotEqual(result['run'].get('toolTrace', {}).get('status'), 'empty')
                    self.assertEqual(result['cards'], [])

    def test_today_calendar_no_draft_without_revision_or_suitable_action(self):
        cases = [dict(calendarScheduleRevision=v) for v in (None, -1, True)]
        cases += [dict(localDate=None), dict(avoidZones=list(self.load_sets)),
                  dict(muscleLoadSource=None, muscleLoadSets=None, muscleLoadLevels={}),
                  dict(highLoadZones48h=['mat_abs'], equipmentEnvironment='bodyweight',
                       avoidZones=['mat_chest', 'mat_legs'])]
        for changes in cases:
            with self.subTest(changes=changes):
                self._today_turn('今天练什么部位？', **changes)
                result = self._today_turn('你怎么没有调日历？', **changes)
                self.assertEqual(result['cards'], [])

    def test_today_calendar_respects_read_only_intent_across_turns(self):
        for text in ['帮我调一下今天的日历', '帮我查看今天的训练日历', '今天安排了什么训练？',
                     '今日训练计划', '今晚休息吗', '查看我的训练日历',
                     '只查今天练什么，不要排进日历', '今天练什么部位，需要排进日历吗？',
                     '今天练什么部位，怎么写进日历？']:
            with self.subTest(text=text):
                result = self._today_turn(text)
                self.assertEqual(result['run']['toolTrace']['status'], 'empty')
                self.assertEqual(result['cards'], [])
                self.assertEqual(self._today_turn('你怎么没有调日历？')['cards'], [])

    def test_today_calendar_no_implicit_schedule_or_unrelated_lookup(self):
        self.assertEqual(self._today_turn('你怎么没有调日历？')['cards'], [])
        self._today_turn('今天练什么？', date='2026-12-19')
        self.assertEqual(self._today_turn('你怎么没有调日历？')['cards'], [])
        advice = self._today_turn('看看今天日历，我练什么部位呢？')
        self.assertIn('卷腹', advice['reply'])
        self.assertEqual(advice['cards'], [])
        self._today_turn('谢谢')
        self.assertEqual(self._today_turn('你怎么没有调日历？')['cards'], [])

    def test_today_calendar_unrelated_questions_do_not_expose_the_schedule(self):
        for text in ['别查日历，今天练什么？', '日历在哪看？', '今天见什么客户？', '帮我安排今天的会议',
                     '今天训练需要热身吗？', '今天的训练度怎么看？', '谢谢']:
            result = self._today_turn(text, status='training', exercises=['push_up'], output=dict(reply='合成回复'))
            self.assertNotIn('toolTrace', result['run'], text)
            self.assertEqual(result['cards'], [], text)
            self.assertNotIn('todayCalendar', str(self.messages))

    def test_muscle_load_corrects_incompatible_model_without_moving_days(self):
        output = dict(reply='先练胸腿', cardKind='calendar_plan', cardTitle='胸腿力量',
                      calendarPlans=[dict(localDate='2026-12-21', title='胸腿训练', isRestDay=False,
                                          items=[dict(exerciseId='push_up'), dict(exerciseId='bodyweight-squat')]),
                                     dict(localDate='2026-12-22', isRestDay=True, items=[])])
        result = self._load_turn('根据训练度帮我安排未来一周的训练计划', output=output)
        self.assertNotIn('muscleLoadSource', self.messages[-1]['content'])
        self.assertIn('"mat_abs": "green"', self.messages[-1]['content'])
        card, = result['cards']
        self.assertEqual(len(card['calendarPlans']), 7)
        first, rest = card['calendarPlans'][1:3]
        self.assertEqual(first['localDate'], '2026-12-21')
        self.assertTrue(rest['isRestDay'])
        self.assertEqual([i['exerciseId'] for i in first['items']], ['crunch'])
        self.assertNotIn('胸腿', str(card))
        self.assertEqual(card['status'], 'pending')
        self.assertNotIn('参考', result['reply'])
        self.assertNotIn('配色', str(card))
        self.assertIn('确认', result['reply'])

    def test_muscle_load_keeps_suitable_model_and_explicit_focus(self):
        output = dict(reply='核心训练待确认', cardKind='calendar_plan', calendarPlans=[
            dict(localDate='2026-12-21', title='核心', isRestDay=False, items=[dict(exerciseId='plank', targetSets=2)])])
        result = self._load_turn('帮我按训练度安排明天的训练日历', output=output, muscleLoadSource='recorded')
        self.assertEqual(result['cards'][0]['calendarPlans'][0]['items'][0]['exerciseId'], 'plank')
        self.assertEqual(result['sourceMode'], 'cloud_personalized')
        result = self._load_turn('帮我安排周一练胸，周三练腹')
        days = result['cards'][0]['calendarPlans']
        self.assertEqual([d['title'] for d in days[:2]], ['胸部训练', '核心训练'])
        self.assertEqual([d['localDate'] for d in days[:2]], ['2026-12-21', '2026-12-23'])

    def test_muscle_load_week_and_plan_honor_48h_avoid_and_equipment(self):
        week = self._load_turn('根据训练度帮我安排未来一周的训练计划')['cards'][0]['calendarPlans']
        self.assertEqual(len(week), 7)
        self.assertEqual(week[0]['items'][0]['exerciseId'], 'crunch')
        self.assertEqual({i['exerciseId'] for day in week for i in day['items']},
                         {'crunch', 'single_arm_dumbbell_row', 'dumbbell_bicep_curl'})
        prompt = '根据训练度帮我制定健身计划'
        result = self._load_turn(prompt, avoidZones=['mat_back'], highLoadZones48h=['mat_abs'])
        self.assertEqual(result['cards'][0]['operations'][0]['exerciseId'], 'dumbbell_bicep_curl')
        result = self._load_turn(prompt, equipmentEnvironment='bodyweight')
        self.assertEqual([op['exerciseId'] for op in result['cards'][0]['operations']], ['crunch'])

    def test_muscle_load_analysis_never_schedules_or_treats_reference_as_history(self):
        result = self._load_turn('我的肌群训练度怎么样？', output=dict(reply='你已练胸二十组'),
                                 muscleLoadLevels={'mat_abs': 'green', 'mat_arms': 'bad', 'fake': 'red'})
        self.assertNotIn('"fake"', self.messages[-1]['content'])
        self.assertNotIn('"bad"', self.messages[-1]['content'])
        self.assertNotIn('参考', result['reply'])
        self.assertNotIn('二十组', result['reply'])
        self.assertFalse(result['cards'])
        recorded = self._load_turn('我的肌群训练度怎么样？', muscleLoadSource='recorded')
        self.assertIn('腹部', recorded['reply'])
        self.assertIn('胸部', recorded['reply'])
        self.assertFalse(recorded['cards'])

    def test_muscle_load_imported_distribution_preserves_model_coaching(self):
        reply = '腹部只练了2组（17%），卷腹做 2 组，每组 10 次。背部（33%）可以试试哑铃划船。'
        question = '帮我看看最近哪些肌群比较薄弱，怎么补强？'
        result = self._load_turn(question, muscleLoadSets=self.load_sets, output=dict(reply=reply))
        self.assertEqual(result['sourceMode'], 'cloud_personalized')
        self.assertEqual(result['reply'], reply)
        self.assertFalse(result['cards'])
        prompt = self.messages[-1]['content']
        self.assertIn('"muscleLoadSets"', prompt)
        self.assertIn('"mat_abs": 17', prompt)
        self.assertIn('"mat_back": 33', prompt)
        self.assertIn('"mat_arms": 42', prompt)
        self.assertNotIn('reference', prompt)
        self.assertNotIn('配色', prompt)

    def test_muscle_load_coaching_on_timeout_blank_or_disclaimer(self):
        for output in [ProviderError('upstream_timeout', '合成超时', status_code=504), dict(reply=' '),
                       dict(reply='目前显示的是参考配色，只用于安排训练顺序。还不能据此判断你实际练了哪些部位。'),
                       dict(reply='近期没有训练记录，暂时无法判断哪些肌群较弱。')]:
            result = self._load_turn('帮我看看最近哪些肌群比较薄弱，怎么补强？',
                                     muscleLoadSets=self.load_sets, output=output)
            reply = result['reply']
            self.assertFalse(result['cards'])
            self.assertEqual(result['sourceMode'], 'local_tier1')
            for term in ('腹部', '17%', '卷腹', '背部', '33%', '划船', '手臂', '42%', '弯举', '组', '次'):
                self.assertIn(term, reply)
            self.assertLess(reply.index('腹部'), reply.index('背部'))
            self.assertLess(reply.index('背部'), reply.index('手臂'))
            self.assertNotRegex(reply, '参考|配色|无法判断|暂时不能|确认后')

    def test_muscle_load_coaching_changes_with_sets_and_limits(self):
        result = self._load_turn('给我一点肌群补强建议', muscleLoadSource='recorded',
                                 muscleLoadSets=dict(self.load_sets, mat_abs=2, mat_back=1, mat_arms=0),
                                 highLoadZones48h=['mat_abs'], avoidZones=['mat_back'])
        self.assertFalse(result['cards'])
        self.assertIn('手臂', result['reply'])
        self.assertIn('0%', result['reply'])
        self.assertIn('弯举', result['reply'])
        self.assertNotRegex(result['reply'], '卷腹|划船')
        result = self._load_turn('哪些部位练得不够，怎么加强？', muscleLoadSets=self.load_sets,
                                 equipmentEnvironment='bodyweight')
        self.assertIn('卷腹', result['reply'])
        self.assertNotIn('哑铃', result['reply'])
        result = self._load_turn('我的弱项怎么补？', muscleLoadSets={k: 12 for k in self.load_sets})
        self.assertNotRegex(result['reply'], '卷腹|划船|弯举')
        self.assertIn('休息', result['reply'])
        result = self._load_turn('请为薄弱肌群制定补强训练计划', muscleLoadSets=self.load_sets)
        card, = result['cards']
        self.assertEqual(card['operations'][0]['exerciseId'], 'crunch')
        self.assertNotRegex(str(card), '参考|配色')

    def test_muscle_load_missing_or_invalid_does_not_invent_values(self):
        result = self._load_turn('哪些肌群是短板？', muscleLoadSource=None, muscleLoadLevels=None)
        self.assertNotIn('%', result['reply'])
        self.assertFalse(result['cards'])
        result = self._load_turn('帮我看看薄弱部位', muscleLoadLevels={}, output=dict(reply='分析结果'),
                                 muscleLoadSets=dict(mat_chest=True, mat_back=-3, mat_legs='6', fake=7, mat_abs=2))
        self.assertIn('"muscleLoadSets": {"mat_abs": 2}', self.messages[-1]['content'])
        self.assertNotIn('"fake"', self.messages[-1]['content'])
        self.assertEqual(result['reply'], '分析结果')

    def test_plateau_quick_question_preserves_model_or_uses_trend_without_cards(self):
        question = '帮我分析最近的减脂趋势，有没有进入平台期？'
        context = dict(plateauStatus='suspected_plateau', calorieBalanceBand='near_maintenance',
                       safeCandidateRecipeIDs=['bf_03_chicken_pumpkin_millet', 'lu_01_chicken_rice_broccoli',
                                               'dn_03_steamed_chicken_yam_bokchoy'])
        answer = '近两周趋势趋平，有平台期迹象。这周先把饮料和酱料也记上，再看周均值。'
        model = self._load_turn(question, output=dict(reply=answer, cardKind='meal_plan'), **context)
        self.assertEqual(model['reply'], answer)
        self.assertEqual(model['sourceMode'], 'cloud_personalized')
        self.assertFalse(model['cards'])
        self.assertIn('"plateauStatus": "suspected_plateau"', self.messages[-1]['content'])
        self.assertIn('"calorieBalanceBand": "near_maintenance"', self.messages[-1]['content'])
        for output in [None, dict(reply=' '), dict(reply='这是演示数据，无法据此判断你的实际情况。'),
                       dict(reply='我没有体重数据，请上传你的真实体重曲线。'),
                       ProviderError('upstream_timeout', '合成超时', status_code=504)]:
            result = self._load_turn(question, output=output, **context)
            self.assertFalse(result['cards'])
            self.assertEqual(result['sourceMode'], 'local_tier1')
            self.assertIn('平台期', result['reply'])
            self.assertIn('接近', result['reply'])
            self.assertIn('均值', result['reply'])
            self.assertNotRegex(result['reply'], '演示|参考|脱敏|无法|三餐|卡片|大卡|诊断')
        dinner = self._load_turn('平台期帮我定制今天的一日三餐', **context)
        self.assertEqual([c['kind'] for c in dinner['cards']], ['meal_plan'])

    def test_plateau_bands_and_unrelated_questions(self):
        for status, band, expected in [
            ('progressing', 'deficit', '下降'), ('rebounding', 'surplus', '波动'),
            ('insufficient_data', 'unknown', '记录'), ('suspected_plateau', 'unknown', '平台期'),
            ('suspected_plateau', 'surplus', '高于'), ('suspected_plateau', 'deficit', '低于')
        ]:
            result = self._load_turn('看看最近减脂趋势', plateauStatus=status, calorieBalanceBand=band)
            self.assertIn(expected, result['reply'])
            self.assertFalse(result['cards'])
            if band == 'unknown':
                self.assertNotRegex(result['reply'], '缺口|高于|低于|维持热量')
        self.assertNotIn('体重', self._load_turn('我的界面卡住了', plateauStatus='suspected_plateau')['reply'])
        result = self._load_turn('平台期三餐怎么吃比较好？', plateauStatus='suspected_plateau')
        self.assertIn('平台期', result['reply'])
        self.assertFalse(result['cards'])
        self._load_turn('帮我分析减脂趋势', output=dict(reply='先看周均变化。'),
                        plateauStatus='wrong-value', calorieBalanceBand=['surplus'])
        self.assertNotIn('wrong-value', self.messages[-1]['content'])
        self.assertIn('"calorieBalanceBand": "unknown"', self.messages[-1]['content'])

    def test_muscle_load_avoids_negated_focus_and_preserves_combinations(self):
        output = dict(reply='先练胸', cardKind='calendar_plan', calendarPlans=[
            dict(localDate='2026-12-21', title='胸部', items=[
                dict(exerciseId='push_up'), dict(exerciseId='plank', targetSets=2),
                dict(exerciseId='single_arm_dumbbell_row', targetSets=4)]),
            dict(localDate='2026-12-22', isRestDay=True)])
        result = self._load_turn('胸部是红色，避开胸部按训练度安排下周全身训练和休息日', output=output)
        days = result['cards'][0]['calendarPlans']
        self.assertEqual([d['localDate'] for d in days], [f'2026-12-{n}' for n in range(21, 28)])
        self.assertTrue(days[1]['isRestDay'])
        self.assertEqual([(i['exerciseId'], i['targetSets']) for i in days[0]['items']],
                         [('plank', 2), ('single_arm_dumbbell_row', 4)])
        self.assertIn('先练腹部', result['reply'])
        self.assertNotIn('push_up', str(days))
        self.assertGreater(len(set(d['items'][0]['exerciseId'] for d in days if d['items'])), 1)

    def test_muscle_load_preserves_weekdays_and_non_add_operations(self):
        output = dict(reply='练胸', cardKind='plan_diff', operations=[
            dict(weekday=1, op='add', exerciseId='push_up'),
            dict(weekday=3, op='add', exerciseId='single_arm_dumbbell_row', targetSets=4),
            dict(weekday=3, op='add', exerciseId='dumbbell_bicep_curl'),
            dict(weekday=4, op='remove', exerciseId='bodyweight-squat')])
        result = self._load_turn('根据训练度帮我制定健身计划', output=output)
        ops = result['cards'][0]['operations']
        self.assertEqual([(op['weekday'], op['exerciseId']) for op in ops], [
            (1, 'crunch'), (3, 'single_arm_dumbbell_row'), (3, 'dumbbell_bicep_curl'), (4, 'bodyweight-squat')])
        self.assertEqual(ops[1]['targetSets'], 4)
        self.assertEqual(ops[3]['op'], 'remove')

    def test_muscle_load_fallback_respects_specific_date_and_exclusions(self):
        output = dict(reply='缺一份计划', cardKind='none')
        result = self._load_turn('按训练度帮我安排明天练腹', output=output)
        tomorrow, = result['cards'][0]['calendarPlans']
        self.assertEqual(tomorrow['localDate'], '2026-12-21')
        self.assertEqual(tomorrow['items'][0]['exerciseId'], 'crunch')
        result = self._load_turn('帮我安排明天练腹', avoidZones=['mat_abs'])
        self.assertFalse(result['cards'])
        self.assertIn('回避', result['reply'])
        result = self._load_turn('帮我调整训练计划', output=output)
        self.assertFalse(result['cards'])
        result = self._load_turn('帮我安排一周健身计划可以吗？', output=dict(reply='先确认你的时间', cardKind='none'))
        self.assertFalse(result['cards'])
        self.assertEqual(result['reply'], '先确认你的时间')

    def test_muscle_load_week_rest_balance_and_reference_is_not_measured(self):
        for rest in (True, False):
            output = dict(reply='一周待确认', cardKind='calendar_plan', calendarPlans=[
                dict(localDate=f'2026-12-{d}', isRestDay=rest, items=[dict(exerciseId='crunch')])
                for d in range(20, 27)])
            result = self._load_turn('根据训练度帮我安排未来一周的训练计划', output=output)
            days = result['cards'][0]['calendarPlans']
            self.assertEqual(len(days), 7)
            self.assertTrue(any(d['isRestDay'] for d in days))
            self.assertTrue(any(d['items'] for d in days))
        output = dict(reply='近七天你已经练了二十组', cardKind='plan_diff',
                      operations=[dict(op='add', exerciseId='crunch', reason='你已经练了二十组胸')])
        result = self._load_turn('根据训练度帮我制定健身计划', output=output)
        self.assertNotIn('参考', result['reply'])
        self.assertNotIn('二十组', str(result['cards']))
        self.assertNotIn('二十组', result['reply'])

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.db_path = Path(self._tmp.name) / 'agent.sqlite'
        self.store = AgentStore(self.db_path)
        self.service = PersonalAgentService(store=self.store, daily_cap=100)

    def tearDown(self) -> None:
        self.store.close()
        self._tmp.cleanup()

    def test_swift_uuid_feedback(self):
        result = self.service.handle_turn("qa-a", {
            "scene": "plan_coach", "userMessage": "帮我把本周训练排进健康日历",
            "clientContext": {"localDate": "2026-12-20", "daysPerWeek": 4},
        }, idempotency_key="turn-cal")
        card = result["cards"][0]["cardId"]
        body = {"decision": "rejected", "feedbackSignal": "none"}
        first = self.service.decide_card("qa-a", card.upper(), body, idempotency_key="d1")
        replay = self.service.decide_card("qa-a", card, body, idempotency_key="d1")
        self.assertEqual(first, replay)
        self.assertEqual(first["cardId"], card)

    def test_turn_identity_and_receipts(self):
        prompt = {"userMessage": "帮我把本周训练排进健康日历"}
        for user in ["qa-a", "qa-b"]:
            turn = self.service.handle_turn(user, prompt, idempotency_key="same")
            card = turn["cards"][0]["cardId"]
            self.service.decide_card(user, card, {"decision": "rejected"}, idempotency_key="decision")
            with self.assertRaises(AgentProblem) as conflict:
                self.service.decide_card(user, card, {"decision": "applied"}, idempotency_key="decision")
            self.assertEqual(conflict.exception.status, 409)
            with self.assertRaises(AgentProblem):
                self.service.handle_turn(user, {"userMessage": "另一个问题"}, idempotency_key="same")
        for user in ["qa-a", "qa-b"]:
            self.assertEqual(self.store.get_card_decision_receipt(user, "decision")["status"], "rejected")

    def test_sqlite_wal_mode_and_fts5_zero_vector_rrf_recall_with_isolation(self) -> None:
        conn = sqlite3.connect(self.db_path)
        try:
            mode = conn.execute('PRAGMA journal_mode').fetchone()
            self.assertEqual(mode, ('wal',))
        finally:
            conn.close()

        # 写入 A 用户的中文记忆摘要与对话片段，以及 B 用户的隔离记忆
        s1 = self.store.add_memory_summary(
            subject_id='sub_alice',
            period_kind='session',
            local_date='2026-12-18',
            summary_text='晚间在家用哑铃完成背部单臂划船和二头弯举，体感左肩轻松。',
            source_refs=['msg:1'],
        )
        self.store.add_memory_summary(
            subject_id='sub_bob',
            period_kind='session',
            local_date='2026-12-18',
            summary_text='Bob 的专属哑铃卧推记录，绝不可被 Alice 检索到。',
            source_refs=['msg:2'],
        )

        # 使用中文短词 + 同义词 alternates 召回，不依赖任何 Embedding
        hits = self.store.search_memory_rrf(
            subject_id='sub_alice',
            query='哑铃划船',
            alternates=['dumbbell', '背部'],
            as_of_date='2026-12-19',
        )
        self.assertEqual(len(hits['summaries']), 1)
        self.assertEqual(hits['summaries'][0]['chunkId'], s1['id'])
        self.assertNotIn('Bob', hits['summaries'][0]['content'])

        # 透明化记忆管理：单条删除与一键清空后 FTS5 同步清除
        del_res = self.service.delete_memory('sub_alice', {'targetType': 'summary', 'targetId': s1['id']})
        self.assertTrue(del_res['deleted'])
        after_del = self.store.search_memory_rrf(subject_id='sub_alice', query='哑铃划船')
        self.assertEqual(after_del['summaries'], [])

    def test_multi_turn_idempotency_sse_and_run_cancel_blocks_card_apply(self) -> None:
        payload = {
            'scene': 'plan_coach',
            'userMessage': '今天在家只有一对哑铃，帮我安排 20 分钟训练计划',
            'clientContext': {
                'goal': 'muscle_gain',
                'daysPerWeek': 4,
                'experience': 'beginner',
                'equipmentEnvironment': 'dumbbell_home',
                'weeklyPlanRevision': 3,
                'localDate': '2026-12-19',
                'localHour': 10,
            },
        }
        # SSE 消费首轮
        events = list(self.service.stream_turn_events('sub_u1', payload, idempotency_key='turn-001'))
        event_names = [e['event'] for e in events]
        self.assertIn('phase', event_names)
        self.assertIn('text_delta', event_names)
        self.assertIn('card_proposed', event_names)
        self.assertEqual(event_names[-1], 'completed')

        completed = events[-1]['data']
        run_id = completed['runId']
        cards = completed['cards']
        self.assertGreaterEqual(len(cards), 1)
        card_id = cards[0]['cardId']
        self.assertEqual(cards[0]['expectedPlanRevision'], 3)
        self.assertEqual(cards[0]['kind'], 'plan_diff')
        self.assertNotIn('expectedCartRevision', cards[0])

        # 相同 Idempotency-Key 重放不得产生重复消息或重复 Run
        replayed = self.service.handle_turn('sub_u1', payload, idempotency_key='turn-001')
        self.assertTrue(replayed['replayed'])
        self.assertEqual(replayed['run']['runId'], run_id)
        msgs = self.store.recent_messages('sub_u1', completed['sessionId'], limit=20)
        self.assertEqual(len(msgs), 2)  # 1 user + 1 assistant

        # 取消 Run 后，关联卡片严禁被批准（返回 409 Conflict）
        canceled = self.service.cancel_run('sub_u1', run_id)
        self.assertEqual(canceled['run']['status'], 'canceled')
        with self.assertRaises(AgentProblem) as ctx:
            self.service.decide_card('sub_u1', card_id, {'decision': 'applied', 'feedbackSignal': 'none'}, idempotency_key='dec-1')
        self.assertEqual(ctx.exception.status, 409)
        self.assertEqual(ctx.exception.code, 'run_canceled')

    def test_privacy_forbidden_and_medical_guardrail_and_prompt_cache_static_system(self) -> None:
        # 1. 隐私黑名单递归拦截（RFC 9457 422）
        with self.assertRaises(AgentProblem) as ctx:
            self.service.handle_turn(
                'sub_u2',
                {
                    'userMessage': '帮我看下今天怎么练',
                    'clientContext': {'nested': {'weightKg': 72.5, 'heartRate': 142}},
                },
            )
        self.assertEqual(ctx.exception.status, 422)
        problem = ctx.exception.to_problem_dict()
        self.assertEqual(problem['code'], 'privacy_forbidden')
        self.assertEqual(problem['status'], 422)

        # 2. 模拟上游模型输出越界医学诊断 + 幻觉动作 ID：Guardrail 必须拦截清洗
        captured_messages: list[list[dict[str, Any]]] = []

        def fake_http(_url: str, _headers: dict[str, str], body: bytes, _timeout: float) -> tuple[int, bytes]:
            parsed = json.loads(body.decode('utf-8'))
            captured_messages.append(parsed['messages'])
            return 200, _llm_json_bytes(
                {
                    'reply': '你这已经确诊肌腱炎了，必须停练 14 天并开药治疗。',
                    'cardKind': 'plan_diff',
                    'cardTitle': '调整草案',
                    'cardRationale': '替换安全动作',
                    'operations': [
                        {
                            'op': 'add',
                            'exerciseId': 'alien_super_move_999',
                            'targetSets': 99,
                            'targetReps': 500,
                            'weekday': 1,
                            'reason': '幻觉动作应被过滤',
                        },
                        {
                            'op': 'add',
                            'exerciseId': 'dumbbell_bicep_curl',
                            'targetSets': 15,  # 超过 10 组应被钳位至 10
                            'targetReps': 12,
                            'weekday': 1,
                            'reason': '合法动作应保留且参数受限',
                        },
                    ],
                    'memorySummary': '用户反馈训练强度调整需求',
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key='sk-test-only',
            http_executor=fake_http,
        )
        svc = PersonalAgentService(store=self.store, provider=provider, daily_cap=50)
        res = svc.handle_turn('sub_u2', {'scene': 'plan_coach', 'userMessage': '肩膀有点酸，请帮我调整训练计划'}, idempotency_key='med-1')

        # 验证静态 System Prompt 不含任何动态用户数据，利于 Prompt Cache 命中
        self.assertEqual(captured_messages[0][0]['role'], 'system')
        self.assertEqual(captured_messages[0][0]['content'], STATIC_SYSTEM_PROMPT)
        # 验证医学诊断被清洗且标记 degraded
        self.assertEqual(res['run']['status'], 'degraded')
        self.assertNotIn('确诊', res['reply'])
        self.assertNotIn('肌腱炎', res['reply'])
        # 验证幻觉动作被过滤、合法动作保留且组数钳位在 1..10
        self.assertEqual(len(res['cards']), 1)
        ops = res['cards'][0]['operations']
        self.assertEqual(len(ops), 1)
        self.assertEqual(ops[0]['exerciseId'], 'dumbbell_bicep_curl')
        self.assertEqual(ops[0]['targetSets'], 10)

    def test_bodyweight_plan_ignores_legacy_exercise_selection(self) -> None:
        result = self.service.handle_turn('sub_home', {
            'scene': 'plan_coach', 'userMessage': '安排一个计划',
            'clientContext': {
                'equipmentEnvironment': 'bodyweight', 'weeklyPlanRevision': 4,
                'cartExerciseIDs': ['bodyweight-squat'], 'cartRevision': 7,
            },
        }, idempotency_key='home')
        card, = result['cards']
        self.assertEqual(card['expectedPlanRevision'], 4)
        self.assertNotIn('expectedCartRevision', card)
        self.assertEqual([op['exerciseId'] for op in card['operations']], ['bodyweight-squat'])

    def test_retired_card_cannot_become_a_weekly_plan(self) -> None:
        captured = []

        def fake_http(_url: str, _headers: dict[str, str], body: bytes, _timeout: float) -> tuple[int, bytes]:
            captured.append(json.loads(body)['messages'])
            return 200, _llm_json_bytes({
                'reply': '已收到', 'cardKind': 'cart_edit',
                'operations': [{'op': 'add', 'exerciseId': 'bodyweight-squat',
                                'targetSets': 2, 'targetReps': 10, 'weekday': 1}],
            })

        provider = OpenAICompatibleProvider(base_url='https://llm.example.invalid/v1',
                                            api_key='sk-test-only', http_executor=fake_http)
        service = PersonalAgentService(store=self.store, provider=provider, daily_cap=10)
        result = service.handle_turn('sub_old', {
            'scene': 'plan_coach', 'userMessage': '更新计划',
            'clientContext': {'cartExerciseIDs': ['retired-choice'], 'cartRevision': 6},
        }, idempotency_key='old')
        self.assertEqual(len(captured), 1)
        self.assertNotIn('retired-choice', json.dumps(captured))
        self.assertNotIn('cartRevision', json.dumps(captured))
        self.assertEqual(result['cards'], [])

    def test_proactive_quiet_hours_discomfort_and_daily_once_cap(self) -> None:
        # 1. 不适熔断 -> silent
        r_discomfort = self.service.evaluate_proactive(
            'sub_u3',
            {'triggerKind': 'daily_brief', 'localDate': '2026-12-19', 'localHour': 9, 'userReportedDiscomfort': True},
        )
        self.assertEqual(r_discomfort['decision'], 'silent')
        self.assertEqual(r_discomfort['reason'], 'user_reported_discomfort')

        # 2. 静默时段（23:00）-> track 暂缓而非打扰
        r_quiet = self.service.evaluate_proactive(
            'sub_u3',
            {'triggerKind': 'daily_brief', 'localDate': '2026-12-19', 'localHour': 23, 'plannedTitleToday': '上肢力量'},
        )
        self.assertEqual(r_quiet['decision'], 'track')
        self.assertIsNotNone(r_quiet['trackedItem'])

        # 3. 正常白天 -> notify（当日第 1 条）
        r_ok = self.service.evaluate_proactive(
            'sub_u3',
            {'triggerKind': 'daily_brief', 'localDate': '2026-12-19', 'localHour': 8, 'plannedTitleToday': '上肢力量'},
        )
        self.assertEqual(r_ok['decision'], 'notify')
        self.assertIn('上肢力量', r_ok['messageText'])

        # 4. 同一天再次评估 -> 命中单日上限返回 silent
        r_second = self.service.evaluate_proactive(
            'sub_u3',
            {'triggerKind': 'post_workout_saved', 'localDate': '2026-12-19', 'localHour': 18, 'hasCompletedWorkoutToday': True},
        )
        self.assertEqual(r_second['decision'], 'silent')
        self.assertEqual(r_second['reason'], 'daily_proactive_cap_reached')

    def test_dreaming_explicit_1x_implicit_2x_and_max_20_cap(self) -> None:
        # 隐式反馈第 1 次 -> clue
        d1 = self.service.run_dreaming(
            'sub_u4',
            {'feedbackEvents': [{'kindKey': 'plan_diff', 'feedback': 'not_needed'}]},
        )
        self.assertEqual(d1['updatedRules'][0]['state'], 'clue')
        self.assertEqual(d1['activeRuleCount'], 0)

        # 隐式反馈第 2 次 -> 晋升为 active
        d2 = self.service.run_dreaming(
            'sub_u4',
            {'feedbackEvents': [{'kindKey': 'plan_diff', 'feedback': 'not_needed'}]},
        )
        self.assertEqual(d2['updatedRules'][0]['state'], 'active')
        self.assertEqual(d2['activeRuleCount'], 1)

        # 显式反馈 1 次 -> 直接成 active
        d3 = self.service.run_dreaming(
            'sub_u4',
            {'feedbackEvents': [{'kindKey': 'daily_brief', 'feedback': 'mute_this_kind'}]},
        )
        self.assertEqual(d3['updatedRules'][0]['state'], 'active')
        self.assertEqual(d3['activeRuleCount'], 2)

        # 超过 MaxSpecific=20 时自动淘汰最旧规则，维持上限 <= 20
        bulk = [{'kindKey': f'topic_{i}', 'feedback': 'mute_this_kind'} for i in range(25)]
        d_bulk = self.service.run_dreaming('sub_u4', {'feedbackEvents': bulk})
        self.assertEqual(d_bulk['activeRuleCount'], MAX_LEARNED_RULES)

        # 一键清空云端记忆后全部清零
        self.service.delete_memory('sub_u4', {'clearAll': True})
        mem = self.service.get_memory('sub_u4')
        self.assertEqual(mem['learnedRules'], [])
        self.assertEqual(mem['summaries'], [])
        self.assertEqual(mem['profile'], {})

    def test_profile_patch_optimistic_lock_and_priority_scheduler(self) -> None:
        # 乐观锁校验
        p1 = self.service.patch_memory_profile('sub_u5', {'profile': {'goal': 'fat_loss'}, 'expectedRevision': 0})
        self.assertEqual(p1['profileRevision'], 1)
        with self.assertRaises(AgentProblem) as ctx:
            self.service.patch_memory_profile('sub_u5', {'profile': {'goal': 'muscle_gain'}, 'expectedRevision': 0})
        self.assertEqual(ctx.exception.status, 409)

        # 优先级调度：单槽位被占满时，后入队的 P0 实时任务应优先于早入队的 P2 后台任务获得执行
        scheduler = PriorityScheduler(max_concurrency=1)
        order: list[str] = []
        holder_ready = threading.Event()
        release_holder = threading.Event()

        def holder() -> None:
            with scheduler.acquire(PRIORITY_LIVE_TURN, timeout=2.0):
                holder_ready.set()
                release_holder.wait(timeout=2.0)

        def worker(tag: str, prio: int) -> None:
            with scheduler.acquire(prio, timeout=2.0):
                order.append(tag)

        t_hold = threading.Thread(target=holder)
        t_hold.start()
        holder_ready.wait(timeout=2.0)

        t_p2 = threading.Thread(target=worker, args=('P2_background', PRIORITY_BACKGROUND))
        t_p0 = threading.Thread(target=worker, args=('P0_live', PRIORITY_LIVE_TURN))
        t_p2.start()
        time.sleep(0.03)
        t_p0.start()
        time.sleep(0.03)

        release_holder.set()
        t_hold.join(timeout=2.0)
        t_p0.join(timeout=2.0)
        t_p2.join(timeout=2.0)
        self.assertEqual(order, ['P0_live', 'P2_background'])

    def test_assemble_messages_preserves_static_system_prompt(self) -> None:
        msgs = assemble_cache_friendly_messages(
            profile={'goal': 'toning'},
            learned_rules=[{'ruleText': '静默晚间提醒'}],
            retrieved_memory={'summaries': [], 'items': []},
            tracking_items=[],
            recent_history=[],
            client_context={'goal': 'toning'},
            scene='general',
            user_message='今天练什么',
        )
        self.assertEqual(msgs[0]['content'], STATIC_SYSTEM_PROMPT)
        self.assertIn('<untrusted_context_snapshot>', msgs[1]['content'])
        self.assertIn('<authorized_user_message>', msgs[-1]['content'])

    def test_provider_direct_json_object_disable_thinking_and_custom_timeout(self) -> None:
        captured: list[dict[str, Any]] = []

        def fake_http(_url: str, _headers: dict[str, str], body: bytes, timeout: float) -> tuple[int, bytes]:
            parsed = json.loads(body.decode('utf-8'))
            captured.append({'body': parsed, 'timeout': timeout})
            return 200, _llm_json_bytes(
                {
                    'reply': '已按 qwen4-max/kimi-k3.1-pro 直连模式生成回复。',
                    'cardKind': 'plan_diff',
                    'cardTitle': '测试草案',
                    'cardRationale': '验证直连参数',
                    'operations': [],
                    'memorySummary': None,
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://dashscope.aliyuncs.com/compatible-mode/v1',
            api_key='sk-test-qwen',
            text_model='qwen4-max',
            http_executor=fake_http,
            response_format_mode='json_object',
            disable_thinking=True,
        )
        svc = PersonalAgentService(store=self.store, provider=provider, default_timeout_seconds=12.0)
        res = svc.handle_turn(
            'sub_qwen',
            {'scene': 'general', 'userMessage': '今晚练什么', 'timeBudgetMs': 10000},
            idempotency_key='qwen-direct-1',
        )
        self.assertEqual(len(captured), 1)  # 仅发 1 次，不再首轮 400 试探
        self.assertEqual(captured[0]['body']['model'], 'qwen4-max')
        self.assertEqual(captured[0]['body']['response_format'], {'type': 'json_object'})
        self.assertIs(captured[0]['body']['enable_thinking'], False)
        self.assertGreater(captured[0]['timeout'], 8.0)
        self.assertEqual(res['sourceMode'], 'cloud_personalized')

    def test_calendar_plan_llm_guardrail_and_persistence(self) -> None:
        captured_messages: list[list[dict[str, Any]]] = []

        def fake_http(_url: str, _headers: dict[str, str], body: bytes, _timeout: float) -> tuple[int, bytes]:
            parsed = json.loads(body.decode('utf-8'))
            captured_messages.append(parsed['messages'])
            return 200, _llm_json_bytes(
                {
                    'reply': '已为你排好未来两天的健康日历，确认后会直接同步到日历。',
                    'cardKind': 'calendar_plan',
                    'cardTitle': '两天定制排期',
                    'cardRationale': '胸肩力量结合一天主动恢复',
                    'operations': [],
                    'calendarPlans': [
                        {
                            'localDate': '2026-12-20',
                            'title': '胸肩训练',
                            'note': '保持肩胛稳定',
                            'isRestDay': False,
                            'items': [
                                {'exerciseId': 'dumbbell_bench_press', 'targetSets': 15, 'targetReps': 10},
                                {'exerciseId': 'fake_laser_squat', 'targetSets': 3, 'targetReps': 12},
                            ],
                        },
                        {
                            'localDate': '2026-02-30',  # 非法公历日期必须丢弃
                            'title': '非法日期',
                            'note': '',
                            'isRestDay': False,
                            'items': [{'exerciseId': 'push_up', 'targetSets': 3, 'targetReps': 12}],
                        },
                        {
                            'localDate': '2026-12-21',
                            'title': '休息日',
                            'note': '轻度拉伸',
                            'isRestDay': True,
                            'items': [{'exerciseId': 'push_up', 'targetSets': 3, 'targetReps': 12}],
                        },
                    ],
                    'memorySummary': '用户偏好按日期排课',
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key='sk-test-cal',
            http_executor=fake_http,
        )
        svc = PersonalAgentService(store=self.store, provider=provider, daily_cap=50)
        res = svc.handle_turn(
            'sub_cal',
            {
                'scene': 'plan_coach',
                'userMessage': '帮我把明后天训练写入健康日历',
                'clientContext': {
                    'goal': 'muscle_gain',
                    'daysPerWeek': 4,
                    'equipmentEnvironment': 'dumbbell_home',
                    'localDate': '2026-12-20',
                    'localHour': 10,
                    'calendarScheduleRevision': 5,
                },
            },
            idempotency_key='cal-llm-1',
        )

        # 验证 clientContext 携带了 localDate 与 calendarScheduleRevision
        self.assertIn('"localDate": "2026-12-20"', captured_messages[0][1]['content'])
        self.assertIn('"calendarScheduleRevision": 5', captured_messages[0][1]['content'])

        self.assertEqual(len(res['cards']), 1)
        card = res['cards'][0]
        self.assertEqual(card['kind'], 'calendar_plan')
        self.assertEqual(card['actionLabel'], '确认写入日历')
        self.assertEqual(card['expectedCalendarRevision'], 5)

        days = card['calendarPlans']
        self.assertEqual(len(days), 2)
        self.assertEqual(days[0]['localDate'], '2026-12-20')
        self.assertEqual(len(days[0]['items']), 1)
        self.assertEqual(days[0]['items'][0]['exerciseId'], 'dumbbell_bench_press')
        self.assertEqual(days[0]['items'][0]['targetSets'], 10)  # 钳位至 1..10
        self.assertEqual(days[1]['localDate'], '2026-12-21')
        self.assertTrue(days[1]['isRestDay'])
        self.assertEqual(days[1]['items'], [])

        # 从 SQLite 读回确认持久化完整
        persisted = self.store.get_card('sub_cal', card['cardId'])
        self.assertIsNotNone(persisted)
        assert persisted is not None
        self.assertEqual(persisted['expectedCalendarRevision'], 5)
        self.assertEqual(len(persisted['calendarPlans']), 2)

    def test_calendar_plan_deterministic_fallback_7_days(self) -> None:
        res = self.service.handle_turn(
            'sub_cal_fb',
            {
                'scene': 'plan_coach',
                'userMessage': '帮我把本周训练排进健康日历',
                'clientContext': {
                    'goal': 'fat_loss',
                    'daysPerWeek': 4,
                    'equipmentEnvironment': 'dumbbell_home',
                    'localDate': '2026-12-20',
                    'localHour': 9,
                    'calendarScheduleRevision': 2,
                },
            },
            idempotency_key='cal-fb-1',
        )
        self.assertEqual(res['sourceMode'], 'local_tier1')
        self.assertEqual(len(res['cards']), 1)
        card = res['cards'][0]
        self.assertEqual(card['kind'], 'calendar_plan')
        self.assertEqual(card['expectedCalendarRevision'], 2)
        days = card['calendarPlans']
        self.assertEqual(len(days), 7)
        self.assertEqual(days[0]['localDate'], '2026-12-20')
        self.assertEqual(days[-1]['localDate'], '2026-12-26')
        self.assertEqual(sum(1 for d in days if not d['isRestDay']), 4)
        self.assertEqual(sum(1 for d in days if d['isRestDay']), 3)

    def test_meal_plan_llm_guardrail_allergen_whitelist_and_persistence(self) -> None:
        captured_messages: list[list[dict[str, Any]]] = []

        def fake_http(_url: str, _headers: dict[str, str], body: bytes, _timeout: float) -> tuple[int, bytes]:
            parsed = json.loads(body.decode('utf-8'))
            captured_messages.append(parsed['messages'])
            return 200, _llm_json_bytes(
                {
                    'reply': '已避开大豆过敏原为你定制今日高蛋白减脂餐，点击确认后同步到一周排餐。',
                    'cardKind': 'meal_plan',
                    'cardTitle': '今日无豆减脂餐单',
                    'cardRationale': '严格从安全菜谱白名单筛选',
                    'operations': [],
                    'calendarPlans': [],
                    'mealPlans': [
                        {'localDate': '2026-12-20', 'slot': 'bf', 'recipeId': 'bf_03_chicken_pumpkin_millet', 'servings': 9.0},
                        {'localDate': '2026-12-20', 'slot': 'lunch', 'recipeId': 'lu_04_tofu_edamame_quinoa', 'servings': 1.0},  # 含大豆，不在安全白名单中必须拦截
                        {'localDate': '2026-02-30', 'slot': 'dinner', 'recipeId': 'dn_03_steamed_chicken_yam_bokchoy', 'servings': 1.0},  # 非法日期必须拦截
                        {'localDate': '2026-12-20', 'slot': 'dinner', 'recipeId': 'dn_03_steamed_chicken_yam_bokchoy', 'servings': 1.5},
                    ],
                    'memorySummary': '用户需要无大豆高蛋白减脂餐',
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key='sk-test-meal',
            http_executor=fake_http,
        )
        svc = PersonalAgentService(store=self.store, provider=provider, daily_cap=50)
        res = svc.handle_turn(
            'sub_meal',
            {
                'scene': 'nutrition',
                'userMessage': '帮我定制今天减脂健康餐',
                'clientContext': {
                    'goal': 'fat_loss',
                    'localDate': '2026-12-20',
                    'localHour': 9,
                    'excludedAllergens': ['soy'],
                    'safeCandidateRecipeIDs': [
                        'bf_03_chicken_pumpkin_millet',
                        'lu_01_chicken_rice_broccoli',
                        'dn_03_steamed_chicken_yam_bokchoy',
                    ],
                    'plateauStatus': 'suspected_plateau',
                    'calorieBalanceBand': 'near_maintenance',
                    'undertrainedZones': ['mat_legs', 'mat_back'],
                },
            },
            idempotency_key='meal-llm-1',
        )

        # 验证脱敏体态与肌群信号已注入上下文
        ctx_blob = captured_messages[0][1]['content']
        self.assertIn('"plateauStatus": "suspected_plateau"', ctx_blob)
        self.assertIn('"undertrainedZones": ["mat_legs", "mat_back"]', ctx_blob)

        self.assertEqual(len(res['cards']), 1)
        card = res['cards'][0]
        self.assertEqual(card['kind'], 'meal_plan')
        self.assertEqual(card['actionLabel'], '确认写入排餐')
        meals = card['mealPlans']
        self.assertEqual(len(meals), 2)
        self.assertEqual(meals[0]['slot'], 'breakfast')  # bf 归一化为 breakfast
        self.assertEqual(meals[0]['recipeId'], 'bf_03_chicken_pumpkin_millet')
        self.assertEqual(meals[0]['servings'], 5.0)  # 钳位至 0.5..5.0
        self.assertEqual(meals[1]['recipeId'], 'dn_03_steamed_chicken_yam_bokchoy')
        self.assertEqual(meals[1]['servings'], 1.5)

        # SQLite 持久化读回验证
        persisted = self.store.get_card('sub_meal', card['cardId'])
        self.assertIsNotNone(persisted)
        assert persisted is not None
        self.assertEqual(len(persisted['mealPlans']), 2)

    def test_meal_plan_plateau_and_weak_muscle_deterministic_fallbacks(self) -> None:
        safe_recipes = [
            'bf_03_chicken_pumpkin_millet',
            'lu_01_chicken_rice_broccoli',
            'dn_03_steamed_chicken_yam_bokchoy',
        ]
        # 1. 健康餐定制兜底
        r_meal = self.service.handle_turn(
            'sub_fb_insights',
            {
                'scene': 'nutrition',
                'userMessage': '帮我定制今天减脂健康餐',
                'clientContext': {
                    'goal': 'fat_loss',
                    'localDate': '2026-12-20',
                    'safeCandidateRecipeIDs': safe_recipes,
                    'excludedAllergens': ['soy', 'dairy'],
                },
            },
            idempotency_key='fb-meal-1',
        )
        self.assertEqual(len(r_meal['cards']), 1)
        self.assertEqual(r_meal['cards'][0]['kind'], 'meal_plan')
        self.assertEqual(len(r_meal['cards'][0]['mealPlans']), 3)
        self.assertTrue(all(m['recipeId'] in safe_recipes for m in r_meal['cards'][0]['mealPlans']))

        # 2. 减脂平台期分析兜底
        r_plateau = self.service.handle_turn(
            'sub_fb_insights',
            {
                'scene': 'weekly_review',
                'userMessage': '最近两周体重不动，我是不是进入减脂平台期了？',
                'clientContext': {
                    'goal': 'fat_loss',
                    'localDate': '2026-12-20',
                    'plateauStatus': 'suspected_plateau',
                    'calorieBalanceBand': 'near_maintenance',
                    'safeCandidateRecipeIDs': safe_recipes,
                },
            },
            idempotency_key='fb-plateau-1',
        )
        self.assertIn('平台期', r_plateau['reply'])
        self.assertEqual(r_plateau['cards'], [])

        # 3. 薄弱肌群分析与补强草案兜底
        r_weak = self.service.handle_turn(
            'sub_fb_insights',
            {
                'scene': 'plan_coach',
                'userMessage': '帮我看看最近哪些肌群比较薄弱',
                'clientContext': {
                    'goal': 'muscle_gain',
                    'localDate': '2026-12-20',
                    'undertrainedZones': ['mat_legs', 'mat_back'],
                    'recent30dMuscleSets': {'mat_chest': 16, 'mat_arms': 12, 'mat_legs': 1, 'mat_back': 0},
                },
            },
            idempotency_key='fb-weak-1',
        )
        self.assertIn('腿部', r_weak['reply'])
        self.assertIn('背部', r_weak['reply'])
        self.assertEqual(r_weak['cards'], [])
        r_weak = self.service.handle_turn(
            'sub_fb_insights',
            {'scene': 'plan_coach', 'userMessage': '请为薄弱肌群制定补强训练计划',
             'clientContext': {'undertrainedZones': ['mat_legs', 'mat_back']}},
            idempotency_key='fb-weak-2',
        )
        self.assertEqual(len(r_weak['cards']), 1)
        op_ids = [o['exerciseId'] for o in r_weak['cards'][0]['operations']]
        self.assertIn('bodyweight-squat', op_ids)
        self.assertIn('single_arm_dumbbell_row', op_ids)

    def test_weekday_muscle_calendar_schedule_parsing(self) -> None:
        # 2026-12-20 是周日（isoweekday = 7），接下来 14 天中应精确命中 2 个周一、2 个周三、2 个周五
        res = self.service.handle_turn(
            'sub_weekday_cal',
            {
                'scene': 'plan_coach',
                'userMessage': '我周一练胸，周三练背，周五练腿，帮我写进日历',
                'clientContext': {
                    'goal': 'muscle_gain',
                    'localDate': '2026-12-20',
                    'localWeekday': 7,
                    'calendarScheduleRevision': 1,
                },
            },
            idempotency_key='wd-cal-1',
        )
        self.assertEqual(len(res['cards']), 1)
        card = res['cards'][0]
        self.assertEqual(card['kind'], 'calendar_plan')
        days = card['calendarPlans']
        self.assertEqual(len(days), 6)
        by_date = {d['localDate']: d for d in days}
        # 周一 2026-12-21 & 2026-12-28 -> 胸部训练
        self.assertEqual(by_date['2026-12-21']['title'], '胸部训练')
        self.assertEqual(by_date['2026-12-28']['title'], '胸部训练')
        # 周三 2026-12-23 & 2026-12-30 -> 背部训练
        self.assertEqual(by_date['2026-12-23']['title'], '背部训练')
        self.assertEqual(by_date['2026-12-30']['title'], '背部训练')
        # 周五 2026-12-25 & 2027-01-01 -> 腿部训练
        self.assertEqual(by_date['2026-12-25']['title'], '腿部训练')
        self.assertEqual(by_date['2027-01-01']['title'], '腿部训练')


if __name__ == '__main__':
    unittest.main()
