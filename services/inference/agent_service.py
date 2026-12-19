"""P4 云端 Personal Agent 核心编排引擎（多轮对话、记忆召回、决策卡、主动关怀与 Dreaming）。

核心工程机制（对齐 simplexai-labs/linger 与 Lymma 隐私红线）：
- 轻量分级优先级调度器：P0 实时对话 > P1 主动关怀 > P2 Dreaming / 异步周复盘；
- 严格 4.5 s 文本交互超时预算，上游不可用或超时自动无缝降级为确定性教练建议；
- 零直接写库权：任何计划调整只输出带版本号与过期时间的结构化 DecisionCard；
- 支持 SSE 分阶段流式输出（retrieving_memory -> reasoning -> validating_card -> text_delta -> card_proposed -> completed/degraded）；
- 完整支持 Proactive 主动评估（同日去重、静默时段、不适熔断、每日至多 1 条）与 Dreaming 规则自进化（显式 1 次 / 隐式 2 次，上限 20 条）。
"""

from __future__ import annotations

import heapq
import itertools
import json
import os
import re
import threading
import time
import uuid
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from typing import Any, Iterator

from .agent_guardrail import (
    AgentProblem,
    assemble_cache_friendly_messages,
    enforce_no_forbidden_privacy_keys,
    sanitize_assistant_text,
    validate_calendar_plans,
    validate_card_operations,
    validate_meal_plans,
)
from .agent_store import (
    MAX_LEARNED_RULES,
    AgentStore,
    compute_proactive_source_key,
    utc_now_iso,
)
from .provider import OpenAICompatibleProvider, ProviderError
from .service import CURATED_EXERCISE_IDS, CURATED_RECIPE_CATALOG, DailyQuotaLimiter, TEXT_TIMEOUT_SECONDS

PRIORITY_LIVE_TURN = 0
PRIORITY_PROACTIVE = 1
PRIORITY_BACKGROUND = 2

VALID_SCENES: frozenset[str] = frozenset({'general', 'plan_coach', 'post_workout', 'nutrition', 'weekly_review'})
VALID_CARD_DECISIONS: frozenset[str] = frozenset({'applied', 'rejected', 'conflict_dropped'})
VALID_FEEDBACK_SIGNALS: frozenset[str] = frozenset({'none', 'remind_sooner', 'not_needed', 'mute_this_kind', 'wrong_time'})
EXPLICIT_FEEDBACK_SIGNALS: frozenset[str] = frozenset({'mute_this_kind', 'wrong_time'})

QUIET_HOUR_START = 22
QUIET_HOUR_END = 8

# 常见健身同义词扩展表（替代语义向量，配合 FTS5 + RRF 提升中文/英文召回率）
SYNONYM_MAP: dict[str, list[str]] = {
    '哑铃': ['dumbbell', '器械', '自由重量'],
    '深蹲': ['squat', '下肢', '腿部'],
    '弯举': ['curl', '二头', '手臂'],
    '卧推': ['bench', '胸', '推类'],
    '划船': ['row', '背', '拉类'],
    '减脂': ['fat_loss', '有氧', '热量'],
    '增肌': ['muscle_gain', '渐进负荷', '蛋白'],
    '疲劳': ['减量', '恢复', '休息日'],
    '休息': ['rest', '恢复', '减量'],
    '肩': ['shoulder', '侧平举', '推举'],
}


def expand_query_alternates(text: str) -> list[str]:
    lowered = text.lower()
    alternates: list[str] = []
    for key, values in SYNONYM_MAP.items():
        if key in lowered or any(v in lowered for v in values):
            for v in values:
                if v not in alternates:
                    alternates.append(v)
        if len(alternates) >= 6:
            break
    return alternates[:6]


class PriorityScheduler:
    """轻量进程内优先级槽位调度器（P0 实时对话可插队抢占待排队的 P1/P2 任务）。"""

    def __init__(self, max_concurrency: int = 4) -> None:
        self._max_concurrency = max(1, int(max_concurrency))
        self._active = 0
        self._cond = threading.Condition()
        self._waiters: list[tuple[int, int, threading.Event]] = []
        self._counter = itertools.count()

    @contextmanager
    def acquire(self, priority: int, timeout: float = 4.5) -> Iterator[None]:
        deadline = time.monotonic() + max(0.05, timeout)
        with self._cond:
            if self._active < self._max_concurrency and not self._waiters:
                self._active += 1
            else:
                ticket = (priority, next(self._counter), threading.Event())
                heapq.heappush(self._waiters, ticket)
                while True:
                    if self._active < self._max_concurrency and self._waiters[0] is ticket:
                        heapq.heappop(self._waiters)
                        self._active += 1
                        break
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        self._waiters = [w for w in self._waiters if w is not ticket]
                        heapq.heapify(self._waiters)
                        raise AgentProblem(
                            status=503,
                            code='scheduler_busy',
                            title='Agent Scheduler Busy',
                            detail='当前实时队列繁忙，已触发本机兜底引擎。',
                        )
                    self._cond.wait(timeout=remaining)
        try:
            yield
        finally:
            with self._cond:
                self._active = max(0, self._active - 1)
                self._cond.notify_all()


