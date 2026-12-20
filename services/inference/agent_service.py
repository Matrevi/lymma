"""P4 云端 Personal Agent 核心编排引擎（多轮对话、记忆召回、决策卡、主动关怀与 Dreaming）。

核心工程机制（对齐 simplexai-labs/linger 与 Lymma 隐私红线）：
- 轻量分级优先级调度器：P0 实时对话 > P1 主动关怀 > P2 Dreaming / 异步周复盘；
- 文本交互采用有上限的超时预算，上游不可用或超时自动无缝降级为确定性教练建议；
- 零直接写库权：任何计划调整只输出带版本号与过期时间的结构化 DecisionCard；
- 支持 SSE 分阶段流式输出（retrieving_memory -> reasoning -> validating_card -> text_delta -> card_proposed -> completed/degraded）；
- 完整支持 Proactive 主动评估（同日去重、静默时段、不适熔断、每日至多 1 条）与 Dreaming 规则自进化（显式 1 次 / 隐式 2 次，上限 20 条）。
"""

from __future__ import annotations

import hashlib
from functools import wraps
import heapq
import itertools
import logging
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
    LOAD_COLORS,
    MUSCLE_ZONE_LABELS,
    asks_about_plateau,
    assemble_cache_friendly_messages,
    enforce_no_forbidden_privacy_keys,
    is_valid_local_date,
    muscle_load_context,
    plateau_context,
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
PLATEAU_TOOL = 'analyze_fat_loss_plateau'
CALENDAR_TOOL = 'read_training_calendar'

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


def serialized(method):
    """同一成员的请求与回执按顺序处理，不阻塞其他成员的 SQLite 访问。"""
    @wraps(method)
    def call(self, subject_id, *args, **kwargs):
        with self.member_lock(subject_id):
            return method(self, subject_id, *args, **kwargs)
    return call


