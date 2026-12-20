"""P4 云端 Personal Agent 独立 SQLite WAL + FTS5 存储与零向量混合检索层。

借鉴 simplexai-labs/linger 的 Memory 架构：
- 零 Embedding、零向量库：使用 SQLite 内置 FTS5 + 中文字符级 Bigram + 英文词元；
- 支持多词同义扩展（alternates，最多 6 个）+ 时间近因加权（60 天线性衰减，不硬过滤历史）+ RRF (k=60) 融合；
- 所有表严格以服务端鉴权 subject_id 隔离，与 services/community 零共享；
- 仅在 LYMMA_AGENT_API=1 时实例化，确保默认 inference 运维基线不产生任何 SQLite 文件。
"""

from __future__ import annotations

import hashlib
import json
import re
import sqlite3
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

MAX_LEARNED_RULES = 20
RRF_K = 60.0

_CJK_RE = re.compile(r'[\u4e00-\u9fff]+')
_LATIN_RE = re.compile(r'[a-z0-9_+-]+')


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def tokenize_for_fts(text: str) -> str:
    """将中英文混合文本切分为英文词元 + 中文单字与字级 Bigram，供 SQLite FTS5 索引与检索。"""
    lowered = text.lower().strip()
    if not lowered:
        return ''
    tokens: list[str] = []
    seen: set[str] = set()

    def _add(tok: str) -> None:
        if tok and tok not in seen:
            seen.add(tok)
            tokens.append(tok)

    for word in _LATIN_RE.findall(lowered):
        _add(word)
    for segment in _CJK_RE.findall(lowered):
        if len(segment) == 1:
            _add(segment)
        else:
            for i in range(len(segment) - 1):
                _add(segment[i : i + 2])
            for ch in segment:
                _add(ch)
    return ' '.join(tokens)


def build_fts_match_query(query: str) -> str:
    """将用户输入安全转为 FTS5 OR 检索表达式，避免特殊标点触发 FTS5 语法错误。"""
    tokens = tokenize_for_fts(query).split()
    if not tokens:
        return ''
    escaped = ['"' + tok.replace('"', '') + '"' for tok in tokens[:24] if tok.replace('"', '')]
    return ' OR '.join(escaped)


def compute_proactive_source_key(subject_id: str, kind: str, content: str, local_date: str) -> str:
    """对齐 Linger proactive.SourceKey：按主体 + 类型 + 内容 + 本地日做 SHA-256 去重。"""
    raw = f'{subject_id}\x00{kind.strip()}\x00{content.strip()}\x00{local_date.strip()}'
    return hashlib.sha256(raw.encode('utf-8')).hexdigest()[:32]


def _days_between(older_ymd: str, newer_ymd: str) -> int:
    try:
        d1 = datetime.strptime(older_ymd[:10], '%Y-%m-%d')
        d2 = datetime.strptime(newer_ymd[:10], '%Y-%m-%d')
        return max(0, (d2 - d1).days)
    except ValueError:
        return 30