class PersonalAgentService:
    """Lymma P4 Personal Agent 业务服务内核（零第三方依赖，可被单测直接驱动）。"""

    def __init__(
        self,
        store: AgentStore,
        provider: OpenAICompatibleProvider | None = None,
        daily_cap: int | None = None,
        max_concurrency: int = 4,
        default_timeout_seconds: float | None = None,
    ) -> None:
        self.store = store
        self.provider = provider or OpenAICompatibleProvider()
        resolved_cap = daily_cap if daily_cap is not None else int(os.environ.get('LYMMA_AGENT_DAILY_CAP', '120'))
        self.quota = DailyQuotaLimiter(daily_cap=resolved_cap)
        self.scheduler = PriorityScheduler(max_concurrency=max_concurrency)
        env_timeout = os.environ.get('LYMMA_AGENT_TIMEOUT_SECONDS')
        raw_timeout = default_timeout_seconds if default_timeout_seconds is not None else (
            float(env_timeout) if env_timeout else TEXT_TIMEOUT_SECONDS
        )
        self.default_timeout_seconds = max(0.3, min(30.0, float(raw_timeout)))
        self._active_threads: list[threading.Thread] = []

    @property
    def provider_status(self) -> str:
        return 'configured' if self.provider.is_configured else 'fallback'

    # ------------------------------------------------------------------
    # 1. 多轮对话与 SSE 编排 (/v1/agent/turns, /v1/agent/runs/{id})
    # ------------------------------------------------------------------

    def handle_turn(
        self,
        subject_id: str,
        payload: dict[str, Any],
        *,
        idempotency_key: str | None = None,
    ) -> dict[str, Any]:
        """同步或异步执行一轮 Personal Agent 对话，返回标准 JSON 载荷。"""
        enforce_no_forbidden_privacy_keys(payload)
        clean_subject = _require_subject(subject_id)
        idem = _resolve_idempotency_key(idempotency_key or payload.get('idempotencyKey'))

        # 幂等重放：相同 Idempotency-Key 直接返回已有 Run 结果，绝不重复写消息
        existing_run = self.store.get_run_by_idempotency(clean_subject, idem)
        if existing_run:
            cards = self.store.get_cards_by_ids(clean_subject, existing_run['cardIds'])
            return {
                'run': existing_run,
                'sessionId': existing_run['sessionId'],
                'reply': existing_run['responseText'],
                'sourceMode': existing_run['sourceMode'],
                'cards': cards,
                'replayed': True,
            }

        self._consume_quota(clean_subject)

        scene = str(payload.get('scene', 'general')).strip().lower()
        if scene not in VALID_SCENES:
            scene = 'general'
        user_message = str(payload.get('userMessage', '') or '').strip()
        if not user_message:
            raise AgentProblem(422, 'empty_message', 'Empty User Message', 'userMessage 不能为空')
        input_kind = str(payload.get('inputKind', 'text')).strip() or 'text'
        client_context = payload.get('clientContext') if isinstance(payload.get('clientContext'), dict) else {}
        local_date = str(client_context.get('localDate') or datetime.now(timezone.utc).strftime('%Y-%m-%d'))[:10]
        time_budget_ms = int(payload.get('timeBudgetMs') or int(self.default_timeout_seconds * 1000))
        timeout_sec = max(0.3, min(self.default_timeout_seconds, time_budget_ms / 1000.0))
        async_review = bool(payload.get('asyncReview', False)) or scene == 'weekly_review'

        session_id = self.store.get_or_create_session(clean_subject, payload.get('sessionId'))
        user_msg = self.store.append_message(
            session_id=session_id,
            subject_id=clean_subject,
            idempotency_key=f'user:{idem}',
            role='user',
            input_kind=input_kind,
            scene=scene,
            content=user_message[:1200],
        )
        self.store.index_conversation_chunk(
            subject_id=clean_subject,
            local_date=local_date,
            source_ref=f'msg:{user_msg["messageId"]}',
            content=user_message[:600],
        )
        self._sync_profile_from_context(clean_subject, client_context)

        priority = PRIORITY_BACKGROUND if async_review else PRIORITY_LIVE_TURN
        run = self.store.create_run(
            session_id=session_id,
            subject_id=clean_subject,
            idempotency_key=idem,
            scene=scene,
            status='queued' if async_review else 'running',
            priority=priority,
        )

        if async_review and payload.get('runInBackground', False):
            worker = threading.Thread(
                target=self._execute_run_safe,
                args=(clean_subject, session_id, run['runId'], idem, scene, user_message, client_context, local_date, timeout_sec, priority),
                daemon=True,
            )
            self._active_threads.append(worker)
            worker.start()
            return {
                'run': run,
                'sessionId': session_id,
                'reply': '',
                'sourceMode': 'local_tier1',
                'cards': [],
                'replayed': False,
            }

        return self._execute_run(
            subject_id=clean_subject,
            session_id=session_id,
            run_id=run['runId'],
            idem=idem,
            scene=scene,
            user_message=user_message,
            client_context=client_context,
            local_date=local_date,
            timeout_sec=timeout_sec,
            priority=priority,
        )

    def stream_turn_events(
        self,
        subject_id: str,
        payload: dict[str, Any],
        *,
        idempotency_key: str | None = None,
    ) -> Iterator[dict[str, Any]]:
        """生成器：输出 SSE 分阶段事件（供路由层封装 text/event-stream，也可由单测直接消费）。"""
        yield {'event': 'phase', 'data': {'code': 'retrieving_memory'}}
        yield {'event': 'phase', 'data': {'code': 'reasoning'}}
        result = self.handle_turn(subject_id, payload, idempotency_key=idempotency_key)
        yield {'event': 'phase', 'data': {'code': 'validating_card'}}

        reply = result.get('reply', '')
        # 按语义分片推送文本增量，便于前端流式渲染
        chunk_size = 24
        for idx in range(0, len(reply), chunk_size):
            yield {'event': 'text_delta', 'data': {'delta': reply[idx : idx + chunk_size]}}

        for card in result.get('cards', []):
            yield {'event': 'card_proposed', 'data': card}

        run_status = result['run']['status']
        if run_status == 'degraded':
            yield {
                'event': 'degraded',
                'data': {
                    'runId': result['run']['runId'],
                    'sessionId': result['sessionId'],
                    'sourceMode': result['sourceMode'],
                    'reply': reply,
                    'cards': result.get('cards', []),
                },
            }
        else:
            yield {
                'event': 'completed',
                'data': {
                    'runId': result['run']['runId'],
                    'sessionId': result['sessionId'],
                    'sourceMode': result['sourceMode'],
                    'reply': reply,
                    'cards': result.get('cards', []),
                    'replayed': result.get('replayed', False),
                },
            }

    def get_run(self, subject_id: str, run_id: str) -> dict[str, Any]:
        clean_subject = _require_subject(subject_id)
        run = self.store.get_run(clean_subject, run_id)
        if not run:
            raise AgentProblem(404, 'run_not_found', 'Run Not Found', f'未找到任务 {run_id}')
        cards = self.store.get_cards_by_ids(clean_subject, run['cardIds'])
        return {'run': run, 'cards': cards}

    def cancel_run(self, subject_id: str, run_id: str) -> dict[str, Any]:
        clean_subject = _require_subject(subject_id)
        run = self.store.cancel_run(clean_subject, run_id)
        if not run:
            raise AgentProblem(404, 'run_not_found', 'Run Not Found', f'未找到任务 {run_id}')
        return {'run': run}

    # ------------------------------------------------------------------
    # 2. 类型化决策卡审批回执 (/v1/agent/cards/{card_id}/decide)
    # ------------------------------------------------------------------

    def decide_card(
        self,
        subject_id: str,
        card_id: str,
        payload: dict[str, Any],
        *,
        idempotency_key: str | None = None,
    ) -> dict[str, Any]:
        enforce_no_forbidden_privacy_keys(payload)
        clean_subject = _require_subject(subject_id)
        idem = _resolve_idempotency_key(idempotency_key or payload.get('idempotencyKey'))

        cached = self.store.get_card_decision_receipt(clean_subject, idem)
        if cached is not None:
            return cached

        card = self.store.get_card(clean_subject, card_id)
        if not card:
            raise AgentProblem(404, 'card_not_found', 'Decision Card Not Found', f'未找到决策卡 {card_id}')

        decision = str(payload.get('decision', '')).strip().lower()
        if decision not in VALID_CARD_DECISIONS:
            raise AgentProblem(422, 'invalid_decision', 'Invalid Decision', f'不支持的决策终态: {decision}')

        feedback = str(payload.get('feedbackSignal', 'none')).strip().lower()
        if feedback not in VALID_FEEDBACK_SIGNALS:
            feedback = 'none'

        # 对齐 Linger typedcard: 所属 Run 已被用户取消或卡片已过期时，严禁批准落盘
        if decision == 'applied':
            if card.get('runId'):
                run = self.store.get_run(clean_subject, str(card['runId']))
                if run and run['status'] == 'canceled':
                    raise AgentProblem(409, 'run_canceled', 'Originating Run Canceled', '所属对话任务已取消，该卡片不可再执行')
            if card['status'] != 'pending':
                raise AgentProblem(409, 'card_not_pending', 'Card Already Finalized', f'卡片当前状态为 {card["status"]}，不可重复应用')
            expires_at = card.get('expiresAt')
            if expires_at and str(expires_at) <= utc_now_iso():
                self.store.record_card_decision(
                    subject_id=clean_subject,
                    card_id=card_id,
                    decision='expired',
                    feedback_signal=feedback,
                    idempotency_key=f'expire:{card_id}',
                )
                raise AgentProblem(409, 'card_expired', 'Card Expired', '该建议卡已过期，请重新生成最新草案')

        return self.store.record_card_decision(
            subject_id=clean_subject,
            card_id=card_id,
            decision=decision,
            feedback_signal=feedback,
            idempotency_key=idem,
        )

    # ------------------------------------------------------------------
    # 3. 主动关怀评估 (/v1/agent/proactive/evaluate)
    # ------------------------------------------------------------------

    def evaluate_proactive(self, subject_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        enforce_no_forbidden_privacy_keys(payload)
        clean_subject = _require_subject(subject_id)

        trigger_kind = str(payload.get('triggerKind', 'daily_brief')).strip().lower()
        local_date = str(payload.get('localDate') or datetime.now(timezone.utc).strftime('%Y-%m-%d'))[:10]
        local_hour = int(payload.get('localHour', 9)) % 24
        discomfort = bool(payload.get('userReportedDiscomfort', False))
        completed_today = bool(payload.get('hasCompletedWorkoutToday', False))
        is_rest_day = bool(payload.get('isPlannedRestDay', False))
        planned_title = str(payload.get('plannedTitleToday', '') or '').strip()[:80]

        with self.scheduler.acquire(PRIORITY_PROACTIVE, timeout=3.0):
            # 1) 不适自评静音保护
            if discomfort:
                return {'decision': 'silent', 'reason': 'user_reported_discomfort', 'messageText': None, 'card': None, 'trackedItem': None}

            # 2) 静默时段保护（22:00 - 07:59）
            if local_hour >= QUIET_HOUR_START or local_hour < QUIET_HOUR_END:
                tracked = self.store.add_or_update_tracking_item(
                    subject_id=clean_subject,
                    kind='habit_check',
                    content=f'静默时段暂缓提醒：{planned_title or trigger_kind}',
                    due_at=f'{local_date}T08:00:00',
                )
                return {
                    'decision': 'track',
                    'reason': 'quiet_hours_deferred',
                    'messageText': None,
                    'card': None,
                    'trackedItem': tracked,
                }

            # 3) 检查用户 Dreaming 习得规则（如已静音此类提醒则静默）
            active_rules = self.store.list_learned_rules(clean_subject, active_only=True)
            for rule in active_rules:
                if rule['kindKey'] in (trigger_kind, f'mute:{trigger_kind}') and '静音' in rule['ruleText']:
                    return {
                        'decision': 'silent',
                        'reason': 'muted_by_learned_rule',
                        'messageText': None,
                        'card': None,
                        'trackedItem': None,
                    }

            # 4) 同一本地日最多 1 条主动留言（对齐 pf-mochi-conversation.md）
            if self.store.count_notified_proactive_on_date(clean_subject, local_date) >= 1:
                return {
                    'decision': 'silent',
                    'reason': 'daily_proactive_cap_reached',
                    'messageText': None,
                    'card': None,
                    'trackedItem': None,
                }

            # 5) 组装单屏具体留言（第一行结论 + 依据 + 一个具体下一步）
            if completed_today:
                brief_text = '今天的训练已经稳稳记好了。趁体感还在，要不要聊聊哪个动作今天最有感觉？'
                content_fingerprint = f'post_done:{planned_title}'
            elif is_rest_day:
                brief_text = '今天是计划休息日，好好恢复。想提前看看明天的安排吗？'
                content_fingerprint = 'rest_day'
            elif planned_title:
                brief_text = f'今天计划安排了「{planned_title}」。想在家用哑铃练，还是去健身房？'
                content_fingerprint = f'planned:{planned_title}'
            else:
                brief_text = '今天还没排定训练计划，想留多少时间轻松活动一下？'
                content_fingerprint = 'open_day'

            source_key = compute_proactive_source_key(clean_subject, trigger_kind, content_fingerprint, local_date)
            if self.store.has_proactive_event(source_key):
                return {
                    'decision': 'silent',
                    'reason': 'duplicate_source_key_today',
                    'messageText': None,
                    'card': None,
                    'trackedItem': None,
                }

            session_id = self.store.get_or_create_session(clean_subject)
            msg = self.store.append_message(
                session_id=session_id,
                subject_id=clean_subject,
                idempotency_key=f'proactive:{source_key}',
                role='proactive',
                input_kind='system_brief',
                scene='general',
                content=brief_text,
                source_mode='local_tier1',
            )
            self.store.record_proactive_event(
                source_key=source_key,
                subject_id=clean_subject,
                local_date=local_date,
                trigger_kind=trigger_kind,
                decision='notify',
                message_text=brief_text,
            )
            return {
                'decision': 'notify',
                'reason': 'proactive_brief_delivered',
                'sourceKey': source_key,
                'messageId': msg['messageId'],
                'messageText': brief_text,
                'card': None,
                'trackedItem': None,
            }

    # ------------------------------------------------------------------
    # 4. Dreaming 夜间规则学习 (/v1/agent/dreaming/run)
    # ------------------------------------------------------------------

    def run_dreaming(self, subject_id: str, payload: dict[str, Any] | None = None) -> dict[str, Any]:
        """扫描未处理的卡片/主动关怀反馈：显式 1 次成 active，隐式 2 次由 clue 晋升 active，上限 20 条。"""
        clean_subject = _require_subject(subject_id)
        body = payload or {}
        enforce_no_forbidden_privacy_keys(body)

        with self.scheduler.acquire(PRIORITY_BACKGROUND, timeout=4.5):
            samples = self.store.collect_undreamed_feedback(clean_subject)
            # 也支持显式注入的反馈列表（便于批处理/测试）
            injected = body.get('feedbackEvents')
            if isinstance(injected, list):
                for item in injected[:30]:
                    if not isinstance(item, dict):
                        continue
                    fb = str(item.get('feedback', 'none')).strip().lower()
                    kind_key = str(item.get('kindKey', 'general')).strip()[:64]
                    if fb in VALID_FEEDBACK_SIGNALS and fb != 'none':
                        samples.append(
                            {
                                'sourceTable': 'injected',
                                'sourceId': str(item.get('sourceId', uuid.uuid4().hex[:8])),
                                'kindKey': kind_key,
                                'feedback': fb,
                                'timeWindow': item.get('timeWindow'),
                            }
                        )

            updated_rules: list[dict[str, Any]] = []
            for sample in samples:
                fb = sample['feedback']
                kind_key = sample['kindKey']
                is_explicit = fb in EXPLICIT_FEEDBACK_SIGNALS
                rule_key = f'{fb}:{kind_key}'
                rule_text = _render_learned_rule_text(kind_key, fb, sample.get('timeWindow'))
                rule = self.store.record_rule_signal(
                    subject_id=clean_subject,
                    kind_key=rule_key,
                    rule_text=rule_text,
                    is_explicit=is_explicit,
                    time_window=sample.get('timeWindow'),
                )
                updated_rules.append(rule)

            self.store.mark_feedback_dreamed(clean_subject, samples)
            all_active = self.store.list_learned_rules(clean_subject, active_only=True)
            return {
                'processedCount': len(samples),
                'updatedRules': updated_rules,
                'activeRuleCount': len(all_active),
                'maxActiveRules': MAX_LEARNED_RULES,
            }

    # ------------------------------------------------------------------
    # 5. 透明化记忆查询、修改与清空 (/v1/agent/memory)
    # ------------------------------------------------------------------

    def get_memory(self, subject_id: str) -> dict[str, Any]:
        clean_subject = _require_subject(subject_id)
        rev, profile = self.store.get_profile(clean_subject)
        return {
            'profileRevision': rev,
            'profile': profile,
            'summaries': self.store.list_summaries(clean_subject),
            'trackingItems': self.store.list_tracking_items(clean_subject, status=None),
            'learnedRules': self.store.list_learned_rules(clean_subject, active_only=False),
        }

    def patch_memory_profile(self, subject_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        enforce_no_forbidden_privacy_keys(payload)
        clean_subject = _require_subject(subject_id)
        profile_patch = payload.get('profile')
        if not isinstance(profile_patch, dict):
            raise AgentProblem(422, 'invalid_profile_patch', 'Invalid Profile Patch', 'profile 必须为键值对象')
        expected_rev = payload.get('expectedRevision')
        if expected_rev is not None:
            expected_rev = int(expected_rev)
        res = self.store.upsert_profile(clean_subject, profile_patch, expected_revision=expected_rev)
        if res is None:
            raise AgentProblem(409, 'stale_revision', 'Profile Revision Conflict', '画像版本号已更新，请刷新后重试')
        new_rev, merged = res
        return {'profileRevision': new_rev, 'profile': merged}

    def delete_memory(self, subject_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        clean_subject = _require_subject(subject_id)
        if payload.get('clearAll') is True:
            self.store.clear_all_memory(clean_subject)
            return {'clearedAll': True, 'deleted': True}
        target_type = str(payload.get('targetType', '')).strip().lower()
        target_id = str(payload.get('targetId', '')).strip()
        if not target_type or not target_id:
            raise AgentProblem(422, 'missing_target', 'Missing Delete Target', '需要提供 targetType 与 targetId，或设置 clearAll=true')
        deleted = self.store.delete_memory_entry(clean_subject, target_type, target_id)
        if not deleted:
            raise AgentProblem(404, 'memory_not_found', 'Memory Entry Not Found', '未找到指定的记忆条目')
        return {'clearedAll': False, 'deleted': True, 'targetType': target_type, 'targetId': target_id}

    # ------------------------------------------------------------------
    # Internal Execution & Fallback
    # ------------------------------------------------------------------

    def _consume_quota(self, subject_id: str) -> None:
        try:
            self.quota.consume(subject_id)
        except Exception as exc:
            raise AgentProblem(429, 'quota_exceeded', 'Daily Quota Exceeded', '今日 Personal Agent 调用已达配额上限，已切换本机引擎') from exc

    def _sync_profile_from_context(self, subject_id: str, client_context: dict[str, Any]) -> None:
        patch: dict[str, str] = {}
        for field in ('goal', 'experience', 'equipmentEnvironment'):
            val = client_context.get(field)
            if isinstance(val, str) and val.strip():
                patch[field] = val.strip()
        if isinstance(client_context.get('daysPerWeek'), int):
            patch['daysPerWeek'] = str(client_context['daysPerWeek'])
        if patch:
            self.store.upsert_profile(subject_id, patch)

    def _execute_run_safe(self, *args: Any) -> None:
        try:
            self._execute_run(*args)
        except Exception:
            pass

    def _execute_run(
        self,
        subject_id: str,
        session_id: str,
        run_id: str,
        idem: str,
        scene: str,
        user_message: str,
        client_context: dict[str, Any],
        local_date: str,
        timeout_sec: float,
        priority: int,
    ) -> dict[str, Any]:
        started_at = time.monotonic()
        with self.scheduler.acquire(priority, timeout=timeout_sec):
            _, profile = self.store.get_profile(subject_id)
            active_rules = self.store.list_learned_rules(subject_id, active_only=True)
            open_tracking = self.store.list_tracking_items(subject_id, status='open')
            alternates = expand_query_alternates(user_message)
            recalled = self.store.search_memory_rrf(
                subject_id=subject_id,
                query=user_message,
                alternates=alternates,
                as_of_date=local_date,
            )
            recent_history = self.store.recent_messages(subject_id, session_id, limit=8)

            allowed_ids = _resolve_allowed_ids(client_context.get('allowedExerciseIDs'))
            safe_recipe_ids = _resolve_safe_recipe_ids(client_context.get('safeCandidateRecipeIDs'))
            source_mode = 'local_tier1'
            run_status = 'completed'
            reply_text = ''
            proposed_cards: list[dict[str, Any]] = []
            summary_note: str | None = None

            elapsed = time.monotonic() - started_at
            remaining_timeout = timeout_sec - elapsed

            if self.provider.is_configured and remaining_timeout > 0.25:
                try:
                    llm_messages = assemble_cache_friendly_messages(
                        profile=profile,
                        learned_rules=active_rules,
                        retrieved_memory=recalled,
                        tracking_items=open_tracking,
                        recent_history=recent_history[:-1],
                        client_context=client_context,
                        scene=scene,
                        user_message=user_message,
                    )
                    schema = _agent_turn_json_schema()
                    resp = self.provider.complete_structured(
                        schema_name='personal_agent_turn',
                        json_schema=schema,
                        messages=llm_messages,
                        is_vision=False,
                        timeout=remaining_timeout,
                    )
                    parsed = resp.parsed
                    safe_reply, violated = sanitize_assistant_text(str(parsed.get('reply', '')))
                    reply_text = safe_reply
                    source_mode = 'cloud_personalized'
                    if violated:
                        run_status = 'degraded'
                    clean_ops, _ = validate_card_operations(parsed.get('operations'), allowed_ids)
                    clean_calendar_plans, _ = validate_calendar_plans(parsed.get('calendarPlans'), allowed_ids)
                    clean_meal_plans, _ = validate_meal_plans(parsed.get('mealPlans'), safe_recipe_ids)
                    raw_card_kind = str(parsed.get('cardKind', 'plan_diff')).strip()
                    if clean_meal_plans and (raw_card_kind in ('meal_plan', 'meal_swap') or (not clean_calendar_plans and not clean_ops)):
                        card_title, _ = sanitize_assistant_text(str(parsed.get('cardTitle', '待确认健康餐排餐')))
                        card_rationale, _ = sanitize_assistant_text(str(parsed.get('cardRationale', reply_text)))
                        proposed_cards.append(
                            self._persist_card(
                                subject_id=subject_id,
                                run_id=run_id,
                                idem=f'{idem}:card:0',
                                kind='meal_plan',
                                title=card_title[:60],
                                rationale=card_rationale[:240],
                                operations=[],
                                meal_plans=clean_meal_plans,
                                meal_swap=clean_meal_plans[0] if len(clean_meal_plans) == 1 else None,
                                action_label='确认写入排餐',
                                client_context=client_context,
                                source_mode='cloud_personalized',
                            )
                        )
                    elif clean_calendar_plans and (raw_card_kind == 'calendar_plan' or not clean_ops):
                        card_title, _ = sanitize_assistant_text(str(parsed.get('cardTitle', '待确认健康日历排期')))
                        card_rationale, _ = sanitize_assistant_text(str(parsed.get('cardRationale', reply_text)))
                        proposed_cards.append(
                            self._persist_card(
                                subject_id=subject_id,
                                run_id=run_id,
                                idem=f'{idem}:card:0',
                                kind='calendar_plan',
                                title=card_title[:60],
                                rationale=card_rationale[:240],
                                operations=[],
                                calendar_plans=clean_calendar_plans,
                                action_label='确认写入日历',
                                client_context=client_context,
                                source_mode='cloud_personalized',
                            )
                        )
                    elif clean_ops:
                        card_kind = raw_card_kind
                        if card_kind not in ('plan_diff', 'cart_edit', 'deload_suggestion'):
                            card_kind = 'plan_diff'
                        card_title, _ = sanitize_assistant_text(str(parsed.get('cardTitle', '待确认计划建议')))
                        card_rationale, _ = sanitize_assistant_text(str(parsed.get('cardRationale', reply_text)))
                        proposed_cards.append(
                            self._persist_card(
                                subject_id=subject_id,
                                run_id=run_id,
                                idem=f'{idem}:card:0',
                                kind=card_kind,
                                title=card_title[:60],
                                rationale=card_rationale[:240],
                                operations=clean_ops,
                                client_context=client_context,
                                source_mode='cloud_personalized',
                            )
                        )
                    raw_summary = str(parsed.get('memorySummary', '') or '').strip()
                    if raw_summary:
                        safe_sum, sum_violated = sanitize_assistant_text(raw_summary)
                        if not sum_violated:
                            summary_note = safe_sum[:200]
                except ProviderError:
                    run_status = 'degraded'

            if not reply_text:
                reply_text, fallback_ops, fallback_calendar, fallback_meals = _deterministic_agent_reply(
                    scene=scene,
                    user_message=user_message,
                    client_context=client_context,
                    recalled=recalled,
                    allowed_ids=allowed_ids,
                    safe_recipe_ids=safe_recipe_ids,
                    local_date=local_date,
                )
                source_mode = 'local_tier1'
                if fallback_meals:
                    proposed_cards.append(
                        self._persist_card(
                            subject_id=subject_id,
                            run_id=run_id,
                            idem=f'{idem}:card:fallback_meals',
                            kind='meal_plan',
                            title='今日安全健康餐排餐草案',
                            rationale='严格按你的过敏原偏好与训练目标筛出的高蛋白健康餐，确认后立即同步到一周排餐与采购单。',
                            operations=[],
                            meal_plans=fallback_meals,
                            meal_swap=fallback_meals[0] if len(fallback_meals) == 1 else None,
                            action_label='确认写入排餐',
                            client_context=client_context,
                            source_mode='local_tier1',
                        )
                    )
                elif fallback_calendar:
                    proposed_cards.append(
                        self._persist_card(
                            subject_id=subject_id,
                            run_id=run_id,
                            idem=f'{idem}:card:fallback_calendar',
                            kind='calendar_plan',
                            title='未来 7 天健康日历排期草案',
                            rationale='按你的训练频率、器械环境与近 48 小时恢复状态生成的日历安排，确认后立即同步到健康日历。',
                            operations=[],
                            calendar_plans=fallback_calendar,
                            action_label='确认写入日历',
                            client_context=client_context,
                            source_mode='local_tier1',
                        )
                    )
                elif fallback_ops:
                    proposed_cards.append(
                        self._persist_card(
                            subject_id=subject_id,
                            run_id=run_id,
                            idem=f'{idem}:card:fallback',
                            kind='plan_diff',
                            title='本机平衡训练草案',
                            rationale='根据你当前的器械与近期肌群负荷生成的待确认建议。',
                            operations=fallback_ops,
                            client_context=client_context,
                            source_mode='local_tier1',
                        )
                    )

            # 若请求中途被用户取消，不再覆盖终态
            current_run = self.store.get_run(subject_id, run_id)
            if current_run and current_run['status'] == 'canceled':
                return {
                    'run': current_run,
                    'sessionId': session_id,
                    'reply': '',
                    'sourceMode': source_mode,
                    'cards': [],
                    'replayed': False,
                }

            card_ids = [c['cardId'] for c in proposed_cards]
            assistant_msg = self.store.append_message(
                session_id=session_id,
                subject_id=subject_id,
                idempotency_key=f'assistant:{idem}',
                role='assistant',
                input_kind='text',
                scene=scene,
                content=reply_text,
                source_mode=source_mode,
                card_ids=card_ids,
            )

            if summary_note or scene in ('post_workout', 'weekly_review'):
                summary_text = summary_note or f'[{scene}] {user_message[:60]} -> {reply_text[:90]}'
                self.store.add_memory_summary(
                    subject_id=subject_id,
                    period_kind='weekly' if scene == 'weekly_review' else 'session',
                    local_date=local_date,
                    summary_text=summary_text,
                    source_refs=[f'msg:{assistant_msg["messageId"]}'],
                )

            final_run = self.store.update_run(
                subject_id,
                run_id,
                status=run_status,
                response_text=reply_text,
                source_mode=source_mode,
                card_ids=card_ids,
            )
            assert final_run is not None
            return {
                'run': final_run,
                'sessionId': session_id,
                'reply': reply_text,
                'sourceMode': source_mode,
                'cards': proposed_cards,
                'replayed': False,
            }

    def _persist_card(
        self,
        *,
        subject_id: str,
        run_id: str,
        idem: str,
        kind: str,
        title: str,
        rationale: str,
        operations: list[dict[str, Any]],
        client_context: dict[str, Any],
        source_mode: str,
        calendar_plans: list[dict[str, Any]] | None = None,
        meal_plans: list[dict[str, Any]] | None = None,
        meal_swap: dict[str, Any] | None = None,
        action_label: str | None = None,
    ) -> dict[str, Any]:
        expires_at = (datetime.now(timezone.utc) + timedelta(hours=24)).strftime('%Y-%m-%dT%H:%M:%SZ')
        default_label = (
            '确认写入日历'
            if kind == 'calendar_plan'
            else ('确认写入排餐' if kind in ('meal_plan', 'meal_swap') else '查看计划草案')
        )
        return self.store.save_card(
            subject_id,
            {
                'cardId': str(uuid.uuid4()),
                'runId': run_id,
                'kind': kind,
                'title': title,
                'rationale': rationale,
                'actionLabel': action_label or default_label,
                'sourceMode': source_mode,
                'operations': operations,
                'calendarPlans': calendar_plans or [],
                'mealPlans': meal_plans or [],
                'mealSwap': meal_swap,
                'expectedPlanRevision': client_context.get('weeklyPlanRevision'),
                'expectedCartRevision': client_context.get('cartRevision'),
                'expectedCalendarRevision': client_context.get('calendarScheduleRevision'),
                'idempotencyKey': idem,
                'status': 'pending',
                'expiresAt': expires_at,
            },
        )


def _require_subject(subject_id: str) -> str:
    clean = str(subject_id or '').strip()
    if not clean:
        raise AgentProblem(401, 'unauthorized', 'Unauthorized', '缺少有效鉴权主体标识')
    return clean[:64]


def _resolve_idempotency_key(raw: Any) -> str:
    clean = str(raw or '').strip()
    return clean[:96] if clean else f'idem_{uuid.uuid4().hex}'


def _resolve_allowed_ids(raw: Any) -> frozenset[str]:
    if isinstance(raw, list):
        parsed = {str(x).strip() for x in raw if str(x).strip()}
        if parsed:
            return frozenset(parsed) | CURATED_EXERCISE_IDS
    return CURATED_EXERCISE_IDS


def _resolve_safe_recipe_ids(raw: Any) -> frozenset[str] | None:
    if isinstance(raw, list):
        return frozenset(str(x).strip() for x in raw if str(x).strip())
    return None


def _agent_turn_json_schema() -> dict[str, Any]:
    return {
        'type': 'object',
        'properties': {
            'reply': {'type': 'string'},
            'cardKind': {'type': 'string'},
            'cardTitle': {'type': 'string'},
            'cardRationale': {'type': 'string'},
            'operations': {
                'type': 'array',
                'items': {
                    'type': 'object',
                    'properties': {
                        'op': {'type': 'string'},
                        'exerciseId': {'type': ['string', 'null']},
                        'targetSets': {'type': ['integer', 'null']},
                        'targetReps': {'type': ['integer', 'null']},
                        'weekday': {'type': ['integer', 'null']},
                        'reason': {'type': 'string'},
                    },
                    'required': ['op', 'exerciseId', 'targetSets', 'targetReps', 'weekday', 'reason'],
                    'additionalProperties': False,
                },
            },
            'calendarPlans': {
                'type': 'array',
                'items': {
                    'type': 'object',
                    'properties': {
                        'localDate': {'type': 'string'},
                        'title': {'type': 'string'},
                        'note': {'type': 'string'},
                        'isRestDay': {'type': 'boolean'},
                        'items': {
                            'type': 'array',
                            'items': {
                                'type': 'object',
                                'properties': {
                                    'exerciseId': {'type': 'string'},
                                    'targetSets': {'type': 'integer'},
                                    'targetReps': {'type': 'integer'},
                                },
                                'required': ['exerciseId', 'targetSets', 'targetReps'],
                                'additionalProperties': False,
                            },
                        },
                    },
                    'required': ['localDate', 'title', 'note', 'isRestDay', 'items'],
                    'additionalProperties': False,
                },
            },
            'mealPlans': {
                'type': 'array',
                'items': {
                    'type': 'object',
                    'properties': {
                        'localDate': {'type': 'string'},
                        'slot': {'type': 'string'},
                        'recipeId': {'type': 'string'},
                        'servings': {'type': 'number'},
                    },
                    'required': ['localDate', 'slot', 'recipeId', 'servings'],
                    'additionalProperties': False,
                },
            },
            'memorySummary': {'type': ['string', 'null']},
        },
        'required': ['reply', 'cardKind', 'cardTitle', 'cardRationale', 'operations', 'calendarPlans', 'mealPlans', 'memorySummary'],
        'additionalProperties': False,
    }


def _build_deterministic_calendar_week(
    *,
    local_date: str,
    client_context: dict[str, Any],
    allowed_ids: frozenset[str],
) -> list[dict[str, Any]]:
    try:
        start = datetime.strptime(local_date, '%Y-%m-%d')
    except ValueError:
        start = datetime.now(timezone.utc)

    raw_days = client_context.get('daysPerWeek')
    days_per_week = max(2, min(6, int(raw_days))) if isinstance(raw_days, int) else 3
    equip = str(client_context.get('equipmentEnvironment') or 'dumbbell_home').lower()
    bodyweight_only = equip in ('bodyweight_only', 'bodyweight')

    if bodyweight_only:
        templates = [
            ('下肢与核心训练', '徒手居家组合，注意节奏控制', [('bodyweight-squat', 3, 12), ('crunch', 3, 15)]),
            ('上肢推力训练', '保持核心收紧，循序渐进', [('push_up', 3, 10), ('jumping_jack', 3, 20)]),
            ('有氧与下肢激活', '轻冲击提升心肺耐力', [('high_knees', 3, 20), ('standing_calf_raise', 3, 15)]),
        ]
    else:
        templates = [
            ('胸肩力量训练', '墨驰按器械环境编排，先复合后孤立', [('dumbbell_bench_press', 3, 10), ('dumbbell_lateral_raise', 3, 12), ('push_up', 3, 10)]),
            ('背臂平衡训练', '强化背部拉类与手臂线条', [('single_arm_dumbbell_row', 3, 10), ('dumbbell_bicep_curl', 3, 12)]),
            ('下肢与核心训练', '下肢复合动作配合核心稳定', [('bodyweight-squat', 3, 12), ('standing_calf_raise', 3, 15), ('crunch', 3, 15)]),
        ]

    active_slots = {(7 * i) // days_per_week for i in range(days_per_week)}
    valid_ids = allowed_ids | CURATED_EXERCISE_IDS
    result: list[dict[str, Any]] = []
    template_idx = 0

    for offset in range(7):
        day_str = (start + timedelta(days=offset)).strftime('%Y-%m-%d')
        if offset not in active_slots:
            result.append(
                {
                    'localDate': day_str,
                    'title': '',
                    'note': '安排轻度拉伸或散步促进恢复',
                    'isRestDay': True,
                    'items': [],
                }
            )
            continue

        title, note, raw_items = templates[template_idx % len(templates)]
        template_idx += 1
        items = [
            {
                'exerciseId': eid,
                'targetSets': sets,
                'targetRepsMin': max(1, reps - 2),
                'targetRepsMax': reps,
            }
            for eid, sets, reps in raw_items
            if eid in valid_ids
        ]
        if not items:
            items = [{'exerciseId': 'bodyweight-squat', 'targetSets': 3, 'targetRepsMin': 10, 'targetRepsMax': 12}]
        result.append(
            {
                'localDate': day_str,
                'title': title,
                'note': note,
                'isRestDay': False,
                'items': items,
            }
        )
    return result


MUSCLE_ZONE_LABELS: dict[str, str] = {
    'mat_chest': '胸部',
    'mat_shoulders': '肩部',
    'mat_back': '背部',
    'mat_abs': '核心',
    'mat_legs': '腿部',
    'mat_arms': '手臂',
}

WEAK_ZONE_SUGGESTED_EXERCISE: dict[str, tuple[str, int, int, str]] = {
    'mat_legs': ('bodyweight-squat', 3, 12, '针对近阶段偏薄弱的腿部肌群补充复合下肢刺激'),
    'mat_back': ('single_arm_dumbbell_row', 3, 10, '针对偏薄弱的背部肌群补充单臂划船拉类动作'),
    'mat_chest': ('dumbbell_bench_press', 3, 10, '针对偏薄弱的胸部肌群补充推类力量刺激'),
    'mat_shoulders': ('dumbbell_lateral_raise', 3, 12, '针对偏薄弱的肩部肌群补充侧平举塑形'),
    'mat_arms': ('dumbbell_bicep_curl', 3, 12, '针对偏薄弱的手臂肌群补充弯举刺激'),
    'mat_abs': ('crunch', 3, 15, '针对偏薄弱的核心肌群补充卷腹控制练习'),
}


def _build_deterministic_meal_plan(
    *,
    local_date: str,
    goal: str,
    safe_recipe_ids: frozenset[str] | None,
) -> list[dict[str, Any]]:
    allowed = (
        safe_recipe_ids & frozenset(CURATED_RECIPE_CATALOG.keys())
        if safe_recipe_ids is not None
        else frozenset(CURATED_RECIPE_CATALOG.keys())
    )
    if not allowed:
        return []
    prefer_lower_kcal = goal in ('fat_loss', 'toning')
    result: list[dict[str, Any]] = []
    for slot in ('breakfast', 'lunch', 'dinner'):
        candidates = [
            (rid, meta)
            for rid, meta in CURATED_RECIPE_CATALOG.items()
            if rid in allowed and meta['slot'] == slot
        ]
        if not candidates:
            continue
        candidates.sort(
            key=lambda pair: (
                pair[1]['kcal'] if prefer_lower_kcal else -pair[1]['protein'],
                -pair[1]['protein'],
                pair[0],
            )
        )
        chosen_id = candidates[0][0]
        result.append(
            {
                'localDate': local_date,
                'slot': slot,
                'recipeId': chosen_id,
                'servings': 1.0,
            }
        )
    return result


WEEKDAY_TOKEN_MAP: dict[str, int] = {
    '一': 1, '1': 1,
    '二': 2, '2': 2,
    '三': 3, '3': 3,
    '四': 4, '4': 4,
    '五': 5, '5': 5,
    '六': 6, '6': 6,
    '日': 7, '天': 7, '7': 7,
}

WEEKDAY_NAMES_ZH: dict[int, str] = {
    1: '周一', 2: '周二', 3: '周三', 4: '周四', 5: '周五', 6: '周六', 7: '周日',
}

MUSCLE_FOCUS_SPECS: dict[str, tuple[str, list[tuple[str, int, int]]]] = {
    'chest': ('胸部训练', [('dumbbell_bench_press', 4, 10), ('push_up', 3, 12)]),
    'back': ('背部训练', [('single_arm_dumbbell_row', 4, 10)]),
    'legs': ('腿部训练', [('bodyweight-squat', 4, 12), ('standing_calf_raise', 3, 15)]),
    'shoulders': ('肩部训练', [('dumbbell_lateral_raise', 4, 12)]),
    'arms': ('手臂训练', [('dumbbell_bicep_curl', 4, 12)]),
    'abs': ('核心训练', [('crunch', 4, 15)]),
    'cardio': ('有氧燃脂', [('jumping_jack', 3, 25), ('high_knees', 3, 25)]),
    'chest_shoulders': ('胸肩训练', [('dumbbell_bench_press', 3, 10), ('dumbbell_lateral_raise', 3, 12), ('push_up', 3, 10)]),
    'back_arms': ('背臂训练', [('single_arm_dumbbell_row', 3, 10), ('dumbbell_bicep_curl', 3, 12)]),
}


def _detect_muscle_focus(clause: str) -> str | None:
    if any(k in clause for k in ('休息', '休', '恢复')):
        return 'rest'
    has_chest = '胸' in clause
    has_shoulder = '肩' in clause
    has_back = '背' in clause
    has_arm = any(k in clause for k in ('臂', '二头', '三头', '手臂'))
    has_leg = any(k in clause for k in ('腿', '下肢', '臀', '深蹲'))
    has_abs = any(k in clause for k in ('核心', '腹', '腰腹', '卷腹'))
    has_cardio = any(k in clause for k in ('有氧', '燃脂', '跑步', '跳绳', '全身'))

    if has_chest and has_shoulder:
        return 'chest_shoulders'
    if has_back and has_arm:
        return 'back_arms'
    if has_chest:
        return 'chest'
    if has_back:
        return 'back'
    if has_leg:
        return 'legs'
    if has_shoulder:
        return 'shoulders'
    if has_arm:
        return 'arms'
    if has_abs:
        return 'abs'
    if has_cardio:
        return 'cardio'
    return None


def _parse_weekday_muscle_schedule(text: str) -> dict[int, str]:
    """解析用户对话中的「星期几 → 对应肌群」映射（例如：周一练胸、周三练背、周五练腿）。"""
    matches = list(re.finditer(r'(?:星期|礼拜|周)([一二三四五六日天1-7])', text))
    if not matches:
        return {}
    result: dict[int, str] = {}
    for idx, m in enumerate(matches):
        wd = WEEKDAY_TOKEN_MAP.get(m.group(1))
        if not wd:
            continue
        start = m.end()
        end = matches[idx + 1].start() if idx + 1 < len(matches) else len(text)
        clause = text[start:end]
        focus = _detect_muscle_focus(clause)
        if focus:
            result[wd] = focus
    return result


def _build_weekday_muscle_calendar(
    *,
    local_date: str,
    weekday_map: dict[int, str],
    allowed_ids: frozenset[str],
) -> list[dict[str, Any]]:
    try:
        start = datetime.strptime(local_date, '%Y-%m-%d')
    except ValueError:
        start = datetime.now(timezone.utc)
    valid_ids = allowed_ids | CURATED_EXERCISE_IDS
    result: list[dict[str, Any]] = []
    # 覆盖未来 14 天（含本周剩余与下周），精准按公历星期几落入对应日期
    for offset in range(14):
        day_dt = start + timedelta(days=offset)
        wd = day_dt.isoweekday()
        if wd not in weekday_map:
            continue
        day_str = day_dt.strftime('%Y-%m-%d')
        focus = weekday_map[wd]
        if focus == 'rest':
            result.append(
                {
                    'localDate': day_str,
                    'title': '',
                    'note': f'{WEEKDAY_NAMES_ZH[wd]}安排休息恢复',
                    'isRestDay': True,
                    'items': [],
                }
            )
            continue
        title, raw_items = MUSCLE_FOCUS_SPECS[focus]
        items = [
            {
                'exerciseId': eid,
                'targetSets': sets,
                'targetRepsMin': max(1, reps - 2),
                'targetRepsMax': reps,
            }
            for eid, sets, reps in raw_items
            if eid in valid_ids
        ]
        result.append(
            {
                'localDate': day_str,
                'title': title,
                'note': f'按你设定的{WEEKDAY_NAMES_ZH[wd]}计划生成',
                'isRestDay': False,
                'items': items,
            }
        )
    return result


def _deterministic_agent_reply(
    *,
    scene: str,
    user_message: str,
    client_context: dict[str, Any],
    recalled: dict[str, list[dict[str, Any]]],
    allowed_ids: frozenset[str],
    safe_recipe_ids: frozenset[str] | None,
    local_date: str,
) -> tuple[str, list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]]]:
    lowered = user_message.lower()
    cart_ids = set(str(x) for x in (client_context.get('cartExerciseIDs') or []))
    high_load = client_context.get('highLoadZones48h') or []
    goal = str(client_context.get('goal') or 'maintain').lower()
    ops: list[dict[str, Any]] = []

    if any(k in lowered for k in ('平台期', '掉秤慢', '体重不动', '瘦不下来', '卡住', 'plateau')):
        plateau_status = str(client_context.get('plateauStatus') or 'insufficient_data').lower()
        cal_band = str(client_context.get('calorieBalanceBand') or 'unknown').lower()
        meals = _build_deterministic_meal_plan(
            local_date=local_date,
            goal='fat_loss',
            safe_recipe_ids=safe_recipe_ids,
        )
        if plateau_status == 'suspected_plateau':
            band_hint = (
                '近期摄入接近维持热量，建议先核对酱料与主食份量微调约 150–250 大卡缺口。'
                if cal_band in ('near_maintenance', 'surplus')
                else '当前已保持热量缺口，建议每天增加 2000 步日常步行并微调力量动作刺激。'
            )
            reply = f'结合你近两周脱敏体征趋势，确实存在疑似减脂平台期信号。{band_hint} 我也按你的安全食谱筛好了高蛋白低脂三餐，点击下方卡片可一键排餐。'
            return reply, [], [], meals
        if plateau_status == 'progressing':
            reply = '好消息：从近两周趋势看你其实正在稳步推进，还没进入真正平台期。继续保住高蛋白饮食和规律力量训练即可，无需激进节食。'
            return reply, [], [], meals
        if plateau_status == 'rebounding':
            reply = '近期体征均值有轻微波动回升，常见原因是外食高盐储水、隐形热量或睡眠不足。建议先连续记录 7 天清晰饮食与步数，我先为你准备了清爽高蛋白三餐草案。'
            return reply, [], [], meals
        reply = '目前近 28 天体征样本还不足以确认是否进入平台期（建议至少记录 4 天以上晨重或体脂）。先保持固定早晨记录并搭配高蛋白三餐，我已为你整理好今日安全健康餐草案。'
        return reply, [], [], meals

    if any(k in lowered for k in ('薄弱', '练得少', '短板', '肌群均衡', '哪块', 'undertrained', 'weak')):
        undertrained = [str(z) for z in (client_context.get('undertrainedZones') or []) if str(z) in MUSCLE_ZONE_LABELS]
        if undertrained:
            labels = '、'.join(MUSCLE_ZONE_LABELS[z] for z in undertrained[:3])
            for z in undertrained[:2]:
                eid, sets, reps, reason = WEAK_ZONE_SUGGESTED_EXERCISE[z]
                if eid in allowed_ids and eid not in cart_ids:
                    ops.append(
                        {
                            'op': 'add',
                            'exerciseId': eid,
                            'targetSets': sets,
                            'targetReps': reps,
                            'weekday': None,
                            'reason': reason,
                        }
                    )
            reply = f'从近 30 天肌群组数分布看，你的薄弱肌群主要是「{labels}」。我整理了一份针对性的补强草案，确认后可加入计划。'
            return reply, ops, [], []
        reply = '近 30 天各主要肌群训练分布整体比较均衡，或者累计有效组数尚在积累中。你可以继续保持推、拉、腿交替训练。'
        return reply, [], [], []

    if scene == 'nutrition' or any(k in lowered for k in ('健康餐', '减脂餐', '增肌餐', '排餐', '餐单', '吃什么', '饮食计划', '换菜', 'meal', 'diet', 'recipe')):
        meals = _build_deterministic_meal_plan(
            local_date=local_date,
            goal='fat_loss' if '减脂' in lowered else ('muscle_gain' if '增肌' in lowered else goal),
            safe_recipe_ids=safe_recipe_ids,
        )
        if meals:
            names = '、'.join(CURATED_RECIPE_CATALOG[m['recipeId']]['name'] for m in meals)
            reply = f'好，我已经避开你的排除过敏原，为你定制了今日高蛋白健康餐（{names}）。点击下方卡片确认后，会立即同步到一周排餐和采购清单。'
            return reply, [], [], meals
        reply = '当前饮食筛选条件较严格，暂无同时匹配的安全菜谱。可以在「饮食筛选」适当放宽用时或排除项后再让我排餐。'
        return reply, [], [], []

    weekday_schedule = _parse_weekday_muscle_schedule(user_message)
    if weekday_schedule:
        calendar_plans = _build_weekday_muscle_calendar(
            local_date=local_date,
            weekday_map=weekday_schedule,
            allowed_ids=allowed_ids,
        )
        if calendar_plans:
            summary_parts = [
                f'{WEEKDAY_NAMES_ZH[wd]}{"休息日" if focus == "rest" else MUSCLE_FOCUS_SPECS[focus][0]}'
                for wd, focus in sorted(weekday_schedule.items())
            ]
            reply = (
                f'好，我已识别你的按星期肌群计划（{"、".join(summary_parts)}），'
                '并按对应星期几排好健康日历草案。点击下方卡片确认后，会立即写入健康页日历。'
            )
            return reply, [], calendar_plans, []

    if any(k in lowered for k in ('日历', '排期', '排课', '一周计划', '本周计划', '下周计划', '生成一周', '安排这周', 'calendar', 'schedule')):
        calendar_plans = _build_deterministic_calendar_week(
            local_date=local_date,
            client_context=client_context,
            allowed_ids=allowed_ids,
        )
        train_days = sum(1 for d in calendar_plans if not d['isRestDay'])
        reply = f'好，我已经按每周 {train_days} 练的节奏为你排好未来 7 天的健康日历草案。点击下方卡片确认后，会立即写入并同步到你的健康日历。'
        return reply, [], calendar_plans, []

    if any(k in lowered for k in ('哑铃', '计划', '安排', '练什么', 'plan', '加练', '20分钟', '二十分钟')):
        if 'single_arm_dumbbell_row' not in cart_ids and 'single_arm_dumbbell_row' in allowed_ids:
            ops.append(
                {
                    'op': 'add',
                    'exerciseId': 'single_arm_dumbbell_row',
                    'targetSets': 3,
                    'targetReps': 10,
                    'weekday': None,
                    'reason': '加入单臂哑铃划船，平衡推拉肌群刺激',
                }
            )
        if 'bodyweight-squat' not in cart_ids and 'bodyweight-squat' in allowed_ids:
            ops.append(
                {
                    'op': 'add',
                    'exerciseId': 'bodyweight-squat',
                    'targetSets': 3,
                    'targetReps': 12,
                    'weekday': None,
                    'reason': '补充下肢复合动作，控制 20 分钟内高效完成',
                }
            )
        reply = '好，我按你手头的器械整理了一份精简计划草案。点击下方卡片确认后才会写入日程。'
        return reply, ops, [], []

    if scene == 'weekly_review':
        active_days = client_context.get('activeTrainingDaysLast7', 0)
        recall_hint = ''
        if recalled.get('summaries'):
            recall_hint = f' 结合你近期记录（{recalled["summaries"][0]["content"][:36]}），'
        reply = f'近 7 天你完成了 {active_days} 个有效训练日。{recall_hint}下周建议保持稳步节奏，高负荷部位留足 48 小时恢复。'
        return reply, [], [], []

    if high_load:
        reply = f'近 48 小时「{"、".join(high_load[:2])}」负荷偏高，今天建议以低冲击或交替部位为主，避免过度叠加。'
        return reply, [], [], []

    if recalled.get('summaries') or recalled.get('items'):
        hint = (recalled.get('summaries') or recalled.get('items'))[0]['content'][:40]
        reply = f'我记得你之前提过「{hint}」。今天想安排多久的训练？告诉我时长和器械，我帮你起草方案。'
        return reply, [], [], []

    return '收到！告诉我今天有多少时间和手头器械，我来帮你起草一份可一键确认的训练草案。', [], [], []


def _render_learned_rule_text(kind_key: str, feedback: str, time_window: str | None) -> str:
    if feedback == 'mute_this_kind':
        return f'对「{kind_key}」类主动提醒保持静音，不再主动打扰'
    if feedback == 'wrong_time':
        window = time_window or '非当前时段'
        return f'「{kind_key}」类提醒避开当前时段，改为在 {window} 跟进'
    if feedback == 'remind_sooner':
        return f'对「{kind_key}」类事项提前提醒，帮助尽早安排'
    return f'降低「{kind_key}」类低价值提醒频率'