class PersonalAgentService:
    """Lymma P4 Personal Agent 业务服务内核（零第三方依赖，可被单测直接驱动）。"""

    def __init__(
        self,
        store: AgentStore,
        provider: OpenAICompatibleProvider | None = None,
        daily_cap: int | None = None,
        max_concurrency: int = 4,
        default_timeout_seconds: float | None = None,
        paired: bool = False,
        online_timeout_seconds: float | None = None,
    ) -> None:
        self.paired = paired
        self.online_timeout_seconds = online_timeout_seconds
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
        self._locks = [threading.RLock() for _ in range(128)]
        self._active_threads: list[threading.Thread] = []

    @property
    def provider_status(self) -> str:
        return 'configured' if self.provider.is_configured else 'fallback'

    # ------------------------------------------------------------------
    # 1. 多轮对话与 SSE 编排 (/v1/agent/turns, /v1/agent/runs/{id})
    # ------------------------------------------------------------------

    def member_lock(self, subject_id: str):
        return self._locks[hash(subject_id) % len(self._locks)]

    @serialized
    def handle_turn(
        self,
        subject_id: str,
        payload: dict[str, Any],
        *,
        idempotency_key: str | None = None,
        device: str | None = None,
    ) -> dict[str, Any]:
        """同步或异步执行一轮 Personal Agent 对话，返回标准 JSON 载荷。"""
        enforce_no_forbidden_privacy_keys(payload)
        clean_subject = _require_subject(subject_id)
        idem = _resolve_idempotency_key(idempotency_key or payload.get('idempotencyKey'))

        # 幂等重放：相同 Idempotency-Key 直接返回已有 Run 结果，绝不重复写消息
        digest = hashlib.sha256(json.dumps(payload, sort_keys=True, ensure_ascii=False).encode()).hexdigest()
        if self.store.retired(clean_subject, idem):
            raise AgentProblem(409, 'retired', 'Conflict', '会话已清除')
        allowed = not self.paired or payload.get('allowExternalModel') is True
        if self.paired and not self.store.bind_origin(clean_subject, idem, device, allowed):
            raise AgentProblem(409, 'turn_origin', 'Conflict', '请求失效或来自其他设备')
        existing_run = self.store.get_run_by_idempotency(clean_subject, idem)
        if existing_run:
            if self.store.request_digest(clean_subject, idem) not in (None, digest):
                raise AgentProblem(409, 'turn_conflict', 'Conflict', '请为新问题使用新编号')
            cards = self.store.get_cards_by_ids(clean_subject, existing_run['cardIds'])
            if self.paired:
                cards = [c for c in cards if c['status'] == 'pending' and c['expiresAt'] > utc_now_iso()]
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
        limit = self.default_timeout_seconds
        if self.paired and allowed and time_budget_ms >= 10000 and self.online_timeout_seconds is not None:
            limit = min(self.online_timeout_seconds, 8.0)
        timeout_sec = max(0.3, min(limit, time_budget_ms / 1000.0))
        async_review = bool(payload.get('asyncReview', False)) or scene == 'weekly_review'

        with self.store.writing_turn():
            if self.store.retired(clean_subject, idem):
                raise AgentProblem(409, 'retired', 'Conflict', '已取消本轮')
            session_id = self.store.get_or_create_session(clean_subject, payload.get('sessionId'))
            self.store.append_message(
                session_id=session_id,
                subject_id=clean_subject,
                idempotency_key=f'user:{idem}',
                role='user',
                input_kind=input_kind,
                scene=scene,
                content=user_message[:1200],
            )
            priority = PRIORITY_BACKGROUND if async_review else PRIORITY_LIVE_TURN
            run = self.store.create_run(
                session_id=session_id,
                subject_id=clean_subject,
                idempotency_key=idem,
                scene=scene,
                status='queued' if async_review else 'running',
                priority=priority,
                request_digest=digest,
            )

        if not self.paired and async_review and payload.get('runInBackground', False):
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
            allowed=allowed,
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

    def get_run(self, subject_id: str, run_id: str, device=None) -> dict[str, Any]:
        clean_subject = _require_subject(subject_id)
        if self.paired and not self.store.owns_run(clean_subject, run_id, device):
            raise AgentProblem(404, 'run_not_found', 'Not Found', '未找到任务')
        run = self.store.get_run(clean_subject, run_id)
        if not run:
            raise AgentProblem(404, 'run_not_found', 'Run Not Found', f'未找到任务 {run_id}')
        cards = self.store.get_cards_by_ids(clean_subject, run['cardIds'])
        return {'run': run, 'cards': cards}

    def cancel_run(self, subject_id: str, run_id: str, device=None) -> dict[str, Any]:
        clean_subject = _require_subject(subject_id)
        if self.paired and not self.store.owns_run(clean_subject, run_id, device):
            raise AgentProblem(404, 'run_not_found', 'Not Found', '未找到任务')
        run = self.store.cancel_run(clean_subject, run_id)
        if not run:
            raise AgentProblem(404, 'run_not_found', 'Run Not Found', f'未找到任务 {run_id}')
        return {'run': run}

    # ------------------------------------------------------------------
    # 2. 类型化决策卡审批回执 (/v1/agent/cards/{card_id}/decide)
    # ------------------------------------------------------------------

    @serialized
    def decide_card(
        self,
        subject_id: str,
        card_id: str,
        payload: dict[str, Any],
        *,
        device: str | None = None,
        idempotency_key: str | None = None,
    ) -> dict[str, Any]:
        enforce_no_forbidden_privacy_keys(payload)
        clean_subject = _require_subject(subject_id)
        idem = _resolve_idempotency_key(idempotency_key or payload.get('idempotencyKey'))

        try:
            card_id = str(uuid.UUID(card_id))
        except ValueError:
            pass
        if self.paired:
            target = self.store.get_card(clean_subject, card_id)
            if not target or not self.store.owns_run(clean_subject, target['runId'], device):
                raise AgentProblem(404, 'card_not_found', 'Not Found', '未找到卡片')
        cached = self.store.get_card_decision_receipt(clean_subject, idem)
        if cached is not None:
            if (cached['cardId'] != card_id or cached['status'] != payload.get('decision')
                    or cached['feedbackSignal'] != payload.get('feedbackSignal', 'none')):
                raise AgentProblem(409, 'decision_conflict', 'Conflict', '回执编号已使用')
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
        if decision != 'applied' and card['status'] != 'pending':
            raise AgentProblem(409, 'card_not_pending', 'Conflict', '卡片已经处理')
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

    @serialized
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
        allowed: bool = True,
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
            recent_history = (self.store.authorized_history(subject_id) if self.paired
                              else self.store.recent_messages(subject_id, session_id, limit=8)[:-1])

            allowed_ids = _resolve_allowed_ids(client_context.get('allowedExerciseIDs'))
            safe_recipe_ids = _resolve_safe_recipe_ids(client_context.get('safeCandidateRecipeIDs'))
            source_mode = 'local_tier1'
            run_status = 'completed'
            reply_text = ''
            proposed_cards: list[dict[str, Any]] = []
            summary_note: str | None = None

            elapsed = time.monotonic() - started_at
            remaining_timeout = timeout_sec - elapsed

            nutrition = self.paired and (scene == 'nutrition' or _requests_meals(user_message))
            load = muscle_load_context(client_context) if not nutrition else {}
            plateau = asks_about_plateau(user_message)
            today = None if nutrition or plateau or _requests_meals(user_message) else _today_calendar_request(user_message)
            if today == 'advice' and 'todayCalendar' not in client_context and not load:
                # 旧客户端没有日历或训练度时沿用普通答疑，不推断当日状态。
                today = None
            if today in ('followup', 'schedule_previous'):
                # 本机只看紧邻一轮，不能从外发授权筛选过的历史跳过中间的问答。
                prior = self.store.recent_messages(subject_id, session_id, limit=3)[:-1]
                previous_intent = _today_calendar_request(prior[0]['content']) if len(prior) == 2 else None
                if previous_intent == 'advice' and self._can_schedule_today(subject_id, prior, local_date):
                    today = 'followup_draft' if today == 'followup' else 'draft'
                else:
                    today = 'check' if today == 'followup' or previous_intent else None
            training = None if nutrition or today else _training_request(user_message, recent_history)
            meal_request = _meal_request(user_message) if nutrition or (plateau and _requests_meals(user_message)) else None
            plateau_question = plateau and not training and not meal_request
            meal_date = _relative_date(user_message, local_date) if meal_request == 'daily' else None
            mode = 'auto'
            if self.paired or plateau_question:
                mode = 'meal' if meal_request else 'training' if training else 'answer'
                # 未投影候选和筛选后为空都不能放开到整个目录。
                safe_recipe_ids = (safe_recipe_ids or frozenset()).intersection(CURATED_RECIPE_CATALOG)
            finding = tool_trace = native_id = None
            today_plans = []
            if today:
                schedule = read_training_calendar(client_context)
                if schedule:
                    # 旧版手机按平台期结构解码所有回执。保留三个空字段，不填充虚构的分析结果。
                    tool_trace = dict(name=CALENDAR_TOOL, callId='calendar_' + uuid.uuid4().hex,
                                      invokedBy='server', localDate=schedule['localDate'], status=schedule['status'],
                                      plateauStatus='', calorieBalanceBand='', recommendation='')
                reply_text, today_plans = _today_calendar_reply(today, schedule, load, client_context)
            if plateau_question:
                if allowed and self.provider.is_configured and remaining_timeout > 0.8:
                    try:
                        native_id = self.provider.request_readonly_tool(
                            name=PLATEAU_TOOL, description='核对本次减脂趋势、样本覆盖和热量档位，给出调整建议，无参数。',
                            question=user_message, timeout=min(2.5, remaining_timeout * 0.35))
                    except ProviderError:
                        # 调用意图请求失败，仍由本机执行同一个工具。
                        pass
                inputs = {k: client_context[k] for k in PLATEAU_INPUTS if k in client_context}
                finding = analyze_fat_loss_plateau(inputs)
                tool_trace = dict(name=PLATEAU_TOOL, callId='analysis_' + uuid.uuid4().hex,
                                  invokedBy='model' if native_id else 'server',
                                  **{k: v for k, v in finding.items() if k != 'summary'})
                remaining_timeout = timeout_sec - (time.monotonic() - started_at)
            parsed = None
            if not today and allowed and self.provider.is_configured and remaining_timeout > 0.25:
                try:
                    context = client_context
                    if mode == 'meal':
                        context = dict(client_context, safeCandidateRecipeIDs=sorted(safe_recipe_ids or ()),
                                       mealDate=meal_date)
                    elif mode != 'auto':
                        context = dict(client_context, safeCandidateRecipeIDs=[])
                    llm_messages = assemble_cache_friendly_messages(
                        profile=profile,
                        learned_rules=active_rules,
                        retrieved_memory=recalled,
                        tracking_items=open_tracking,
                        recent_history=recent_history,
                        client_context=context,
                        scene=scene,
                        user_message=user_message,
                        response_mode=mode,
                        plateau_result=None if native_id else finding,
                    )
                    if native_id:
                        llm_messages.extend([
                            dict(role='assistant', content=None, tool_calls=[dict(id=native_id, type='function',
                                 function=dict(name=PLATEAU_TOOL, arguments='{}'))]),
                            dict(role='tool', tool_call_id=native_id, content=json.dumps(finding, ensure_ascii=False)),
                        ])
                    if mode == 'answer':
                        schema_name = 'personal_agent_reply'
                        schema = {'type': 'object', 'properties': {'reply': {'type': 'string'}},
                                  'required': ['reply'], 'additionalProperties': False}
                    elif mode == 'meal':
                        schema_name = 'personal_meal_turn'
                        schema = _agent_turn_json_schema(meal_only=True)
                    else:
                        schema_name = 'personal_training_turn' if mode == 'training' else 'personal_agent_turn'
                        schema = _agent_turn_json_schema(training_only=mode == 'training')
                    resp = self.provider.complete_structured(
                        schema_name=schema_name,
                        json_schema=schema,
                        messages=llm_messages,
                        is_vision=False,
                        timeout=remaining_timeout,
                    )
                    parsed = {'reply': resp.parsed.get('reply')} if mode == 'answer' else resp.parsed
                except ProviderError as exc:
                    reason = exc.code if exc.code in ('upstream_timeout', 'invalid_upstream_json') else 'upstream_error'
                    logging.getLogger('lymma.agent').info('fallback=%s', reason)
                    run_status = 'degraded'

            with self.store.writing_turn():
                if self.store.retired(subject_id, idem):
                    raise AgentProblem(409, 'retired', 'Conflict', '请求已取消或对话已清除')
                current_run = self.store.get_run(subject_id, run_id)
                if not current_run or current_run['status'] == 'canceled':
                    raise AgentProblem(409, 'retired', 'Conflict', '请求已取消或对话已清除')
                if allowed:
                    message = self.store.recent_messages(subject_id, session_id, limit=1)[0]
                    self.store.index_conversation_chunk(subject_id=subject_id, local_date=local_date,
                        source_ref=f'msg:{message["messageId"]}', content=user_message[:600])
                    self._sync_profile_from_context(subject_id, client_context)
                if today_plans:
                    item = today_plans[0]['items'][0]
                    movement = _CALENDAR_EXERCISES[item['exerciseId']]
                    proposed_cards.append(self._persist_card(
                        subject_id=subject_id, run_id=run_id, idem=f'{idem}:card:today',
                        kind='calendar_plan', title='今日训练草案',
                        rationale=f"{movement} {item['targetSets']} 组，每组 {item['targetRepsMax']} 次。",
                        operations=[], calendar_plans=today_plans, client_context=client_context,
                        source_mode=source_mode,
                    ))
                if parsed is not None:
                    if not isinstance(parsed.get('reply'), str) or not parsed['reply'].strip():
                        logging.getLogger('lymma.agent').info('fallback=missing_reply')
                        parsed = None
                        run_status = 'degraded'
                if parsed is not None:
                    safe_reply, violated = sanitize_assistant_text(str(parsed.get('reply', '')))
                    reply_text = safe_reply
                    source_mode = 'cloud_personalized'
                    if violated:
                        run_status = 'degraded'
                        if self.paired:
                            source_mode = 'local_tier1'
                            parsed = {}
                            allowed = False
                    clean_ops, _ = validate_card_operations(parsed.get('operations'), allowed_ids)
                    clean_calendar_plans, _ = validate_calendar_plans(parsed.get('calendarPlans'), allowed_ids)
                    clean_meal_plans, _ = validate_meal_plans(parsed.get('mealPlans'), safe_recipe_ids)
                    raw_card_kind = str(parsed.get('cardKind', 'none')).strip()
                    if finding and not violated:
                        if _unusable_analysis(reply_text) or _conflicts_with_plateau(reply_text, finding):
                            source_mode = 'local_tier1'
                            reply_text = finding['summary']
                            parsed = {}
                    elif load and not violated:
                        adjustment = None
                        calendar_ready = raw_card_kind == 'calendar_plan' and clean_calendar_plans
                        plan_ready = raw_card_kind in ('plan_diff', 'deload_suggestion') and clean_ops
                        explanation = ' '.join(str(parsed.get(k, '')) for k in ('reply', 'cardTitle', 'cardRationale'))
                        if training in ('calendar', 'context') and calendar_ready:
                            adjustment = _align_muscle_load(user_message, client_context, load, clean_calendar_plans,
                                                            [], local_date, explanation)
                        elif training in ('plan', 'context') and raw_card_kind == 'plan_diff' and clean_ops:
                            adjustment = _align_muscle_load(user_message, client_context, load, [], clean_ops,
                                                            local_date, explanation)
                        elif (not training and _asks_about_load(user_message)
                              and _unusable_load_text(reply_text, load)):
                            adjustment = _describe_load(user_message, load, client_context)
                        if adjustment:
                            source_mode = 'local_tier1'
                            reply_text = adjustment
                            parsed = dict(cardTitle='训练安排待确认', cardRationale=adjustment)
                        elif load['muscleLoadSource'] == 'reference':
                            parsed.pop('memorySummary', None)
                        if (not adjustment and _asks_about_load(user_message) and not _edits_training(user_message)
                                and not re.search(r'吗|[?？]|不适|疼|受伤|伤病', user_message)
                                and ((training == 'calendar' and not calendar_ready)
                                     or (training == 'plan' and not plan_ready))):
                            parsed = {}
                            raw_card_kind = 'none'
                            reply_text = ''
                            run_status = 'degraded'
                    if meal_date and not violated:
                        # 不能把一段文字、错日或缺餐的卡当成已完成的一日三餐。
                        clean_meal_plans = _complete_day(clean_meal_plans, meal_date)
                        if not clean_meal_plans or raw_card_kind != 'meal_plan':
                            clean_meal_plans = []
                            reply_text = ''
                            run_status = 'degraded'
                            parsed = {}
                    if clean_meal_plans and raw_card_kind in ('meal_plan', 'meal_swap') and not training:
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
                    elif clean_calendar_plans and raw_card_kind == 'calendar_plan' and training in ('calendar', 'context'):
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
                                source_mode=source_mode,
                            )
                        )
                    elif clean_ops and raw_card_kind in ('plan_diff', 'deload_suggestion') and training in ('plan', 'context'):
                        card_kind = raw_card_kind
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
                                source_mode=source_mode,
                            )
                        )
                    raw_summary = str(parsed.get('memorySummary', '') or '').strip()
                    if raw_summary:
                        safe_sum, sum_violated = sanitize_assistant_text(raw_summary)
                        if not sum_violated:
                            summary_note = safe_sum[:200]

                if not reply_text and finding:
                    reply_text = finding['summary']
                    source_mode = 'local_tier1'
                if not reply_text:
                    reply_text, fallback_ops, fallback_calendar, fallback_meals = _deterministic_agent_reply(
                        scene=scene,
                        user_message=user_message,
                        client_context=client_context,
                        training=training,
                        online_nutrition=nutrition and not plateau_question,
                        meal_date=meal_date,
                        allowed_ids=allowed_ids,
                        safe_recipe_ids=safe_recipe_ids,
                        local_date=local_date,
                    )
                    source_mode = 'local_tier1'
                    if load and (fallback_calendar or fallback_ops):
                        adjustment = _align_muscle_load(user_message, client_context, load, fallback_calendar, fallback_ops, local_date)
                        if adjustment:
                            reply_text = adjustment
                    if fallback_meals:
                        proposed_cards.append(
                            self._persist_card(
                                subject_id=subject_id,
                                run_id=run_id,
                                idem=f'{idem}:card:fallback_meals',
                                kind='meal_plan',
                                title=f'{meal_date} 三餐草案' if meal_date else '今日健康餐草案',
                                rationale='根据本机饮食筛选生成，确认后才写入一周排餐。',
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
                                title='健康日历排期草案' if load else '未来 7 天健康日历排期草案',
                                rationale=reply_text if load else '按你的训练频率、器械环境与近 48 小时恢复状态生成的日历安排，确认后立即同步到健康日历。',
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
                                rationale=reply_text if load else '根据你当前的器械与近期肌群负荷生成的待确认建议。',
                                operations=fallback_ops,
                                client_context=client_context,
                                source_mode='local_tier1',
                            )
                        )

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

                if allowed and (summary_note or scene in ('post_workout', 'weekly_review')):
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
                    tool_trace=tool_trace,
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

    def _can_schedule_today(self, subject_id: str, prior: list[dict[str, Any]], local_date: str) -> bool:
        if prior[0]['role'] != 'user' or prior[1]['role'] != 'assistant' or prior[1]['cardIds']:
            return False
        run = self.store.get_run_by_idempotency(subject_id, prior[0]['idempotencyKey'].removeprefix('user:'))
        if not run or run['status'] not in ('completed', 'degraded'):
            return False
        trace = run.get('toolTrace', {})
        # 缺少回执、跨日或上轮已有安排时，只重新查看，不补排。
        return trace.get('name') == CALENDAR_TOOL and trace.get('localDate') == local_date and trace.get('status') == 'empty'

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