class AgentStore:
    """线程安全的 Personal Agent SQLite WAL + FTS5 持久化仓库。"""

    def __init__(self, db_path: str | Path) -> None:
        self.db_path = Path(db_path)
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(str(self.db_path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._init_schema()

    def close(self) -> None:
        with self._lock:
            self._conn.close()

    def is_healthy(self) -> bool:
        try:
            with self._lock:
                row = self._conn.execute('SELECT 1').fetchone()
                return row is not None and row[0] == 1
        except sqlite3.Error:
            return False

    def _init_schema(self) -> None:
        with self._lock:
            self._conn.execute('PRAGMA journal_mode=WAL')
            self._conn.execute('PRAGMA synchronous=NORMAL')
            self._conn.execute('PRAGMA foreign_keys=ON')
            self._conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS agent_profiles (
                    subject_id TEXT PRIMARY KEY,
                    revision INTEGER NOT NULL DEFAULT 1,
                    profile_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS agent_memory_summaries (
                    id TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    period_kind TEXT NOT NULL,
                    local_date TEXT NOT NULL,
                    summary_text TEXT NOT NULL,
                    source_refs_json TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_summaries_subject_date
                    ON agent_memory_summaries(subject_id, local_date DESC);

                CREATE TABLE IF NOT EXISTS memory_chunks_meta (
                    chunk_id TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    local_date TEXT NOT NULL,
                    source_ref TEXT NOT NULL,
                    content TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_chunks_subject_kind
                    ON memory_chunks_meta(subject_id, kind, local_date DESC);

                CREATE VIRTUAL TABLE IF NOT EXISTS memory_chunks_fts USING fts5(
                    chunk_id UNINDEXED,
                    subject_id UNINDEXED,
                    kind UNINDEXED,
                    tokens_bigram,
                    content
                );

                CREATE TABLE IF NOT EXISTS agent_sessions (
                    session_id TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_sessions_subject
                    ON agent_sessions(subject_id, updated_at DESC);

                CREATE TABLE IF NOT EXISTS agent_messages (
                    message_id TEXT PRIMARY KEY,
                    session_id TEXT NOT NULL,
                    subject_id TEXT NOT NULL,
                    idempotency_key TEXT NOT NULL,
                    role TEXT NOT NULL,
                    input_kind TEXT NOT NULL,
                    scene TEXT NOT NULL,
                    content TEXT NOT NULL,
                    source_mode TEXT,
                    card_ids_json TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    UNIQUE(subject_id, idempotency_key)
                );
                CREATE INDEX IF NOT EXISTS idx_messages_session_time
                    ON agent_messages(session_id, created_at ASC);

                CREATE TABLE IF NOT EXISTS agent_runs (
                    run_id TEXT PRIMARY KEY,
                    session_id TEXT NOT NULL,
                    subject_id TEXT NOT NULL,
                    idempotency_key TEXT NOT NULL,
                    scene TEXT NOT NULL,
                    status TEXT NOT NULL,
                    priority INTEGER NOT NULL DEFAULT 0,
                    response_text TEXT NOT NULL DEFAULT '',
                    source_mode TEXT NOT NULL DEFAULT 'local_tier1',
                    card_ids_json TEXT NOT NULL DEFAULT '[]',
                    error_code TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    UNIQUE(subject_id, idempotency_key)
                );

                CREATE TABLE IF NOT EXISTS history_versions (subject_id TEXT PRIMARY KEY, revision INTEGER);
                CREATE TABLE IF NOT EXISTS history_clears (
                    subject_id TEXT, idem TEXT, revision INTEGER, PRIMARY KEY(subject_id, idem));
                CREATE TABLE IF NOT EXISTS turn_origins (
                    subject_id TEXT, idem TEXT, device TEXT, allowed INTEGER, PRIMARY KEY(subject_id, idem));
                CREATE TABLE IF NOT EXISTS retired_turns (
                    subject_id TEXT, idem TEXT, PRIMARY KEY(subject_id, idem));
                CREATE TRIGGER IF NOT EXISTS history_changed AFTER UPDATE OF status ON agent_runs
                WHEN NEW.status IN ('completed','degraded') AND OLD.status != NEW.status
                BEGIN
                    INSERT INTO history_versions VALUES (NEW.subject_id,1)
                    ON CONFLICT(subject_id) DO UPDATE SET revision=revision+1;
                END;
                CREATE TABLE IF NOT EXISTS decision_cards (
                    card_id TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    run_id TEXT,
                    kind TEXT NOT NULL,
                    title TEXT NOT NULL,
                    rationale TEXT NOT NULL,
                    action_label TEXT NOT NULL,
                    payload_json TEXT NOT NULL,
                    expected_plan_revision INTEGER,
                    idempotency_key TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'pending',
                    feedback_signal TEXT NOT NULL DEFAULT 'none',
                    dreamed INTEGER NOT NULL DEFAULT 0,
                    expires_at TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    UNIQUE(subject_id, idempotency_key)
                );

                CREATE TABLE IF NOT EXISTS card_decision_receipts (
                    idempotency_key TEXT NOT NULL,
                    subject_id TEXT NOT NULL,
                    card_id TEXT NOT NULL,
                    response_json TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    PRIMARY KEY(subject_id, idempotency_key)
                );

                CREATE TABLE IF NOT EXISTS tracking_items (
                    item_id TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    content TEXT NOT NULL,
                    due_at TEXT,
                    revision INTEGER NOT NULL DEFAULT 1,
                    status TEXT NOT NULL DEFAULT 'open',
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_tracking_subject_status
                    ON tracking_items(subject_id, status);

                CREATE TABLE IF NOT EXISTS proactive_events (
                    source_key TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    local_date TEXT NOT NULL,
                    trigger_kind TEXT NOT NULL,
                    decision TEXT NOT NULL,
                    message_text TEXT,
                    card_id TEXT,
                    feedback_signal TEXT NOT NULL DEFAULT 'none',
                    dreamed INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_proactive_subject_date
                    ON proactive_events(subject_id, local_date);

                CREATE TABLE IF NOT EXISTS learned_rules (
                    rule_id TEXT PRIMARY KEY,
                    subject_id TEXT NOT NULL,
                    state TEXT NOT NULL,
                    kind_key TEXT NOT NULL,
                    rule_text TEXT NOT NULL,
                    seen_count INTEGER NOT NULL DEFAULT 1,
                    time_window TEXT,
                    updated_at TEXT NOT NULL,
                    UNIQUE(subject_id, kind_key)
                );
                CREATE INDEX IF NOT EXISTS idx_rules_subject_state
                    ON learned_rules(subject_id, state, updated_at DESC);
                """
            )
            if "request_digest" not in {r[1] for r in self._conn.execute("PRAGMA table_info(agent_runs)")}:
                self._conn.execute("ALTER TABLE agent_runs ADD COLUMN request_digest TEXT")
            if "tool_trace_json" not in {r[1] for r in self._conn.execute("PRAGMA table_info(agent_runs)")}:
                self._conn.execute("ALTER TABLE agent_runs ADD COLUMN tool_trace_json TEXT")
            primary = {r[1] for r in self._conn.execute("PRAGMA table_info(card_decision_receipts)") if r[5]}
            if primary == {"idempotency_key"}:
                self._conn.executescript("""
                    BEGIN IMMEDIATE;
                    ALTER TABLE card_decision_receipts RENAME TO previous_receipts;
                    CREATE TABLE card_decision_receipts (
                        idempotency_key TEXT NOT NULL, subject_id TEXT NOT NULL,
                        card_id TEXT NOT NULL, response_json TEXT NOT NULL, created_at TEXT NOT NULL,
                        PRIMARY KEY(subject_id, idempotency_key));
                    INSERT INTO card_decision_receipts SELECT * FROM previous_receipts;
                    DROP TABLE previous_receipts;
                    COMMIT;
                """)
            self._conn.commit()

    # ------------------------------------------------------------------
    # Sessions & Messages
    # ------------------------------------------------------------------

    def get_or_create_session(self, subject_id: str, session_id: str | None = None) -> str:
        now = utc_now_iso()
        with self._lock:
            if session_id:
                row = self._conn.execute(
                    'SELECT session_id FROM agent_sessions WHERE session_id = ? AND subject_id = ?',
                    (session_id, subject_id),
                ).fetchone()
                if row:
                    return str(row['session_id'])
            row = self._conn.execute(
                'SELECT session_id FROM agent_sessions WHERE subject_id = ? ORDER BY updated_at DESC LIMIT 1',
                (subject_id,),
            ).fetchone()
            if row and not session_id:
                return str(row['session_id'])
            sid = f'sess_{uuid.uuid4().hex[:16]}'
            self._conn.execute(
                'INSERT OR IGNORE INTO agent_sessions(session_id, subject_id, created_at, updated_at) VALUES (?, ?, ?, ?)',
                (sid, subject_id, now, now),
            )
            self._conn.commit()
            return sid

    def append_message(
        self,
        *,
        session_id: str,
        subject_id: str,
        idempotency_key: str,
        role: str,
        input_kind: str,
        scene: str,
        content: str,
        source_mode: str | None = None,
        card_ids: list[str] | None = None,
    ) -> dict[str, Any]:
        now = utc_now_iso()
        msg_id = f'msg_{uuid.uuid4().hex[:16]}'
        card_ids_json = json.dumps(card_ids or [], ensure_ascii=False)
        with self._lock:
            existing = self._conn.execute(
                'SELECT * FROM agent_messages WHERE subject_id = ? AND idempotency_key = ?',
                (subject_id, idempotency_key),
            ).fetchone()
            if existing:
                return _row_to_message(existing)
            self._conn.execute(
                """
                INSERT INTO agent_messages(
                    message_id, session_id, subject_id, idempotency_key,
                    role, input_kind, scene, content, source_mode, card_ids_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (msg_id, session_id, subject_id, idempotency_key, role, input_kind, scene, content, source_mode, card_ids_json, now),
            )
            self._conn.execute(
                'UPDATE agent_sessions SET updated_at = ? WHERE session_id = ?',
                (now, session_id),
            )
            self._conn.commit()
            row = self._conn.execute('SELECT * FROM agent_messages WHERE message_id = ?', (msg_id,)).fetchone()
            return _row_to_message(row)

    def recent_messages(self, subject_id: str, session_id: str, limit: int = 12) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                """
                SELECT * FROM agent_messages
                WHERE subject_id = ? AND session_id = ?
                ORDER BY created_at DESC, rowid DESC LIMIT ?
                """,
                (subject_id, session_id, max(1, min(limit, 50))),
            ).fetchall()
            return [_row_to_message(r) for r in reversed(rows)]

    # ------------------------------------------------------------------
    # Runs
    # ------------------------------------------------------------------

    def get_run_by_idempotency(self, subject_id: str, idempotency_key: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._conn.execute(
                'SELECT * FROM agent_runs WHERE subject_id = ? AND idempotency_key = ?',
                (subject_id, idempotency_key),
            ).fetchone()
            return _row_to_run(row) if row else None

    def request_digest(self, subject_id: str, key: str) -> str | None:
        with self._lock:
            row = self._conn.execute(
                "SELECT request_digest FROM agent_runs WHERE subject_id=? AND idempotency_key=?",
                (subject_id, key)).fetchone()
            return row[0] if row else None

    def get_run(self, subject_id: str, run_id: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._conn.execute(
                'SELECT * FROM agent_runs WHERE subject_id = ? AND run_id = ?',
                (subject_id, run_id),
            ).fetchone()
            return _row_to_run(row) if row else None

    def create_run(
        self,
        *,
        session_id: str,
        subject_id: str,
        idempotency_key: str,
        scene: str,
        status: str = 'running',
        priority: int = 0,
        request_digest: str | None = None,
    ) -> dict[str, Any]:
        now = utc_now_iso()
        run_id = f'run_{uuid.uuid4().hex[:16]}'
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO agent_runs(
                    run_id, session_id, subject_id, idempotency_key,
                    scene, status, priority, created_at, updated_at, request_digest
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (run_id, session_id, subject_id, idempotency_key, scene, status, priority, now, now, request_digest),
            )
            self._conn.commit()
            return self.get_run(subject_id, run_id)  # type: ignore[return-value]

    def update_run(
        self,
        subject_id: str,
        run_id: str,
        *,
        status: str,
        response_text: str | None = None,
        source_mode: str | None = None,
        card_ids: list[str] | None = None,
        error_code: str | None = None,
        tool_trace: dict[str, Any] | None = None,
    ) -> dict[str, Any] | None:
        now = utc_now_iso()
        with self._lock:
            current = self.get_run(subject_id, run_id)
            if not current:
                return None
            self._conn.execute(
                """
                UPDATE agent_runs
                SET status = ?, response_text = ?, source_mode = ?,
                    card_ids_json = ?, error_code = ?, updated_at = ?,
                    tool_trace_json = COALESCE(?, tool_trace_json)
                WHERE subject_id = ? AND run_id = ?
                """,
                (
                    status,
                    response_text if response_text is not None else current['responseText'],
                    source_mode if source_mode is not None else current['sourceMode'],
                    json.dumps(card_ids if card_ids is not None else current['cardIds'], ensure_ascii=False),
                    error_code if error_code is not None else current['errorCode'],
                    now,
                    json.dumps(tool_trace) if tool_trace else None,
                    subject_id,
                    run_id,
                ),
            )
            self._conn.commit()
            return self.get_run(subject_id, run_id)

    def cancel_run(self, subject_id: str, run_id: str) -> dict[str, Any] | None:
        now = utc_now_iso()
        with self._lock:
            run = self.get_run(subject_id, run_id)
            if not run:
                return None
            self._conn.execute(
                'UPDATE agent_runs SET status = ?, updated_at = ? WHERE subject_id = ? AND run_id = ?',
                ('canceled', now, subject_id, run_id),
            )
            # 对齐 Linger typedcard: 用户取消 Run 后将关联待决卡标记过期，禁止后续批准
            self._conn.execute(
                """
                UPDATE decision_cards
                SET status = 'expired', updated_at = ?
                WHERE subject_id = ? AND run_id = ? AND status = 'pending'
                """,
                (now, subject_id, run_id),
            )
            self._conn.commit()
            return self.get_run(subject_id, run_id)

    # ------------------------------------------------------------------
    # Decision Cards
    # ------------------------------------------------------------------

    def save_card(self, subject_id: str, card: dict[str, Any]) -> dict[str, Any]:
        now = utc_now_iso()
        card_id = str(card.get('cardId') or uuid.uuid4())
        idempotency_key = str(card.get('idempotencyKey') or f'card:{card_id}')
        payload_json = json.dumps(
            {
                'operations': card.get('operations', []),
                'calendarPlans': card.get('calendarPlans', []),
                'expectedCalendarRevision': card.get('expectedCalendarRevision'),
                'mealPlans': card.get('mealPlans', []),
                'mealSwap': card.get('mealSwap'),
                'sourceMode': card.get('sourceMode', 'local_tier1'),
            },
            ensure_ascii=False,
        )
        with self._lock:
            existing = self._conn.execute(
                'SELECT * FROM decision_cards WHERE subject_id = ? AND idempotency_key = ?',
                (subject_id, idempotency_key),
            ).fetchone()
            if existing:
                return _row_to_card(existing)
            self._conn.execute(
                """
                INSERT INTO decision_cards(
                    card_id, subject_id, run_id, kind, title, rationale, action_label,
                    payload_json, expected_plan_revision,
                    idempotency_key, status, feedback_signal, expires_at, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    card_id,
                    subject_id,
                    card.get('runId'),
                    str(card.get('kind', 'plan_diff')),
                    str(card.get('title', '训练建议草案')),
                    str(card.get('rationale', '')),
                    str(card.get('actionLabel', '查看并确认')),
                    payload_json,
                    card.get('expectedPlanRevision'),
                    idempotency_key,
                    str(card.get('status', 'pending')),
                    'none',
                    card.get('expiresAt'),
                    now,
                    now,
                ),
            )
            self._conn.commit()
            row = self._conn.execute('SELECT * FROM decision_cards WHERE card_id = ?', (card_id,)).fetchone()
            return _row_to_card(row)

    def get_card(self, subject_id: str, card_id: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._conn.execute(
                "SELECT * FROM decision_cards WHERE subject_id = ? AND card_id = ? AND kind != 'cart_edit'",
                (subject_id, card_id),
            ).fetchone()
            return _row_to_card(row) if row else None

    def get_cards_by_ids(self, subject_id: str, card_ids: list[str]) -> list[dict[str, Any]]:
        if not card_ids:
            return []
        result: list[dict[str, Any]] = []
        for cid in card_ids:
            card = self.get_card(subject_id, cid)
            if card:
                result.append(card)
        return result

    def get_card_decision_receipt(self, subject_id: str, idempotency_key: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._conn.execute(
                'SELECT response_json FROM card_decision_receipts WHERE subject_id = ? AND idempotency_key = ?',
                (subject_id, idempotency_key),
            ).fetchone()
            if not row:
                return None
            return json.loads(row['response_json'])

    def record_card_decision(
        self,
        *,
        subject_id: str,
        card_id: str,
        decision: str,
        feedback_signal: str,
        idempotency_key: str,
    ) -> dict[str, Any]:
        now = utc_now_iso()
        with self._lock:
            self._conn.execute(
                """
                UPDATE decision_cards
                SET status = ?, feedback_signal = ?, dreamed = 0, updated_at = ?
                WHERE subject_id = ? AND card_id = ?
                """,
                (decision, feedback_signal, now, subject_id, card_id),
            )
            updated = self.get_card(subject_id, card_id)
            assert updated is not None
            response = {
                'cardId': card_id,
                'status': updated['status'],
                'feedbackSignal': feedback_signal,
                'updatedAt': now,
            }
            self._conn.execute(
                """
                INSERT OR REPLACE INTO card_decision_receipts(
                    idempotency_key, subject_id, card_id, response_json, created_at
                ) VALUES (?, ?, ?, ?, ?)
                """,
                (idempotency_key, subject_id, card_id, json.dumps(response, ensure_ascii=False), now),
            )
            self._conn.commit()
            return response

    # ------------------------------------------------------------------
    # Hierarchical Memory (Profile, Summaries, FTS5 Bigram + RRF)
    # ------------------------------------------------------------------

    def get_profile(self, subject_id: str) -> tuple[int, dict[str, str]]:
        with self._lock:
            row = self._conn.execute(
                'SELECT revision, profile_json FROM agent_profiles WHERE subject_id = ?',
                (subject_id,),
            ).fetchone()
            if not row:
                return 0, {}
            return int(row['revision']), json.loads(row['profile_json'])

    def upsert_profile(
        self,
        subject_id: str,
        profile_patch: dict[str, str],
        expected_revision: int | None = None,
    ) -> tuple[int, dict[str, str]] | None:
        """带可选乐观锁更新脱敏画像；版本冲突返回 None。"""
        now = utc_now_iso()
        with self._lock:
            current_rev, current_data = self.get_profile(subject_id)
            if expected_revision is not None and current_rev != expected_revision:
                return None
            merged = dict(current_data)
            for k, v in profile_patch.items():
                clean_k = str(k).strip()[:48]
                clean_v = str(v).strip()[:160]
                if clean_k and clean_v:
                    merged[clean_k] = clean_v
            next_rev = current_rev + 1
            self._conn.execute(
                """
                INSERT INTO agent_profiles(subject_id, revision, profile_json, updated_at)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(subject_id) DO UPDATE SET
                    revision = excluded.revision,
                    profile_json = excluded.profile_json,
                    updated_at = excluded.updated_at
                """,
                (subject_id, next_rev, json.dumps(merged, ensure_ascii=False), now),
            )
            self._conn.commit()
            return next_rev, merged

    def add_memory_summary(
        self,
        *,
        subject_id: str,
        period_kind: str,
        local_date: str,
        summary_text: str,
        source_refs: list[str],
    ) -> dict[str, Any]:
        now = utc_now_iso()
        digest = hashlib.sha256(f'{subject_id}|{period_kind}|{local_date}|{summary_text}'.encode('utf-8')).hexdigest()[:32]
        with self._lock:
            existing = self._conn.execute(
                'SELECT * FROM agent_memory_summaries WHERE subject_id = ? AND sha256 = ?',
                (subject_id, digest),
            ).fetchone()
            if existing:
                return _row_to_summary(existing)
            summary_id = f'sum_{uuid.uuid4().hex[:16]}'
            self._conn.execute(
                """
                INSERT INTO agent_memory_summaries(
                    id, subject_id, period_kind, local_date, summary_text, source_refs_json, sha256, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    summary_id,
                    subject_id,
                    period_kind,
                    local_date,
                    summary_text,
                    json.dumps(source_refs, ensure_ascii=False),
                    digest,
                    now,
                ),
            )
            self._index_chunk_locked(
                chunk_id=summary_id,
                subject_id=subject_id,
                kind='summary',
                local_date=local_date,
                source_ref=source_refs[0] if source_refs else f'summary:{summary_id}',
                content=summary_text,
                created_at=now,
            )
            self._conn.commit()
            row = self._conn.execute('SELECT * FROM agent_memory_summaries WHERE id = ?', (summary_id,)).fetchone()
            return _row_to_summary(row)

    def index_conversation_chunk(
        self,
        *,
        subject_id: str,
        local_date: str,
        source_ref: str,
        content: str,
    ) -> str:
        now = utc_now_iso()
        chunk_id = f'chk_{uuid.uuid4().hex[:16]}'
        with self._lock:
            self._index_chunk_locked(
                chunk_id=chunk_id,
                subject_id=subject_id,
                kind='conversation',
                local_date=local_date,
                source_ref=source_ref,
                content=content,
                created_at=now,
            )
            self._conn.commit()
        return chunk_id

    def _index_chunk_locked(
        self,
        *,
        chunk_id: str,
        subject_id: str,
        kind: str,
        local_date: str,
        source_ref: str,
        content: str,
        created_at: str,
    ) -> None:
        tokens = tokenize_for_fts(content)
        self._conn.execute(
            """
            INSERT OR REPLACE INTO memory_chunks_meta(
                chunk_id, subject_id, kind, local_date, source_ref, content, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            (chunk_id, subject_id, kind, local_date, source_ref, content, created_at),
        )
        self._conn.execute('DELETE FROM memory_chunks_fts WHERE chunk_id = ?', (chunk_id,))
        self._conn.execute(
            """
            INSERT INTO memory_chunks_fts(chunk_id, subject_id, kind, tokens_bigram, content)
            VALUES (?, ?, ?, ?, ?)
            """,
            (chunk_id, subject_id, kind, tokens, content),
        )

    def search_memory_rrf(
        self,
        *,
        subject_id: str,
        query: str,
        alternates: list[str] | None = None,
        as_of_date: str | None = None,
        max_summaries: int = 5,
        max_items: int = 8,
    ) -> dict[str, list[dict[str, Any]]]:
        """零 Embedding 混合检索：FTS5(Bigram+词元) + 多词 alternates + 60 天近因加权 + RRF(k=60)。"""
        queries = [q.strip() for q in [query, *(alternates or [])][:7] if q and q.strip()]
        if not queries:
            return {'summaries': [], 'items': []}
        ref_date = as_of_date or datetime.now(timezone.utc).strftime('%Y-%m-%d')

        def _search_channel(kind: str, limit: int) -> list[dict[str, Any]]:
            rrf_scores: dict[str, float] = {}
            meta_cache: dict[str, dict[str, Any]] = {}
            with self._lock:
                for q in queries:
                    fts_expr = build_fts_match_query(q)
                    if not fts_expr:
                        continue
                    try:
                        rows = self._conn.execute(
                            """
                            SELECT m.chunk_id, m.kind, m.local_date, m.source_ref, m.content,
                                   bm25(memory_chunks_fts) AS rank_score
                            FROM memory_chunks_fts f
                            JOIN memory_chunks_meta m ON m.chunk_id = f.chunk_id
                            WHERE f.subject_id = ? AND f.kind = ? AND memory_chunks_fts MATCH ?
                            ORDER BY rank_score ASC
                            LIMIT 30
                            """,
                            (subject_id, kind, fts_expr),
                        ).fetchall()
                    except sqlite3.OperationalError:
                        continue

                    for rank_idx, row in enumerate(rows, start=1):
                        cid = str(row['chunk_id'])
                        age_days = _days_between(str(row['local_date']), ref_date)
                        # 60 天线性近因增益（最低 0.65，只加权排序绝不硬过滤旧记忆）
                        recency_weight = max(0.65, 1.0 - min(60, age_days) / 60.0 * 0.35)
                        rrf_scores[cid] = rrf_scores.get(cid, 0.0) + (1.0 / (RRF_K + rank_idx)) * recency_weight
                        if cid not in meta_cache:
                            meta_cache[cid] = {
                                'chunkId': cid,
                                'kind': str(row['kind']),
                                'localDate': str(row['local_date']),
                                'sourceRef': str(row['source_ref']),
                                'content': str(row['content']),
                            }
            ranked = sorted(rrf_scores.items(), key=lambda pair: (-pair[1], pair[0]))[:limit]
            out: list[dict[str, Any]] = []
            for cid, score in ranked:
                item = dict(meta_cache[cid])
                item['score'] = round(score, 6)
                out.append(item)
            return out

        return {
            'summaries': _search_channel('summary', max_summaries),
            'items': _search_channel('conversation', max_items),
        }

    def list_summaries(self, subject_id: str, limit: int = 30) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                """
                SELECT * FROM agent_memory_summaries
                WHERE subject_id = ?
                ORDER BY local_date DESC, created_at DESC LIMIT ?
                """,
                (subject_id, max(1, min(limit, 100))),
            ).fetchall()
            return [_row_to_summary(r) for r in rows]

    # ------------------------------------------------------------------
    # Tracking Items, Proactive Events & Learned Rules (Dreaming)
    # ------------------------------------------------------------------

    def add_or_update_tracking_item(
        self,
        *,
        subject_id: str,
        kind: str,
        content: str,
        due_at: str | None = None,
    ) -> dict[str, Any]:
        now = utc_now_iso()
        with self._lock:
            existing = self._conn.execute(
                """
                SELECT * FROM tracking_items
                WHERE subject_id = ? AND kind = ? AND content = ? AND status = 'open'
                """,
                (subject_id, kind, content),
            ).fetchone()
            if existing:
                return _row_to_tracking_item(existing)
            item_id = f'trk_{uuid.uuid4().hex[:16]}'
            self._conn.execute(
                """
                INSERT INTO tracking_items(item_id, subject_id, kind, content, due_at, revision, status, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, 1, 'open', ?, ?)
                """,
                (item_id, subject_id, kind, content, due_at, now, now),
            )
            self._conn.commit()
            row = self._conn.execute('SELECT * FROM tracking_items WHERE item_id = ?', (item_id,)).fetchone()
            return _row_to_tracking_item(row)

    def list_tracking_items(self, subject_id: str, status: str | None = 'open') -> list[dict[str, Any]]:
        with self._lock:
            if status:
                rows = self._conn.execute(
                    'SELECT * FROM tracking_items WHERE subject_id = ? AND status = ? ORDER BY updated_at DESC',
                    (subject_id, status),
                ).fetchall()
            else:
                rows = self._conn.execute(
                    'SELECT * FROM tracking_items WHERE subject_id = ? ORDER BY updated_at DESC',
                    (subject_id,),
                ).fetchall()
            return [_row_to_tracking_item(r) for r in rows]

    def has_proactive_event(self, source_key: str) -> bool:
        with self._lock:
            row = self._conn.execute(
                'SELECT 1 FROM proactive_events WHERE source_key = ?',
                (source_key,),
            ).fetchone()
            return row is not None

    def count_notified_proactive_on_date(self, subject_id: str, local_date: str) -> int:
        with self._lock:
            row = self._conn.execute(
                """
                SELECT COUNT(*) AS c FROM proactive_events
                WHERE subject_id = ? AND local_date = ? AND decision = 'notify'
                """,
                (subject_id, local_date),
            ).fetchone()
            return int(row['c']) if row else 0

    def record_proactive_event(
        self,
        *,
        source_key: str,
        subject_id: str,
        local_date: str,
        trigger_kind: str,
        decision: str,
        message_text: str | None = None,
        card_id: str | None = None,
    ) -> None:
        now = utc_now_iso()
        with self._lock:
            self._conn.execute(
                """
                INSERT OR IGNORE INTO proactive_events(
                    source_key, subject_id, local_date, trigger_kind, decision,
                    message_text, card_id, feedback_signal, dreamed, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, 'none', 0, ?)
                """,
                (source_key, subject_id, local_date, trigger_kind, decision, message_text, card_id, now),
            )
            self._conn.commit()

    def list_learned_rules(self, subject_id: str, active_only: bool = False) -> list[dict[str, Any]]:
        with self._lock:
            if active_only:
                rows = self._conn.execute(
                    """
                    SELECT * FROM learned_rules
                    WHERE subject_id = ? AND state = 'active'
                    ORDER BY updated_at DESC
                    """,
                    (subject_id,),
                ).fetchall()
            else:
                rows = self._conn.execute(
                    'SELECT * FROM learned_rules WHERE subject_id = ? ORDER BY updated_at DESC',
                    (subject_id,),
                ).fetchall()
            return [_row_to_rule(r) for r in rows]

    def collect_undreamed_feedback(self, subject_id: str) -> list[dict[str, Any]]:
        """收集尚未参与 Dreaming 凝练的卡片与主动关怀反馈样本。"""
        samples: list[dict[str, Any]] = []
        with self._lock:
            card_rows = self._conn.execute(
                """
                SELECT card_id, kind, feedback_signal FROM decision_cards
                WHERE subject_id = ? AND feedback_signal != 'none' AND dreamed = 0
                """,
                (subject_id,),
            ).fetchall()
            for r in card_rows:
                samples.append(
                    {
                        'sourceTable': 'decision_cards',
                        'sourceId': str(r['card_id']),
                        'kindKey': str(r['kind']),
                        'feedback': str(r['feedback_signal']),
                    }
                )
            pro_rows = self._conn.execute(
                """
                SELECT source_key, trigger_kind, feedback_signal FROM proactive_events
                WHERE subject_id = ? AND feedback_signal != 'none' AND dreamed = 0
                """,
                (subject_id,),
            ).fetchall()
            for r in pro_rows:
                samples.append(
                    {
                        'sourceTable': 'proactive_events',
                        'sourceId': str(r['source_key']),
                        'kindKey': str(r['trigger_kind']),
                        'feedback': str(r['feedback_signal']),
                    }
                )
        return samples

    def mark_feedback_dreamed(self, subject_id: str, samples: list[dict[str, Any]]) -> None:
        with self._lock:
            for s in samples:
                if s['sourceTable'] == 'decision_cards':
                    self._conn.execute(
                        'UPDATE decision_cards SET dreamed = 1 WHERE subject_id = ? AND card_id = ?',
                        (subject_id, s['sourceId']),
                    )
                elif s['sourceTable'] == 'proactive_events':
                    self._conn.execute(
                        'UPDATE proactive_events SET dreamed = 1 WHERE subject_id = ? AND source_key = ?',
                        (subject_id, s['sourceId']),
                    )
            self._conn.commit()

    def record_rule_signal(
        self,
        *,
        subject_id: str,
        kind_key: str,
        rule_text: str,
        is_explicit: bool,
        time_window: str | None = None,
    ) -> dict[str, Any]:
        """对齐 Linger Dreaming：显式 1 次成 active，隐式累计 2 次由 clue 晋升 active，上限 MaxSpecific=20。"""
        now = utc_now_iso()
        with self._lock:
            existing = self._conn.execute(
                'SELECT * FROM learned_rules WHERE subject_id = ? AND kind_key = ?',
                (subject_id, kind_key),
            ).fetchone()
            if existing:
                new_count = int(existing['seen_count']) + 1
                new_state = 'active' if (is_explicit or existing['state'] == 'active' or new_count >= 2) else 'clue'
                self._conn.execute(
                    """
                    UPDATE learned_rules
                    SET state = ?, rule_text = ?, seen_count = ?, time_window = COALESCE(?, time_window), updated_at = ?
                    WHERE rule_id = ?
                    """,
                    (new_state, rule_text, new_count, time_window, now, existing['rule_id']),
                )
                rule_id = str(existing['rule_id'])
            else:
                rule_id = f'rule_{uuid.uuid4().hex[:12]}'
                state = 'active' if is_explicit else 'clue'
                self._conn.execute(
                    """
                    INSERT INTO learned_rules(rule_id, subject_id, state, kind_key, rule_text, seen_count, time_window, updated_at)
                    VALUES (?, ?, ?, ?, ?, 1, ?, ?)
                    """,
                    (rule_id, subject_id, state, kind_key, rule_text, time_window, now),
                )

            # 维持单用户 active 规则上限 20 条（淘汰最旧）
            active_rows = self._conn.execute(
                """
                SELECT rule_id FROM learned_rules
                WHERE subject_id = ? AND state = 'active'
                ORDER BY updated_at DESC, rowid DESC
                """,
                (subject_id,),
            ).fetchall()
            if len(active_rows) > MAX_LEARNED_RULES:
                evict_ids = [str(r['rule_id']) for r in active_rows[MAX_LEARNED_RULES:]]
                self._conn.executemany(
                    'DELETE FROM learned_rules WHERE subject_id = ? AND rule_id = ?',
                    [(subject_id, rid) for rid in evict_ids],
                )
            self._conn.commit()
            row = self._conn.execute('SELECT * FROM learned_rules WHERE rule_id = ?', (rule_id,)).fetchone()
            return _row_to_rule(row)

    # ------------------------------------------------------------------
    # Transparent Memory Deletion & Full Wipe
    # ------------------------------------------------------------------

    def delete_memory_entry(self, subject_id: str, target_type: str, target_id: str) -> bool:
        with self._lock:
            if target_type == 'rule':
                cur = self._conn.execute(
                    'DELETE FROM learned_rules WHERE subject_id = ? AND rule_id = ?',
                    (subject_id, target_id),
                )
            elif target_type == 'summary':
                cur = self._conn.execute(
                    'DELETE FROM agent_memory_summaries WHERE subject_id = ? AND id = ?',
                    (subject_id, target_id),
                )
                self._conn.execute('DELETE FROM memory_chunks_meta WHERE subject_id = ? AND chunk_id = ?', (subject_id, target_id))
                self._conn.execute('DELETE FROM memory_chunks_fts WHERE subject_id = ? AND chunk_id = ?', (subject_id, target_id))
            elif target_type == 'tracking_item':
                cur = self._conn.execute(
                    'DELETE FROM tracking_items WHERE subject_id = ? AND item_id = ?',
                    (subject_id, target_id),
                )
            else:
                return False
            self._conn.commit()
            return cur.rowcount > 0

    def writing_turn(self):
        # 只包围准备与提交阶段，模型等待期间可取消、清除或读取历史。
        return self._lock

    def bind_origin(self, subject, key, device, allowed):
        with self._lock, self._conn as db:
            if not device or self.retired(subject, key):
                return False
            db.execute('INSERT OR IGNORE INTO turn_origins VALUES (?,?,?,?)', (subject, key, device, allowed))
            return db.execute('SELECT 1 FROM turn_origins WHERE subject_id=? AND idem=? AND device=?',
                              (subject, key, device)).fetchone() is not None

    def owns_run(self, subject, run_id, device):
        with self._lock:
            return self._conn.execute("""
                SELECT 1 FROM agent_runs r JOIN turn_origins t
                ON r.subject_id=t.subject_id AND r.idempotency_key=t.idem
                WHERE r.subject_id=? AND r.run_id=? AND t.device=?""", (subject, run_id, device)).fetchone() is not None

    def stop_turn(self, subject, key, device):
        with self._lock, self._conn as db:
            if self.retired(subject, key):
                return True
            if not self.bind_origin(subject, key, device, False):
                return False
            db.execute('INSERT INTO retired_turns VALUES (?,?)', (subject, key))
            run = self.get_run_by_idempotency(subject, key)
            if run:
                if run['status'] in ('completed', 'degraded'):
                    db.execute('UPDATE history_versions SET revision=revision+1 WHERE subject_id=?', (subject,))
                self.cancel_run(subject, run['runId'])
            return True

    def authorized_history(self, subject):
        with self._lock:
            rows = self._conn.execute("""
                SELECT m.content,r.response_text FROM agent_runs r JOIN turn_origins t
                  ON t.subject_id=r.subject_id AND t.idem=r.idempotency_key
                JOIN agent_messages m ON m.subject_id=r.subject_id AND m.idempotency_key='user:'||t.idem
                WHERE t.subject_id=? AND t.allowed=1 AND r.status IN ('completed','degraded')
                ORDER BY r.rowid DESC LIMIT 3""", (subject,)).fetchall()
            return [dict(role=role, content=value) for row in reversed(rows)
                    for role, value in zip(('user', 'assistant'), row)]

    def history(self, subject_id):
        with self._lock:
            version = self._conn.execute('SELECT revision FROM history_versions WHERE subject_id=?',
                                         (subject_id,)).fetchone()
            rows = self._conn.execute("""
                SELECT r.run_id AS runId, r.updated_at AS at, m.input_kind AS inputKind, r.idempotency_key AS idem,
                       m.content AS question, r.response_text AS reply, r.source_mode AS sourceMode, r.tool_trace_json
                FROM agent_runs r JOIN agent_messages m
                  ON r.subject_id=m.subject_id AND m.idempotency_key='user:'||r.idempotency_key
                WHERE r.subject_id=? AND r.status IN ('completed','degraded')
                ORDER BY r.rowid DESC LIMIT 24""", (subject_id,)).fetchall()
            turns = []
            for row in rows[::-1]:
                turn = dict(row)
                if trace := turn.pop('tool_trace_json'):
                    turn['toolTrace'] = json.loads(trace)
                try:
                    turn['messageID'] = str(uuid.UUID(turn.pop('idem')))
                except ValueError:
                    pass
                turns.append(turn)
            return dict(revision=version[0] if version else 0, turns=turns)

    def retired(self, subject_id, key):
        with self._lock:
            return self._conn.execute('SELECT 1 FROM retired_turns WHERE subject_id=? AND idem=?',
                                      (subject_id, key)).fetchone() is not None

    def clear_history(self, subject_id, revision, key):
        with self._lock, self._conn as db:
            prior = db.execute('SELECT revision FROM history_clears WHERE subject_id=? AND idem=?',
                               (subject_id, key)).fetchone()
            if prior:
                return dict(revision=revision+1, turns=[]) if prior[0] == revision else None
            if self.history(subject_id)['revision'] != revision:
                return None
            db.execute('INSERT INTO history_clears VALUES (?,?,?)', (subject_id, key, revision))
            db.execute('INSERT OR IGNORE INTO retired_turns SELECT subject_id,idempotency_key FROM agent_runs WHERE subject_id=?',
                       (subject_id,))
            db.execute('INSERT OR IGNORE INTO retired_turns SELECT subject_id,idem FROM turn_origins WHERE subject_id=?',
                       (subject_id,))
            db.execute('DELETE FROM turn_origins WHERE subject_id=?', (subject_id,))
            for table in ('card_decision_receipts', 'decision_cards', 'agent_runs', 'agent_messages', 'agent_sessions'):
                db.execute(f'DELETE FROM {table} WHERE subject_id=?', (subject_id,))
            for table in ('memory_chunks_meta', 'memory_chunks_fts'):
                db.execute(f"DELETE FROM {table} WHERE subject_id=? AND kind='conversation'", (subject_id,))
            db.execute('INSERT OR REPLACE INTO history_versions VALUES (?,?)', (subject_id, revision+1))
            return self.history(subject_id)

    def clear_all_memory(self, subject_id: str) -> None:
        with self._lock:
            for table in (
                'agent_profiles',
                'agent_memory_summaries',
                'memory_chunks_meta',
                'memory_chunks_fts',
                'tracking_items',
                'learned_rules',
                'proactive_events',
            ):
                self._conn.execute(f'DELETE FROM {table} WHERE subject_id = ?', (subject_id,))
            self._conn.commit()


def _row_to_message(row: sqlite3.Row) -> dict[str, Any]:
    return {
        'messageId': str(row['message_id']),
        'sessionId': str(row['session_id']),
        'idempotencyKey': str(row['idempotency_key']),
        'role': str(row['role']),
        'inputKind': str(row['input_kind']),
        'scene': str(row['scene']),
        'content': str(row['content']),
        'sourceMode': row['source_mode'],
        'cardIds': json.loads(row['card_ids_json']),
        'createdAt': str(row['created_at']),
    }


def _row_to_run(row: sqlite3.Row) -> dict[str, Any]:
    return {
        **({'toolTrace': json.loads(row['tool_trace_json'])} if row['tool_trace_json'] else {}),
        'runId': str(row['run_id']),
        'sessionId': str(row['session_id']),
        'idempotencyKey': str(row['idempotency_key']),
        'scene': str(row['scene']),
        'status': str(row['status']),
        'priority': int(row['priority']),
        'responseText': str(row['response_text']),
        'sourceMode': str(row['source_mode']),
        'cardIds': json.loads(row['card_ids_json']),
        'errorCode': row['error_code'],
        'createdAt': str(row['created_at']),
        'updatedAt': str(row['updated_at']),
    }


def _row_to_card(row: sqlite3.Row) -> dict[str, Any]:
    payload = json.loads(row['payload_json'])
    return {
        'cardId': str(row['card_id']),
        'runId': row['run_id'],
        'kind': str(row['kind']),
        'title': str(row['title']),
        'rationale': str(row['rationale']),
        'actionLabel': str(row['action_label']),
        'sourceMode': payload.get('sourceMode', 'local_tier1'),
        'operations': payload.get('operations', []),
        'calendarPlans': payload.get('calendarPlans', []),
        'expectedCalendarRevision': payload.get('expectedCalendarRevision'),
        'mealPlans': payload.get('mealPlans', []),
        'mealSwap': payload.get('mealSwap'),
        'expectedPlanRevision': row['expected_plan_revision'],
        'idempotencyKey': str(row['idempotency_key']),
        'status': str(row['status']),
        'feedbackSignal': str(row['feedback_signal']),
        'expiresAt': row['expires_at'],
        'createdAt': str(row['created_at']),
        'updatedAt': str(row['updated_at']),
    }


def _row_to_summary(row: sqlite3.Row) -> dict[str, Any]:
    return {
        'id': str(row['id']),
        'periodKind': str(row['period_kind']),
        'localDate': str(row['local_date']),
        'summaryText': str(row['summary_text']),
        'sourceRefs': json.loads(row['source_refs_json']),
        'createdAt': str(row['created_at']),
    }


def _row_to_tracking_item(row: sqlite3.Row) -> dict[str, Any]:
    return {
        'id': str(row['item_id']),
        'kind': str(row['kind']),
        'content': str(row['content']),
        'dueAt': row['due_at'],
        'revision': int(row['revision']),
        'status': str(row['status']),
        'updatedAt': str(row['updated_at']),
    }


def _row_to_rule(row: sqlite3.Row) -> dict[str, Any]:
    return {
        'id': str(row['rule_id']),
        'state': str(row['state']),
        'kindKey': str(row['kind_key']),
        'ruleText': str(row['rule_text']),
        'seenCount': int(row['seen_count']),
        'timeWindow': row['time_window'],
        'updatedAt': str(row['updated_at']),
    }