def _agent_turn_json_schema(*, training_only: bool = False, meal_only: bool = False) -> dict[str, Any]:
    schema = {
        'type': 'object',
        'properties': {
            'reply': {'type': 'string'},
            'cardKind': {'type': 'string', 'enum': ['none', 'calendar_plan', 'plan_diff', 'deload_suggestion', 'meal_plan', 'meal_swap']},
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
    if meal_only:
        for key in ('operations', 'calendarPlans', 'memorySummary'):
            del schema['properties'][key]
            schema['required'].remove(key)
        schema['properties']['cardKind']['enum'] = ['none', 'meal_plan', 'meal_swap']
        slots = sorted({r['slot'] for r in CURATED_RECIPE_CATALOG.values()})
        schema['properties']['mealPlans']['items']['properties']['slot']['enum'] = slots
    elif training_only:
        del schema['properties']['mealPlans']
        schema['required'].remove('mealPlans')
        schema['properties']['cardKind']['enum'] = ['none', 'calendar_plan', 'plan_diff', 'deload_suggestion']
    return schema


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
    for slot in _MAIN_MEALS:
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


def _asks_about_load(text: str) -> bool:
    return _asks_about_weakness(text) or bool(re.search(
        r'训练度|训练负荷|肌群均衡|(?:肌群|肌肉|部位)(?:颜色|分布|负荷|训练量)', text))


def _asks_about_weakness(text: str) -> bool:
    return bool(re.search(r'薄弱|弱项|短板|补强|练得?(?:比较|相对|最|偏|太)?(?:少|不够|不足)'
                          r'|(?:肌群|部位|肌肉).{0,8}(?:较弱|最弱|偏弱|落后|欠缺|需要加强)'
                          r'|undertrained|weak\s*muscle', text, re.I))


def _unusable_analysis(text: str) -> bool:
    if re.search(r'参考(?:配色|色|数据|分布)|(?:示例|展示|演示|模拟)数据|仅(?:供参考|用于.{0,6}排序)|不代表(?:实际|真实)', text):
        return True
    return bool(re.search(r'没有.{0,10}(?:记录|数据)|(?:数据|记录).{0,4}(?:不足|缺失)|(?:无法|不能|没法).{0,6}(?:判断|分析|获取|评估)', text)
                and not re.search(r'\d+\s*[%％组次]', text))


def _unusable_load_text(text: str, load: dict[str, Any]) -> bool:
    if _unusable_analysis(text):
        return True
    return not load.get('muscleLoadSets') and load['muscleLoadSource'] == 'reference' and bool(
        re.search(r'(?:已(?:经)?练|完成了|练了).{0,8}[一二三四五六七八九十百\d]组', text))


def _edits_training(text: str) -> bool:
    return bool(re.search(r'调整|修改|更新|优化|删除|取消|减量|换掉|移除', text))


PLATEAU_WINDOWS = {'trackedBodyDaysLast28': 28, 'activeTrainingDaysLast14': 14, 'trackedIntakeDaysLast7': 7}
PLATEAU_INPUTS = ('plateauStatus', 'calorieBalanceBand', *PLATEAU_WINDOWS)


def analyze_fat_loss_plateau(context: dict[str, Any]) -> dict[str, Any]:
    """只读复核端侧趋势。未传天数兼容旧客户端，传入矛盾或无效样本时收紧结论。"""
    status, band = plateau_context(context)
    days = {key: context[key] for key, maximum in PLATEAU_WINDOWS.items()
            if type(context.get(key)) is int and 0 <= context[key] <= maximum}
    if 'trackedBodyDaysLast28' in context and days.get('trackedBodyDaysLast28', 0) < 4:
        status = 'insufficient_data'
    if status == 'suspected_plateau' and 'activeTrainingDaysLast14' in context:
        if 'activeTrainingDaysLast14' not in days:
            status = 'insufficient_data'
        elif days['activeTrainingDaysLast14'] < 3:
            status = 'rebounding'
    if 'trackedIntakeDaysLast7' in context and days.get('trackedIntakeDaysLast7', 0) < 2:
        band = 'unknown'

    if status == 'suspected_plateau':
        recommendation = {'deficit': 'review_recovery', 'unknown': 'track_intake'}.get(band, 'review_portions')
    else:
        recommendation = {'insufficient_data': 'track_trend', 'progressing': 'maintain_routine',
                          'rebounding': 'stabilize_routine'}[status]
    return dict(plateauStatus=status, calorieBalanceBand=band, recommendation=recommendation,
                summary=_describe_plateau(status, band), **days)


def _conflicts_with_plateau(text: str, finding: dict[str, Any]) -> bool:
    if finding['plateauStatus'] != 'suspected_plateau':
        return bool(re.search(r'(?<!没)(?<!未)(?<!无)(?<!没有)(?:进入了?|处于|出现了?)(?:减脂)?平台期|疑似平台期', text))
    return bool(re.search(r'没有(?:进入)?平台期|未进入平台期|已(?:经)?突破平台期|仍在稳步下降', text))


def _describe_plateau(status: str, band: str) -> str:
    if status == 'insufficient_data':
        return '先在固定时间记录两周晨重或体脂，再比较前后两周的均值，看看下降趋势有没有放缓。'
    trend = {
        'suspected_plateau': '近两周的减脂趋势趋平，可能进入了平台期。',
        'progressing': '近期趋势仍在下降，暂时没有明显的平台期迹象。',
        'rebounding': '近期趋势有些波动，先把每周的训练节奏稳定下来。',
    }[status]
    next_step = {
        'deficit': '近期摄入已低于目标，先保持现有节奏，把睡眠和日常活动也记下来。',
        'near_maintenance': '近期摄入接近目标，这周把饮料、加餐和烹调用油也记上，核对实际份量。',
        'surplus': '近期摄入略高于目标，先核对加餐、含糖饮料和酱料的份量。',
        'unknown': '这周固定时间记录晨重和三餐，把饮料和加餐也算上。',
    }[band]
    return trend + next_step + '一周后再比较两周均值，看趋势有没有变化。'


def _describe_load(text: str, load: dict[str, Any], context: dict[str, Any]) -> str:
    levels = load['muscleLoadLevels']
    percentages = load.get('muscleLoadPercentages', {})
    bands = dict(zip(LOAD_COLORS, ('轻量', '适中', '较高', '高')))

    def name(zone: str) -> str:
        value = f'{percentages[zone]}%' if zone in percentages else bands[levels[zone]]
        return f'{MUSCLE_ZONE_LABELS[zone]} {value}'

    if not _asks_about_weakness(text):
        ordered = sorted(levels, key=lambda z: (LOAD_COLORS.index(levels[z]), percentages.get(z, 101)))
        return '当前各部位训练度从低到高依次为' + '、'.join(map(name, ordered)) + '。'

    candidates = [z for z in load['muscleLoadPriority'] if z not in load['highLoadZones48h']
                  and levels[z] in ('green', 'yellow')]
    if not candidates:
        return '考虑到当前训练度、近期负荷和回避部位，今天先休息，不额外加练。'
    movements = {
        'mat_abs': '卷腹 2 组，每组 10 次',
        'mat_back': '单臂哑铃划船 2 组，每侧 10 次',
        'mat_arms': '哑铃弯举 2 组，每组 10 次',
        'mat_legs': '徒手深蹲 2 组，每组 10 次',
        'mat_shoulders': '哑铃侧平举 2 组，每组 10 次',
        'mat_chest': '俯卧撑 2 组，每组 8 次',
    }
    if context.get('equipmentEnvironment') in ('bodyweight', 'bodyweight_only'):
        movements.update(mat_back='俯卧 W 字抬臂 2 组，每组 8 次', mat_arms='窄距墙壁俯卧撑 2 组，每组 8 次',
                         mat_shoulders='靠墙滑臂 2 组，每组 10 次')
    targets = candidates[:3]
    result = '训练度较低的部位依次是' + '、'.join(map(name, targets)) + '。'
    for zone, step in zip(targets, ('先练', '下次补', '最后练')):
        result += f'{step}{MUSCLE_ZONE_LABELS[zone]}，做{movements[zone]}。'
    return result


_EXERCISE_ZONES = {
    exercise: zone for zone in MUSCLE_ZONE_LABELS
    for exercise, _, _ in MUSCLE_FOCUS_SPECS[zone[4:]][1]
}
_EXERCISE_ZONES.update(dumbbell_romanian_deadlift='mat_legs', dumbbell_shoulder_press='mat_shoulders',
                       plank='mat_abs', jumping_jack='mat_legs', high_knees='mat_legs', jump_rope='mat_legs')


def _training_date_text(text: str) -> str:
    """“今天在家只有哑铃”限定可用器械。排课日期以随后的训练委托为准。"""
    return re.sub(r'^我?今天[^，,。]{0,8}(?:只有|仅有|只能用|只带了)[^，,。]{0,6}'
                  r'(?:哑铃|杠铃|弹力带|器械)[，,。]', '', text)


def _fit_load_calendar(text: str, local_date: str, context: dict[str, Any],
                       days: list[dict[str, Any]], weekdays: dict[int, str]) -> bool:
    """补齐明确委托的整周，保留模型在目标周期内给出的有效日期和休息日。"""
    if not days or _edits_training(text) or not is_valid_local_date(local_date):
        return False
    start = datetime.fromisoformat(local_date)
    full_week = re.search(r'一周|七天|7天|下周(?![一二三四五六日天1-7])', text)
    if '下周' in text:
        start += timedelta(days=8-start.isoweekday())
    if full_week:
        dates = [(start + timedelta(days=i)).date().isoformat() for i in range(7)]
    elif weekdays:
        dates = [(start + timedelta(days=i)).date().isoformat() for i in range(7 if '下周' in text else 14)
                 if (start + timedelta(days=i)).isoweekday() in weekdays]
        if '下周' not in text and set(weekdays) <= {datetime.fromisoformat(d['localDate']).isoweekday() for d in days}:
            return False
    else:
        # 明确排进日历但未重复日期时保留“今天”。尾句另有指定日期时采用尾句。
        explicit = re.findall(r'\d{4}-\d{2}-\d{2}|今天|明天|后天', text)
        if len(explicit) > 1 and _training_date_text(text) != text:
            explicit = explicit[1:]
        if len(explicit) != 1:
            return False
        day = explicit[0]
        target = _relative_date(day, local_date) if day.endswith('天') else day if is_valid_local_date(day) else None
        if not target:
            return False
        dates = [target]

    by_date = {d['localDate']: d for d in days if d['localDate'] in dates}
    active = {i for i, dt in enumerate(dates) if dt in by_date and not by_date[dt]['isRestDay']}
    missing = {i for i, dt in enumerate(dates) if dt not in by_date}
    for i, dt in enumerate(dates):
        requested = weekdays.get(datetime.fromisoformat(dt).isoweekday())
        if requested == 'rest':
            active.discard(i)
            missing.discard(i)
        elif requested:
            active.add(i)
            missing.discard(i)
    if full_week:
        count = context.get('daysPerWeek')
        count = min(6, max(2, count)) if isinstance(count, int) else 3
        if not active and not missing and not re.search(r'整周休息|全部休息|只休息', text):
            active.update(i for i in ((7 * n) // count for n in range(count))
                          if weekdays.get(datetime.fromisoformat(dates[i]).isoweekday()) != 'rest')
        if len(active) == 7 and not re.search(r'每天|天天|不休息', text):
            for i in range(6, -1, -1):
                if datetime.fromisoformat(dates[i]).isoweekday() not in weekdays:
                    active.discard(i)
                    break
        while missing and len(active) < count:
            idx = max(sorted(missing), key=lambda i: min((abs(i-j) for j in active), default=0))
            active.add(idx)
            missing.remove(idx)
    elif not weekdays and not re.search('休息|恢复', text):
        active.add(0)
    result = []
    for i, dt in enumerate(dates):
        existing = by_date.get(dt)
        rest = i not in active
        if existing and existing['isRestDay'] == rest:
            result.append(existing)
        else:
            result.append(dict(localDate=dt, title='', note='', isRestDay=rest, items=[]))
    changed = days != result
    days[:] = result
    return changed


def _align_muscle_load(text: str, context: dict[str, Any], load: dict[str, Any],
                       days: list[dict[str, Any]], operations: list[dict[str, Any]],
                       local_date: str, explanation: str = '') -> str | None:
    """只调整已有的训练日或新增动作，不将咨询、删除、减量或休息日改成加练。"""
    if _edits_training(text):
        return None
    bodyweight = context.get('equipmentEnvironment') in ('bodyweight_only', 'bodyweight')
    avoid = set(load['avoidZones'])
    high = set(load['highLoadZones48h'])
    levels = load['muscleLoadLevels']
    muscle = r'(?:胸肩|背臂|胸|肩|背|腿|手臂|臂|核心|腰腹|腹|下肢|臀|二头|三头)(?:部|肌)?'
    for mention in re.findall(r'(?:避开|跳过|不练|别练|不做|避免)(?:训练|练)?(' + muscle + ')', text):
        avoid.update('mat_' + part for part in _detect_muscle_focus(mention).split('_'))
    # 状态描述和避开部位不等于点名加练。只认带主动动作的要求。
    direct = re.search(r'(?<![不别勿])(?:练|加强|补强|主攻|锻炼|安排)(' + muscle + r')(?!是|为|红|橙|过|了)', text)
    focus = _detect_muscle_focus(direct.group(1)) if direct else None
    weekdays = _parse_weekday_muscle_schedule(text)
    if not weekdays and re.search(r'(?:安排|练|跑)(?:一次)?(?:有氧|跑步|跳绳)', text):
        return None
    changed = _fit_load_calendar(text, local_date, context, days, weekdays)
    choices = {}
    for zone in MUSCLE_ZONE_LABELS:
        if zone in avoid:
            continue
        for exercise, sets, reps in MUSCLE_FOCUS_SPECS[zone[4:]][1]:
            if bodyweight and 'dumbbell' in exercise:
                continue
            choices[zone] = (exercise, min(sets, 3), reps)
            break
    order = [zone for zone in load['muscleLoadPriority'] if zone in choices]
    lower = [zone for zone in order if zone not in high and levels[zone] in ('green', 'yellow')]
    targets = lower or [zone for zone in order if zone not in high] or order
    reason = '按各部位当前的训练度安排。'
    changed |= _unusable_load_text(explanation, load)
    for day in days:
        if _unusable_load_text(day['note'], load) or _unusable_load_text(day['title'], load):
            day['title'] = '' if day['isRestDay'] else '训练'
            day['note'] = reason
            changed = True
    for op in operations:
        if _unusable_load_text(op['reason'], load):
            op['reason'] = reason
            changed = True
    conflict = '当前器械或回避部位与这些动作不匹配。请确认可训练的部位。'
    scheduled: list[str] = []

    def align(items: list[dict[str, Any]], requested: str | None, weekday: int | None = None,
              *, plan: bool = False) -> list[dict[str, Any]]:
        if requested in ('rest', 'cardio'):
            return items
        forced = ['mat_' + part for part in requested.split('_')] if requested else []
        if any(zone not in choices for zone in forced) or not (forced or targets):
            return []
        allowed = forced or targets
        keep = [item for item in items if _EXERCISE_ZONES.get(item['exerciseId']) in allowed
                and not (bodyweight and 'dumbbell' in item['exerciseId'])]
        priority = sorted(allowed, key=lambda zone: scheduled.count(zone))
        first = priority[0]
        for item in keep:
            zone = _EXERCISE_ZONES[item['exerciseId']]
            percentages = load.get('muscleLoadPercentages', {})
            if (not forced and scheduled.count(zone) == scheduled.count(first) and levels[zone] == levels[first]
                    and percentages.get(zone) == percentages.get(first)):
                first = zone
                break
        scheduled.append(first)
        leading = []
        for zone in forced or [first]:
            original = next((item for item in keep if _EXERCISE_ZONES[item['exerciseId']] == zone), None)
            if original:
                keep.remove(original)
                leading.append(original)
                continue
            exercise, sets, reps = choices[zone]
            if zone in high or levels.get(zone) in ('orange', 'red'):
                sets = min(sets, 2)
            if plan:
                leading.append(dict(op='add', exerciseId=exercise, targetSets=sets, targetReps=reps,
                                    weekday=weekday, reason=reason))
            else:
                leading.append(dict(exerciseId=exercise, targetSets=sets, targetRepsMin=max(1, reps-2), targetRepsMax=reps))
        limit = 6 - len(operations) + len(items) if plan else 8
        return (leading + keep)[:limit]

    for day in sorted(days, key=lambda item: item['localDate']):
        if day['isRestDay']:
            continue
        requested = weekdays.get(datetime.fromisoformat(day['localDate']).isoweekday()) if weekdays else focus
        updated = align(day['items'], requested)
        if not updated:
            days.clear()
            return conflict
        if updated != day['items']:
            changed = True
            zones = dict.fromkeys(_EXERCISE_ZONES[item['exerciseId']] for item in updated)
            day['title'] = '、'.join(MUSCLE_ZONE_LABELS[z] for z in zones) + '训练'
            day['note'] = reason
            day['items'] = updated
    for wd in dict.fromkeys(op.get('weekday') for op in operations if op['op'] == 'add'):
        indices = [i for i, op in enumerate(operations) if op['op'] == 'add' and op.get('weekday') == wd]
        original = [operations[i] for i in indices]
        updated = align(original, weekdays.get(wd) if weekdays else focus, wd, plan=True)
        if not updated:
            operations.clear()
            return conflict
        if updated != original:
            changed = True
            for i in reversed(indices):
                operations.pop(i)
            operations[indices[0]:indices[0]] = updated
    if changed and scheduled:
        return f'{reason}首个训练日先练{MUSCLE_ZONE_LABELS[scheduled[0]]}，确认后才会写入。'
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


_MAIN_MEALS = ('breakfast', 'lunch', 'dinner')
_THREE_MEALS = re.compile(r'[三3]餐|[三3]顿饭|早[、,，]?中[、,，]?晚|早(?:餐|饭).{0,6}[中午](?:餐|饭).{0,6}晚(?:餐|饭)')


def _requests_meals(text: str) -> bool:
    text = re.sub(r'\s+', '', text.lower())
    return bool(_THREE_MEALS.search(text)) or any(k in text for k in (
        '健康餐', '减脂餐', '增肌餐', '排餐', '餐单', '吃什么', '饮食计划', '换菜', '食谱', '菜谱',
        '早餐', '午餐', '晚餐', 'meal', 'diet', 'recipe'))


def _meal_request(text: str) -> str | None:
    """话题只用于分流。明确的单日委托才允许规则重建，其余排餐交给模型判断范围。"""
    text = re.sub(r'\s+', '', text.lower())
    if re.search(r'不要|不用|别(?:帮|给|排|制定|定制|安排|推荐)|不想|不需要|取消|先不|无需|只想问|先问|怎么|如何|为什么|为何'
                 r'|有什么|有啥|制定了|定制了|能否查看|没办法|触发不了|不能触发|无法触发|在哪里|什么原因'
                 r'|能不能吃|哪里|在哪|合理吗|合适吗|好吗|评价|分析|看看|解释|介绍|已经|制定过|是什么'
                 r"|don['’]?t|howto|why", text):
        return None
    if not re.search(r'制定|定制|安排|排餐|排个|排下|排一|排好|帮我排|写入|生成|设计|规划|搭配|配一|推荐'
                     r'|来一|来个|给我|帮我做|帮我列|我想要|我需要|换个|换菜|替换|mealplan|planmymeals', text):
        return None
    if re.search(r'周|星期|礼拜|[两二三四五六七八九2-9]天|\d{2,}天|每天|每日|多日|[月号]|\d{4}-\d{2}-\d{2}|换菜|替换|加餐|夜宵'
                 r'|只[要做排吃].{0,4}[早午晚]餐|今天.{0,6}明天|明天.{0,6}后天', text):
        return 'custom'
    if _THREE_MEALS.search(text) or ('健康餐' in text and '写入排餐' in text):
        return 'daily'
    return 'custom'


def _relative_date(text: str, local_date: str) -> str | None:
    if not is_valid_local_date(local_date):
        return None
    offset = 3 if '大后天' in text else 2 if '后天' in text else 1 if re.search('明天|明日', text) else 0
    date = datetime.strptime(local_date, '%Y-%m-%d') + timedelta(days=offset)
    return date.strftime('%Y-%m-%d') if date.year <= 2100 else None


def _complete_day(meals: list[dict[str, Any]], day: str) -> list[dict[str, Any]]:
    by_slot = {m['slot']: m for m in meals if m['localDate'] == day
               and CURATED_RECIPE_CATALOG[m['recipeId']]['slot'] == m['slot']}
    if len(meals) != 3 or set(by_slot) != set(_MAIN_MEALS):
        return []
    return [by_slot[slot] for slot in _MAIN_MEALS]


# 同步手机 ExerciseCatalog.all 的显示名。只从此表取文案，不复述用户的日历标题或私人备注。
_CALENDAR_EXERCISES = {
    'bodyweight-squat': '徒手深蹲', 'single_arm_dumbbell_row': '单臂哑铃划船',
    'dumbbell_lateral_raise': '哑铃侧平举', 'dumbbell_bench_press': '哑铃卧推',
    'dumbbell_bicep_curl': '哑铃弯举', 'plank': '平板支撑', 'dumbbell_squat': '哑铃深蹲',
    'dumbbell_romanian_deadlift': '哑铃罗马尼亚硬拉', 'dumbbell_overhead_tricep_extension': '站姿哑铃颈后臂屈伸',
    'jumping_jack': '开合跳', 'dumbbell_shoulder_press': '哑铃肩上推举', 'jump_rope': '跳绳',
    'outdoor_running': '跑步', 'burpee': '波比跳', 'crunch': '卷腹', 'push_up': '俯卧撑',
    'standing_calf_raise': '站姿提踵', 'high_knees': '高抬腿',
}


def read_training_calendar(context: dict[str, Any]) -> dict[str, Any] | None:
    """只读手机当地今天的排课。缺失、过期或相互矛盾的数据不能作为空白日的证据。"""
    day = context.get('localDate')
    raw = context.get('todayCalendar')
    if (not is_valid_local_date(day) or day.strip() != day or not isinstance(raw, dict)
            or raw.get('localDate') != day or raw.get('status') not in ('training', 'rest', 'empty')):
        return None
    ids = raw.get('exerciseIDs')
    if not isinstance(ids, list) or (raw['status'] != 'training' and ids):
        return None
    exercises = dict.fromkeys(eid for eid in ids[:8] if isinstance(eid, str) and eid in _CALENDAR_EXERCISES)
    return dict(localDate=day, status=raw['status'], exerciseIDs=list(exercises))


def _today_calendar_request(text: str) -> str | None:
    """识别当天训练建议、只读查看和补排。限制语音同音字的范围，避免把会面当成运动。"""
    text = re.sub(r'\s+', '', text)
    negative = r'(?:别|不要|不用|无需|不想|不许|先不|不必|不需要|不准|禁止|不(?=查|看|读|调))'
    if re.search(negative + r'.{0,6}(?:查|看|调|读|访问|参考).{0,8}日历'
                 r'|会议|客户|行程|系统日历|苹果日历|明天|明日|后天|昨天|昨日|这周|下周|本周|一周|星期|周[一二三四五六日天]'
                 r'|疼|痛|不适|受伤|伤病|日历.{0,4}(?:入口|在哪|哪里|打开)|(?:怎么|如何)(?:查看|打开|看).{0,6}日历', text):
        return None
    readonly = re.search(r'只(?:想|要|需|是)?(?:查|看|问|了解|知道|咨询|建议|给建议)'
                         r'|' + negative + r'.{0,10}(?:排|写|改|加|保存|生成)', text)
    if re.search(r'(?:怎么|为什么|为何|咋).{0,5}没(?:有)?.{0,5}(?:调|查|看|读|排|写).{0,8}日历', text):
        return 'check' if readonly else 'followup'
    write = re.search(r'(?:排|写|放|加|记|补|同步)(?:进|入|到|上|至).{0,8}日历', text)
    if write and re.search(r'怎么|为什么|为何|如何|是否|需要|能否|要不要|吗|已经|(?:写|排)进了', text):
        readonly = True
    if write and not readonly and re.search(r'刚才|上面|刚刚|这个|之前|照你说的', text):
        return 'schedule_previous'
    today = re.search(r'今天|今日|今晚', text)
    asks_focus = re.search(
        r'(?:练|锻炼)(?:点|些)?(?:什么|啥|哪(?:一?[个块]|些|里|儿)?)(?:部位|肌群|肌肉|动作|项目|好|合适|比较好|呢|呀|啊|吧|[，。！？,!?]|$)'
        r'|见(?:什么|哪[个块]?)(?:部位|肌群|肌肉)', text)
    if today and asks_focus:
        if readonly:
            return 'readonly'
        return 'draft' if write else 'advice'
    if write or _edits_training(text):
        return None
    if re.search(r'(?:看|查|调|读|参考).{0,8}日历', text):
        return 'check'
    if today and re.search(
        r'(?:看|查|读).{0,8}(?:训练|运动|健身)(?:安排|计划|课表)'
        r'|(?:日历|训练计划|训练安排|运动安排|课表|训练日|休息日?).{0,4}(?:什么|啥|吗|有没|呢|如何|哪些)'
        r'|(?:什么|哪些|啥|有没[有]?|有)(?:训练|运动|课)(?:吗|呢|[？?。]|$)'
        r'|^(?:我的?)?(?:今天|今日|今晚)的?(?:训练|运动|健身)?(?:日历|安排|计划|课表)[？?。]?$', text):
        return 'check'
    return None


def _today_calendar_reply(intent: str, schedule: dict[str, Any] | None, load: dict[str, Any],
                          context: dict[str, Any]) -> tuple[str, list[dict[str, Any]]]:
    if not schedule:
        status = '这次没读到 Lymma 今天的训练日历，暂时无法确认原安排。'
    elif schedule['status'] == 'rest':
        return 'Lymma 训练日历显示今天是休息日，按原计划休息就好。', []
    elif schedule['status'] == 'training':
        names = '、'.join(_CALENDAR_EXERCISES[eid] for eid in schedule['exerciseIDs'])
        if not names:
            return 'Lymma 训练日历显示今天已有训练，具体动作请在健康页的日历中查看。', []
        zones = dict.fromkeys(_EXERCISE_ZONES[eid] for eid in schedule['exerciseIDs'] if eid in _EXERCISE_ZONES)
        focus = '，主要练' + '、'.join(MUSCLE_ZONE_LABELS[z] for z in zones) if zones else ''
        return f'Lymma 训练日历显示今天安排了{names}{focus}。', []
    else:
        status = '我查了 Lymma 的训练日历，今天还没有安排。'
    if intent == 'check':
        return status, []
    if not load:
        return status + '目前没有可用的部位训练度。你上次练了哪些部位？', []

    bodyweight = context.get('equipmentEnvironment') in ('bodyweight', 'bodyweight_only')
    for zone in load['muscleLoadPriority']:
        if zone in load['highLoadZones48h'] or load['muscleLoadLevels'][zone] not in ('green', 'yellow'):
            continue
        exercise = next((eid for eid, _, _ in MUSCLE_FOCUS_SPECS[zone[4:]][1]
                         if not (bodyweight and 'dumbbell' in eid)), None)
        if not exercise:
            continue
        label = MUSCLE_ZONE_LABELS[zone]
        value = load.get('muscleLoadPercentages', {}).get(zone)
        level = f'为 {value}%' if value is not None else '相对较低'
        reply = f'{status}{label}训练度{level}，建议今天练{label}，做{_CALENDAR_EXERCISES[exercise]} 2 组，每组 10 次。'
        if intent not in ('draft', 'followup_draft') or not schedule:
            return reply, []
        revision = context.get('calendarScheduleRevision')
        if type(revision) is not int or revision < 0:
            return reply + '日历版本尚未同步，请刷新后再试。', []
        plans, _ = validate_calendar_plans([dict(
            localDate=schedule['localDate'], title=label + '训练', isRestDay=False,
            items=[dict(exerciseId=exercise, targetSets=2, targetReps=10)],
        )], CURATED_EXERCISE_IDS)
        if intent == 'followup_draft':
            return f'刚才我查了日历，还没写入。今天仍是空的，我把{label}训练整理成了草案，确认后就会加到今天。', plans
        return f'今天还没有安排。我拟了一份{label}训练草案，确认后就能写入日历。', plans
    return status + '结合当前训练度、近期负荷和可用器械，今天建议先休息。', []


def _training_request(text: str, history: list[dict[str, Any]]) -> str | None:
    """限制可提议的动作。话题、旧请求和单纯的星期描述均不能单独开启排表。"""
    text = re.sub(r'\s+', '', text.lower())
    if _requests_meals(text) or re.search(
        r'(?:不要|不用|不想|不需要|无需|别|取消|停止|不必|先不|不让).{0,12}(?:排|计划|日历|制定|生成|写|改)'
        r'|只(?:想|是|要|需)?(?:问|聊|了解|咨询|看看|分析|解释|建议|给建议)'
        r'|为什么|为何|怎么(?:总|又|老|查看|看|排|安排|调整|改)|如何|是否|合理吗|合适吗|怎么样|好不好|可行吗'
        r'|是什么|在哪|哪里|(?:帮我|给我|请|麻烦)(?:问|查|看|评价|评估|解释|总结|回顾|检查|介绍|解读)'
        r"|don['’]?t|donot|no(?:plan|schedule)|how(?:do|can|to)|why", text
    ):
        return None

    # 历史只用于理解本轮的动作指代。“这个安排不错”并未要求继续执行。
    weekday_plan = bool(_parse_weekday_muscle_schedule(text))
    refers_back = re.search(r'刚才|之前|上面|那个|这个|这样|这么|说的|照旧|排吧|scheduleit', text)
    if refers_back and not weekday_plan and re.search(r'(?<!安)排|写进|加入|添加|修改|生成|制定|schedule', text):
        if any(re.search(r'训练|日历|计划|练[胸背腿肩臂腹]|周[一二三四五六日天]|workout|training', m['content'], re.I)
               for m in history[-4:]):
            return 'context'
        return None

    # 只有明确的训练委托允许规则兜底。日期本身不能把普通行程识别为健身日历。
    workout = re.search(r'训练|练[胸背腿肩臂腹]|分化|动作|加练|补强|健身|workout|training', text)
    calendar = weekday_plan or re.search(r'日历|排表|排期|排课|周计划|训练表|课表|calendar', text)
    if not (workout or calendar or re.search(r'计划|plan', text)):
        return None
    if re.search(r'会议|旅行|行程|工作计划|学习计划', text) and not workout:
        return None
    dated = re.search(r'本周|这周|下周|一周|七天|7天|周[一二三四五六日天]|schedule|今天|明天|后天|\d{4}-\d{2}-\d{2}',
                      _training_date_text(text))
    verb = r'安排|排进|排到|排入|排上|写入|写进|加到|加入|放入|放进|生成|制定|定制|编排|设计|创建|优化|更新|调整|修改|添加|加练|规划|排个|排一|排下|排表|排课|(?:做|列|写|拟)(?:一|份)'
    requested = re.search(
        rf'^(?:{verb}|schedule|planmy|create|build|make|add)'
        r'|(?:按|根据)(?:我的)?(?:肌群)?训练度(?:来)?(?:安排|制定|生成|排一)'
        rf'|(?:帮我|给我|替我|请|麻烦|帮忙|想让你)(?:{verb}|排|拟)'
        r'|(?:帮我|请|给我).{1,24}(?:制定|生成|写入|排进|写进|加入|调整|修改|优化|排到)'
        r'|(?:排进|排到|写进|写入|加入)(?:我的|健康)?日历[吧。！!]*$', text)
    if requested:
        return 'calendar' if calendar or dated else 'plan'
    if _asks_about_load(text):
        return None
    # 较含蓄的请求让模型结合语义选择具体动作或 none，不交给规则猜测。
    if re.search(r'我想要|我需要|我想请|能否|可不可以|帮我|替我|给我|为我|请为|能给|能帮|想做一|想安排|来个|拟一|couldyou|canyou', text):
        if re.search(r'看看|分析|评价|检查|回顾|解释', text) and not re.search(verb, text.replace('安排', '')):
            return None
        return 'context'
    return None


def _deterministic_agent_reply(
    *,
    scene: str,
    user_message: str,
    client_context: dict[str, Any],
    training: str | None,
    online_nutrition: bool,
    meal_date: str | None,
    allowed_ids: frozenset[str],
    safe_recipe_ids: frozenset[str] | None,
    local_date: str,
) -> tuple[str, list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]]]:
    lowered = user_message.lower()
    goal = str(client_context.get('goal') or 'maintain').lower()
    ops: list[dict[str, Any]] = []
    load = muscle_load_context(client_context) if not online_nutrition else {}
    if load and not training and _asks_about_load(user_message):
        return _describe_load(user_message, load, client_context), [], [], []
    if training and load and _edits_training(user_message):
        return '暂时无法确认要修改的训练内容，原计划保持不变。', [], [], []

    if online_nutrition:
        if not meal_date:
            return '暂时无法完成这次饮食请求，请稍后再试。', [], [], []
        meals = _build_deterministic_meal_plan(
            local_date=meal_date, goal='fat_loss' if '减脂' in lowered else goal, safe_recipe_ids=safe_recipe_ids)
        if len(meals) != 3:
            return '当前饮食筛选下无法配齐早、午、晚三餐，请检查可用菜谱。', [], [], []
        names = '、'.join(CURATED_RECIPE_CATALOG[m['recipeId']]['name'] for m in meals)
        return f'{meal_date} 的三餐建议为{names}。确认后才会写入一周排餐。', [], [], meals

    if not load and any(k in lowered for k in ('薄弱', '练得少', '短板', '肌群均衡', '哪块', 'undertrained', 'weak')):
        undertrained = [str(z) for z in (client_context.get('undertrainedZones') or []) if str(z) in MUSCLE_ZONE_LABELS]
        if undertrained:
            labels = '、'.join(MUSCLE_ZONE_LABELS[z] for z in undertrained[:3])
            if training != 'plan':
                return f'从近 30 天肌群组数分布看，训练相对较少的是「{labels}」。', [], [], []
            for z in undertrained[:2]:
                eid, sets, reps, reason = WEAK_ZONE_SUGGESTED_EXERCISE[z]
                if eid in allowed_ids:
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

    if not training and (scene == 'nutrition' or _requests_meals(lowered)):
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

    weekday_schedule = _parse_weekday_muscle_schedule(user_message) if training == 'calendar' else {}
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

    if training == 'calendar':
        calendar_plans = _build_deterministic_calendar_week(
            local_date=local_date,
            client_context=client_context,
            allowed_ids=allowed_ids,
        )
        train_days = sum(1 for d in calendar_plans if not d['isRestDay'])
        reply = f'好，我已经按每周 {train_days} 练的节奏为你排好未来 7 天的健康日历草案。点击下方卡片确认后，会立即写入并同步到你的健康日历。'
        return reply, [], calendar_plans, []

    if training == 'plan':
        if client_context.get('equipmentEnvironment') != 'bodyweight' and 'single_arm_dumbbell_row' in allowed_ids:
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
        if 'bodyweight-squat' in allowed_ids:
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

    if training == 'context':
        return '我暂时无法确认你指的是哪项安排。可以再说一下日期和训练内容吗？', [], [], []

    if scene == 'weekly_review':
        active_days = client_context.get('activeTrainingDaysLast7')
        if isinstance(active_days, int):
            return f'近 7 天你完成了 {active_days} 个有效训练日。', [], [], []

    return '我暂时没能回答这个问题，请稍后再试。', [], [], []


def _render_learned_rule_text(kind_key: str, feedback: str, time_window: str | None) -> str:
    if feedback == 'mute_this_kind':
        return f'对「{kind_key}」类主动提醒保持静音，不再主动打扰'
    if feedback == 'wrong_time':
        window = time_window or '非当前时段'
        return f'「{kind_key}」类提醒避开当前时段，改为在 {window} 跟进'
    if feedback == 'remind_sooner':
        return f'对「{kind_key}」类事项提前提醒，帮助尽早安排'
    return f'降低「{kind_key}」类低价值提醒频率'
