"""P2 社区、认证与私聊纯标准库 SQLite WAL 业务内核。

注意：
- 绝不修改 service_metadata.version（保持 1），兼容既有运维探针与备份脚本；
- 仅依赖 Python 标准库，确保在无额外依赖环境下也可通过 unittest 实测验证；
- 所有敏感隐私字段在写入口即做递归白名单/黑名单校验。
"""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import uuid
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

from .seeds import CIRCLE_IDS, CIRCLES, KNOWLEDGE_CARDS, QUIZ_BANK, SAMPLE_POSTS
from .store import connect, initialize

EMAIL_RE = re.compile(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
PBKDF2_ITERATIONS = 600_000
ACCESS_TOKEN_TTL_SECONDS = 7 * 24 * 3600
REFRESH_TOKEN_TTL_SECONDS = 30 * 24 * 3600
MAX_POST_MEDIA = 9
MAX_MEDIA_BYTES = 10 * 1024 * 1024

ALLOWED_VISIBILITIES: frozenset[str] = frozenset({'everyone', 'friends', 'privateOnly'})
ALLOWED_CHAT_KINDS: frozenset[str] = frozenset({'text', 'image', 'video', 'voice', 'location'})
ALLOWED_MEDIA_TYPES: frozenset[str] = frozenset(
    {'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'video/mp4', 'audio/mp4', 'audio/m4a'}
)

# 隐私黑名单（规范化小写）：任何公开帖子或动态附加字段不得包含个人健康指标或私有日志
FORBIDDEN_PRIVACY_KEYS: frozenset[str] = frozenset(
    {
        'heartrate',
        'heart_rate',
        'bpm',
        'weightkg',
        'weight_kg',
        'bodyfat',
        'body_fat',
        'bodyfatpercent',
        'hkworkoutuuid',
        'hk_workout_uuid',
        'healthkituuid',
        'privatejournal',
        'private_journal',
        'medicaldiagnosis',
        'medical_diagnosis',
        'vo2max',
        'sleephours',
        'rawvideo',
        'raw_video',
    }
)


class ServiceError(Exception):
    """带 HTTP 状态码和结构化错误码的业务异常。"""

    def __init__(self, status_code: int, code: str, message: str) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.code = code
        self.message = message


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _iso_now() -> str:
    return _utcnow().strftime('%Y-%m-%dT%H:%M:%S.%fZ')


def _epoch_now() -> int:
    return int(_utcnow().timestamp())


def _normalize_email(email: str) -> str:
    return email.strip().lower()


def _validate_email(email: str) -> str:
    normalized = _normalize_email(email)
    if not normalized or not EMAIL_RE.match(normalized):
        raise ServiceError(422, 'email', '请输入有效邮箱地址')
    return normalized


def _hash_password(password: str, salt_hex: str | None = None) -> tuple[str, str]:
    salt = bytes.fromhex(salt_hex) if salt_hex else secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac('sha256', password.encode('utf-8'), salt, PBKDF2_ITERATIONS)
    return salt.hex(), digest.hex()


def _verify_password(password: str, salt_hex: str, expected_hash_hex: str) -> bool:
    _, computed = _hash_password(password, salt_hex)
    return hmac.compare_digest(computed, expected_hash_hex)


def _hash_token(raw_token: str) -> str:
    return hashlib.sha256(raw_token.encode('utf-8')).hexdigest()


def _scan_forbidden_keys(payload: Any) -> None:
    """递归拒绝黑名单隐私字段，防止敏感健康数据泄露至公开广场。"""
    if isinstance(payload, dict):
        for key, value in payload.items():
            normalized = str(key).strip().lower()
            if normalized in FORBIDDEN_PRIVACY_KEYS:
                raise ServiceError(422, 'privacy_forbidden', f'不允许提交敏感隐私字段: {key}')
            _scan_forbidden_keys(value)
    elif isinstance(payload, list):
        for item in payload:
            _scan_forbidden_keys(item)


def _safe_json_loads(raw: str | None, default: Any) -> Any:
    if not raw:
        return default
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return default


class CommunityService:
    """Lymma P2 社区/认证/好友私聊 SQLite WAL 业务服务。"""

    def __init__(
        self,
        database: Path,
        media_dir: Path | None = None,
        on_event: Callable[[dict[str, Any]], None] | None = None,
    ) -> None:
        self.database = Path(database)
        self.media_dir = Path(media_dir) if media_dir else self.database.parent / 'media'
        self._on_event = on_event
        self.ensure_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = connect(self.database, 'rw')
        conn.row_factory = sqlite3.Row
        conn.execute('PRAGMA foreign_keys = ON')
        conn.execute('PRAGMA busy_timeout = 3000')
        return conn

    def _emit(self, scope: str, object_id: str, event_type: str, version: int = 1, recipients: list[str] | None = None) -> None:
        if not self._on_event:
            return
        event: dict[str, Any] = {
            'scope': scope,
            'objectId': object_id,
            'type': event_type,
            'version': version,
            'emittedAt': _iso_now(),
        }
        if recipients is not None:
            event['recipients'] = recipients
        try:
            self._on_event(event)
        except Exception:
            # 广播异常不得影响已提交数据库事务
            pass

    def ensure_schema(self) -> None:
        """幂等建表，保持 service_metadata.version == 1 不变。"""
        self.database.parent.mkdir(parents=True, exist_ok=True)
        initialize(self.database)
        self.media_dir.mkdir(parents=True, exist_ok=True)
        with closing(self._connect()) as db:
            with db:
                db.executescript(
                    """
                    CREATE TABLE IF NOT EXISTS users (
                        id TEXT PRIMARY KEY,
                        email TEXT UNIQUE NOT NULL,
                        display_name TEXT NOT NULL,
                        avatar_symbol TEXT NOT NULL DEFAULT 'person.crop.circle.fill',
                        bio TEXT NOT NULL DEFAULT '',
                        password_salt TEXT NOT NULL,
                        password_hash TEXT NOT NULL,
                        created_at TEXT NOT NULL,
                        deleted_at TEXT
                    );

                    CREATE TABLE IF NOT EXISTS sessions (
                        id TEXT PRIMARY KEY,
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        access_hash TEXT UNIQUE NOT NULL,
                        refresh_hash TEXT UNIQUE NOT NULL,
                        access_expires_at INTEGER NOT NULL,
                        refresh_expires_at INTEGER NOT NULL,
                        revoked_at TEXT,
                        created_at TEXT NOT NULL
                    );
                    CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);

                    CREATE TABLE IF NOT EXISTS posts (
                        id TEXT PRIMARY KEY,
                        operation_id TEXT UNIQUE,
                        author_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        title TEXT NOT NULL DEFAULT '',
                        body TEXT NOT NULL,
                        visibility TEXT NOT NULL DEFAULT 'everyone',
                        circle_id TEXT,
                        topics_json TEXT NOT NULL DEFAULT '[]',
                        media_ids_json TEXT NOT NULL DEFAULT '[]',
                        version INTEGER NOT NULL DEFAULT 1,
                        created_at TEXT NOT NULL,
                        updated_at TEXT NOT NULL,
                        deleted_at TEXT
                    );
                    CREATE INDEX IF NOT EXISTS idx_posts_created ON posts(created_at DESC, id DESC);
                    CREATE INDEX IF NOT EXISTS idx_posts_author ON posts(author_id, created_at DESC);
                    CREATE INDEX IF NOT EXISTS idx_posts_circle ON posts(circle_id, created_at DESC);

                    CREATE TABLE IF NOT EXISTS post_likes (
                        post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (post_id, user_id)
                    );

                    CREATE TABLE IF NOT EXISTS post_bookmarks (
                        post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (post_id, user_id)
                    );

                    CREATE TABLE IF NOT EXISTS post_comments (
                        id TEXT PRIMARY KEY,
                        post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
                        author_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        body TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    );
                    CREATE INDEX IF NOT EXISTS idx_comments_post ON post_comments(post_id, created_at ASC);

                    CREATE TABLE IF NOT EXISTS follows (
                        follower_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        followee_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (follower_id, followee_id)
                    );

                    CREATE TABLE IF NOT EXISTS circle_memberships (
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        circle_id TEXT NOT NULL,
                        joined_at TEXT NOT NULL,
                        PRIMARY KEY (user_id, circle_id)
                    );

                    CREATE TABLE IF NOT EXISTS blocks (
                        blocker_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        blocked_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (blocker_id, blocked_user_id)
                    );

                    CREATE TABLE IF NOT EXISTS reports (
                        id TEXT PRIMARY KEY,
                        reporter_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        target_type TEXT NOT NULL,
                        target_id TEXT NOT NULL,
                        reason TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS quiz_submissions (
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        quiz_id TEXT NOT NULL,
                        local_date TEXT NOT NULL,
                        selected_index INTEGER NOT NULL,
                        is_correct INTEGER NOT NULL,
                        xp_awarded INTEGER NOT NULL,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (user_id, quiz_id, local_date)
                    );

                    CREATE TABLE IF NOT EXISTS leaderboard_checkins (
                        scope TEXT NOT NULL,
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        local_date TEXT NOT NULL,
                        score INTEGER NOT NULL DEFAULT 1,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (scope, user_id, local_date)
                    );

                    CREATE TABLE IF NOT EXISTS media_blobs (
                        id TEXT PRIMARY KEY,
                        owner_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        content_type TEXT NOT NULL,
                        size_bytes INTEGER NOT NULL,
                        file_name TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    );

                    CREATE TABLE IF NOT EXISTS friend_requests (
                        id TEXT PRIMARY KEY,
                        sender_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        receiver_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        message TEXT NOT NULL DEFAULT '',
                        status TEXT NOT NULL DEFAULT 'pending',
                        seen INTEGER NOT NULL DEFAULT 0,
                        created_at TEXT NOT NULL,
                        responded_at TEXT
                    );
                    CREATE INDEX IF NOT EXISTS idx_fr_receiver ON friend_requests(receiver_id, status, created_at DESC);

                    CREATE TABLE IF NOT EXISTS friendships (
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        friend_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (user_id, friend_id)
                    );

                    CREATE TABLE IF NOT EXISTS conversations (
                        id TEXT PRIMARY KEY,
                        user_a TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        user_b TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        created_at TEXT NOT NULL,
                        updated_at TEXT NOT NULL,
                        UNIQUE (user_a, user_b)
                    );

                    CREATE TABLE IF NOT EXISTS chat_messages (
                        id TEXT PRIMARY KEY,
                        conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                        sender_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        kind TEXT NOT NULL,
                        payload_json TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    );
                    CREATE INDEX IF NOT EXISTS idx_chat_messages_conv ON chat_messages(conversation_id, created_at ASC, id ASC);

                    CREATE TABLE IF NOT EXISTS conversation_reads (
                        conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        last_read_at TEXT NOT NULL,
                        PRIMARY KEY (conversation_id, user_id)
                    );
                    """
                )

                if 'device' not in {row[1] for row in db.execute('PRAGMA table_info(sessions)')}:
                    db.execute('ALTER TABLE sessions ADD COLUMN device TEXT')

    # ------------------------------------------------------------------
    # P2-1: 邮箱认证与会话生命周期
    # ------------------------------------------------------------------

    def _issue_session(self, db: sqlite3.Connection, user_row: sqlite3.Row, device=None) -> dict[str, Any]:
        now_epoch = _epoch_now()
        access_token = f'lym_at_{secrets.token_urlsafe(32)}'
        refresh_token = f'lym_rt_{secrets.token_urlsafe(36)}'
        session_id = f'sess_{uuid.uuid4().hex}'
        access_exp = now_epoch + ACCESS_TOKEN_TTL_SECONDS
        refresh_exp = now_epoch + REFRESH_TOKEN_TTL_SECONDS
        db.execute(
            """
            INSERT INTO sessions (
                id, user_id, access_hash, refresh_hash,
                access_expires_at, refresh_expires_at, created_at, device
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                session_id,
                user_row['id'],
                _hash_token(access_token),
                _hash_token(refresh_token),
                access_exp,
                refresh_exp,
                _iso_now(),
                device or session_id,
            ),
        )
        return {
            'user': {
                'id': user_row['id'],
                'email': user_row['email'],
                'displayName': user_row['display_name'],
                'avatarSymbol': user_row['avatar_symbol'],
            },
            'tokens': {
                'accessToken': access_token,
                'refreshToken': refresh_token,
                'expiresAt': datetime.fromtimestamp(access_exp, tz=timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
            },
        }

    def register(
        self,
        email: str,
        password: str,
        confirmation: str | None = None,
        display_name: str | None = None,
    ) -> dict[str, Any]:
        normalized_email = _validate_email(email)
        if not password:
            raise ServiceError(422, 'password', '请输入密码')
        if len(password) < 8:
            raise ServiceError(422, 'shortPassword', '密码至少需要 8 位字符')
        if confirmation is not None and confirmation != password:
            raise ServiceError(422, 'confirmation', '两次输入的密码不一致')

        resolved_name = (display_name or normalized_email.split('@', 1)[0]).strip() or 'Lymma 成员'
        salt_hex, hash_hex = _hash_password(password)
        user_id = f'usr_{uuid.uuid4().hex}'
        now_iso = _iso_now()

        with closing(self._connect()) as db:
            with db:
                existing = db.execute(
                    'SELECT id FROM users WHERE email = ? AND deleted_at IS NULL',
                    (normalized_email,),
                ).fetchone()
                if existing:
                    raise ServiceError(409, 'existing', '该邮箱已注册')
                # 如果此前存在已注销账号，释放原 email 占用以便重新注册或拒绝冲突
                db.execute(
                    'DELETE FROM users WHERE email = ? AND deleted_at IS NOT NULL',
                    (normalized_email,),
                )
                db.execute(
                    """
                    INSERT INTO users (id, email, display_name, password_salt, password_hash, created_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (user_id, normalized_email, resolved_name, salt_hex, hash_hex, now_iso),
                )
                user_row = db.execute('SELECT * FROM users WHERE id = ?', (user_id,)).fetchone()
                return self._issue_session(db, user_row)

    def login(self, email: str, password: str) -> dict[str, Any]:
        normalized_email = _validate_email(email)
        if not password:
            raise ServiceError(422, 'password', '请输入密码')
        with closing(self._connect()) as db:
            with db:
                user_row = db.execute(
                    'SELECT * FROM users WHERE email = ? AND deleted_at IS NULL',
                    (normalized_email,),
                ).fetchone()
                if not user_row or not _verify_password(password, user_row['password_salt'], user_row['password_hash']):
                    raise ServiceError(401, 'credentials', '邮箱或密码错误')
                return self._issue_session(db, user_row)

    def authenticate(self, access_token: str) -> dict[str, Any]:
        if not access_token:
            raise ServiceError(401, 'unauthorized', '缺少认证令牌')
        token_hash = _hash_token(access_token)
        now_epoch = _epoch_now()
        with closing(self._connect()) as db:
            row = db.execute(
                """
                SELECT s.id AS session_id, COALESCE(s.device,s.id) AS device, s.access_expires_at, s.revoked_at,
                       u.id, u.email, u.display_name, u.avatar_symbol, u.deleted_at
                FROM sessions s
                JOIN users u ON u.id = s.user_id
                WHERE s.access_hash = ?
                """,
                (token_hash,),
            ).fetchone()
            if not row or row['revoked_at'] is not None or row['deleted_at'] is not None:
                raise ServiceError(401, 'unauthorized', '会话已失效，请重新登录')
            if row['access_expires_at'] < now_epoch:
                raise ServiceError(401, 'token_expired', '访问令牌已过期')
            return {
                'id': row['id'],
                'email': row['email'],
                'displayName': row['display_name'],
                'avatarSymbol': row['avatar_symbol'],
                'sessionId': row['session_id'],
                'device': row['device'],
            }

    def refresh(self, refresh_token: str) -> dict[str, Any]:
        if not refresh_token:
            raise ServiceError(401, 'unauthorized', '缺少刷新令牌')
        refresh_hash = _hash_token(refresh_token)
        now_epoch = _epoch_now()
        with closing(self._connect()) as db:
            with db:
                db.execute('BEGIN IMMEDIATE')
                row = db.execute(
                    """
                    SELECT s.id AS session_id, COALESCE(s.device,s.id) AS device, s.refresh_expires_at, s.revoked_at, u.*
                    FROM sessions s
                    JOIN users u ON u.id = s.user_id
                    WHERE s.refresh_hash = ?
                    """,
                    (refresh_hash,),
                ).fetchone()
                if not row or row['revoked_at'] is not None or row['deleted_at'] is not None:
                    raise ServiceError(401, 'unauthorized', '刷新令牌已失效')
                if row['refresh_expires_at'] < now_epoch:
                    raise ServiceError(401, 'token_expired', '刷新令牌已过期')
                # 单次轮换：旧刷新令牌立即作废
                db.execute(
                    'UPDATE sessions SET revoked_at = ? WHERE id = ?',
                    (_iso_now(), row['session_id']),
                )
                return self._issue_session(db, row, row['device'])

    def logout(self, access_token: str) -> dict[str, Any]:
        user = self.authenticate(access_token)
        with closing(self._connect()) as db:
            with db:
                db.execute(
                    'UPDATE sessions SET revoked_at = ? WHERE id = ?',
                    (_iso_now(), user['sessionId']),
                )
        return {'loggedOut': True}

    def delete_account(self, user_id: str) -> dict[str, Any]:
        with closing(self._connect()) as db:
            with db:
                row = db.execute('SELECT id FROM users WHERE id = ? AND deleted_at IS NULL', (user_id,)).fetchone()
                if not row:
                    raise ServiceError(404, 'not_found', '账号不存在')
                # 级联清理会话、帖子、好友、消息与上传文件索引
                media_rows = db.execute('SELECT file_name FROM media_blobs WHERE owner_id = ?', (user_id,)).fetchall()
                db.execute('DELETE FROM users WHERE id = ?', (user_id,))
        for media_row in media_rows:
            candidate = self.media_dir / media_row['file_name']
            try:
                if candidate.exists():
                    candidate.unlink()
            except OSError:
                pass
        return {'deleted': True, 'userId': user_id}

    # ------------------------------------------------------------------
    # P2-2: 广场动态、可见度、圈子、互动、举报屏蔽
    # ------------------------------------------------------------------

    def _are_friends(self, db: sqlite3.Connection, user_a: str, user_b: str) -> bool:
        if user_a == user_b:
            return True
        row = db.execute(
            'SELECT 1 FROM friendships WHERE user_id = ? AND friend_id = ?',
            (user_a, user_b),
        ).fetchone()
        return row is not None

    def _is_blocked(self, db: sqlite3.Connection, viewer_id: str | None, author_id: str) -> bool:
        if not viewer_id or viewer_id == author_id:
            return False
        row = db.execute(
            'SELECT 1 FROM blocks WHERE blocker_id = ? AND blocked_user_id = ?',
            (viewer_id, author_id),
        ).fetchone()
        return row is not None

    def _serialize_post(self, db: sqlite3.Connection, row: sqlite3.Row, viewer_id: str | None) -> dict[str, Any]:
        post_id = row['id']
        likes_count = db.execute('SELECT COUNT(*) FROM post_likes WHERE post_id = ?', (post_id,)).fetchone()[0]
        bookmarks_count = db.execute('SELECT COUNT(*) FROM post_bookmarks WHERE post_id = ?', (post_id,)).fetchone()[0]
        comments_count = db.execute('SELECT COUNT(*) FROM post_comments WHERE post_id = ?', (post_id,)).fetchone()[0]
        liked = False
        bookmarked = False
        following_author = False
        if viewer_id:
            liked = (
                db.execute('SELECT 1 FROM post_likes WHERE post_id = ? AND user_id = ?', (post_id, viewer_id)).fetchone()
                is not None
            )
            bookmarked = (
                db.execute(
                    'SELECT 1 FROM post_bookmarks WHERE post_id = ? AND user_id = ?', (post_id, viewer_id)
                ).fetchone()
                is not None
            )
            following_author = (
                db.execute(
                    'SELECT 1 FROM follows WHERE follower_id = ? AND followee_id = ?',
                    (viewer_id, row['author_id']),
                ).fetchone()
                is not None
            )
        return {
            'id': post_id,
            'operationId': (row['operation_id'] or '').removeprefix(row['author_id'] + ':') or None,
            'authorId': row['author_id'],
            'authorName': row['author_name'],
            'authorAvatar': row['author_avatar'],
            'title': row['title'],
            'text': row['body'],
            'visibility': row['visibility'],
            'circleId': row['circle_id'],
            'topics': _safe_json_loads(row['topics_json'], []),
            'mediaIds': _safe_json_loads(row['media_ids_json'], []),
            'isSample': False,
            'version': row['version'],
            'likesCount': likes_count,
            'bookmarksCount': bookmarks_count,
            'commentsCount': comments_count,
            'likedByMe': liked,
            'bookmarkedByMe': bookmarked,
            'followingAuthor': following_author,
            'createdAt': row['created_at'],
            'updatedAt': row['updated_at'],
        }

    def create_post(self, user_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        _scan_forbidden_keys(payload)
        if payload.get('isSample'):
            raise ServiceError(422, 'sample_forbidden', '示例动态不可上传到真实广场')

        title = str(payload.get('title', '')).strip()
        text = str(payload.get('text', '')).strip()
        if not title and not text:
            raise ServiceError(422, 'empty_post', '标题或正文不能同时为空')

        visibility = str(payload.get('visibility', 'everyone'))
        if visibility not in ALLOWED_VISIBILITIES:
            raise ServiceError(422, 'invalid_visibility', '可见度必须是 everyone、friends 或 privateOnly')

        circle_id = payload.get('circleId')
        if circle_id is not None:
            circle_id = str(circle_id).strip() or None
            if circle_id and circle_id not in CIRCLE_IDS:
                raise ServiceError(422, 'invalid_circle', f'未知训练圈子: {circle_id}')

        media_ids = payload.get('mediaIds') or []
        if not isinstance(media_ids, list):
            raise ServiceError(422, 'invalid_media', 'mediaIds 必须是数组')
        if len(media_ids) > MAX_POST_MEDIA:
            raise ServiceError(422, 'too_many_media', f'单条动态最多附带 {MAX_POST_MEDIA} 张照片')
        clean_media_ids = [str(item).strip() for item in media_ids if str(item).strip()]

        topics = payload.get('topics') or []
        if not isinstance(topics, list):
            raise ServiceError(422, 'invalid_topics', 'topics 必须是数组')
        clean_topics = [str(item).strip()[:32] for item in topics if str(item).strip()][:10]

        operation_id = payload.get('operationId')
        if operation_id is not None:
            operation_id = str(operation_id).strip() or None

        with closing(self._connect()) as db:
            with db:
                if operation_id:
                    db.execute('BEGIN IMMEDIATE')
                    operation_id = user_id + ':' + operation_id
                    existing = db.execute(
                        """
                        SELECT p.*, u.display_name AS author_name, u.avatar_symbol AS author_avatar
                        FROM posts p JOIN users u ON u.id = p.author_id
                        WHERE p.operation_id = ?
                        """,
                        (operation_id,),
                    ).fetchone()
                    if existing:
                        if existing['author_id'] != user_id:
                            raise ServiceError(409, 'operation_conflict', 'operationId 已被其他账号占用')
                        if existing['deleted_at'] is not None:
                            raise ServiceError(410, 'post_deleted', '该动态已删除，禁止重复复活')
                        if (existing['title'], existing['body'], existing['visibility'], existing['circle_id'],
                            json.loads(existing['topics_json']), json.loads(existing['media_ids_json'])) != (
                                title, text, visibility, circle_id, clean_topics, clean_media_ids):
                            raise ServiceError(409, 'operation_conflict', '同一编号对应的内容已变化')
                        return self._serialize_post(db, existing, user_id)

                post_id = f'post_{uuid.uuid4().hex}'
                now_iso = _iso_now()
                db.execute(
                    """
                    INSERT INTO posts (
                        id, operation_id, author_id, title, body, visibility,
                        circle_id, topics_json, media_ids_json, version, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
                    """,
                    (
                        post_id,
                        operation_id,
                        user_id,
                        title,
                        text,
                        visibility,
                        circle_id,
                        json.dumps(clean_topics, ensure_ascii=False),
                        json.dumps(clean_media_ids, ensure_ascii=False),
                        now_iso,
                        now_iso,
                    ),
                )
                row = db.execute(
                    """
                    SELECT p.*, u.display_name AS author_name, u.avatar_symbol AS author_avatar
                    FROM posts p JOIN users u ON u.id = p.author_id
                    WHERE p.id = ?
                    """,
                    (post_id,),
                ).fetchone()
                serialized = self._serialize_post(db, row, user_id)

        if visibility != 'privateOnly':
            self._emit('feed', post_id, 'post_created', version=1)
        return serialized

    def _can_view_post(self, db: sqlite3.Connection, row: sqlite3.Row, viewer_id: str | None) -> bool:
        if row['deleted_at'] is not None:
            return False
        if self._is_blocked(db, viewer_id, row['author_id']):
            return False
        vis = row['visibility']
        if vis == 'everyone':
            return True
        if not viewer_id:
            return False
        if row['author_id'] == viewer_id:
            return True
        if vis == 'friends':
            return self._are_friends(db, viewer_id, row['author_id'])
        return False

    def get_post(self, post_id: str, viewer_id: str | None = None) -> dict[str, Any]:
        with closing(self._connect()) as db:
            row = db.execute(
                """
                SELECT p.*, u.display_name AS author_name, u.avatar_symbol AS author_avatar
                FROM posts p JOIN users u ON u.id = p.author_id
                WHERE p.id = ?
                """,
                (post_id,),
            ).fetchone()
            if not row or not self._can_view_post(db, row, viewer_id):
                raise ServiceError(404, 'not_found', '动态不存在或无权查看')
            return self._serialize_post(db, row, viewer_id)

    def list_posts(
        self,
        scope: str = 'recommended',
        viewer_id: str | None = None,
        circle_id: str | None = None,
        cursor: str | None = None,
        limit: int = 20,
        include_samples_when_empty: bool = False,
    ) -> dict[str, Any]:
        safe_limit = max(1, min(int(limit), 50))
        if scope not in {'recommended', 'following', 'circle', 'mine'}:
            raise ServiceError(422, 'invalid_scope', 'scope 仅支持 recommended / following / circle / mine')
        if scope in {'following', 'mine'} and not viewer_id:
            raise ServiceError(401, 'unauthorized', '需要登录后查看该内容')
        if scope == 'circle' and circle_id and circle_id not in CIRCLE_IDS:
            raise ServiceError(422, 'invalid_circle', f'未知训练圈子: {circle_id}')

        where_clauses = ['p.deleted_at IS NULL']
        params: list[Any] = []

        if scope == 'mine':
            where_clauses.append('p.author_id = ?')
            params.append(viewer_id)
        elif scope == 'following':
            where_clauses.append(
                '(p.author_id = ? OR p.author_id IN (SELECT followee_id FROM follows WHERE follower_id = ?))'
            )
            params.extend([viewer_id, viewer_id])
        elif scope == 'circle':
            if circle_id:
                where_clauses.append('p.circle_id = ?')
                params.append(circle_id)
            else:
                where_clauses.append('p.circle_id IS NOT NULL')

        if cursor:
            parts = cursor.split('|', 1)
            if len(parts) == 2:
                cursor_ts, cursor_id = parts
                where_clauses.append('(p.created_at < ? OR (p.created_at = ? AND p.id < ?))')
                params.extend([cursor_ts, cursor_ts, cursor_id])

        query = f"""
            SELECT p.*, u.display_name AS author_name, u.avatar_symbol AS author_avatar
            FROM posts p
            JOIN users u ON u.id = p.author_id
            WHERE {' AND '.join(where_clauses)}
            ORDER BY p.created_at DESC, p.id DESC
            LIMIT ?
        """
        # 超额取一点，过滤掉不可见帖子后再截取
        params.append(safe_limit * 3)

        items: list[dict[str, Any]] = []
        next_cursor: str | None = None

        with closing(self._connect()) as db:
            rows = db.execute(query, params).fetchall()
            visible_rows: list[sqlite3.Row] = []
            for row in rows:
                if scope != 'mine' and row['visibility'] == 'privateOnly':
                    continue
                if not self._can_view_post(db, row, viewer_id):
                    continue
                visible_rows.append(row)
                if len(visible_rows) > safe_limit:
                    break

            has_more = len(visible_rows) > safe_limit
            page_rows = visible_rows[:safe_limit]
            for row in page_rows:
                items.append(self._serialize_post(db, row, viewer_id))
            if has_more and page_rows:
                last = page_rows[-1]
                next_cursor = f"{last['created_at']}|{last['id']}"

        if not items and include_samples_when_empty and scope in {'recommended', 'circle'}:
            samples = [
                dict(sample)
                for sample in SAMPLE_POSTS
                if not circle_id or sample['circleId'] == circle_id
            ]
            return {'items': samples[:safe_limit], 'nextCursor': None, 'usedSampleFallback': True}

        return {'items': items, 'nextCursor': next_cursor, 'usedSampleFallback': False}

    def update_post_visibility(self, post_id: str, user_id: str, visibility: str) -> dict[str, Any]:
        if visibility not in ALLOWED_VISIBILITIES:
            raise ServiceError(422, 'invalid_visibility', '可见度必须是 everyone、friends 或 privateOnly')
        with closing(self._connect()) as db:
            with db:
                row = db.execute('SELECT * FROM posts WHERE id = ?', (post_id,)).fetchone()
                if not row or row['deleted_at'] is not None:
                    raise ServiceError(404, 'not_found', '动态不存在或已删除')
                if row['author_id'] != user_id:
                    raise ServiceError(403, 'forbidden', '仅作者可修改动态可见度')
                new_version = int(row['version']) + 1
                db.execute(
                    'UPDATE posts SET visibility = ?, version = ?, updated_at = ? WHERE id = ?',
                    (visibility, new_version, _iso_now(), post_id),
                )
                updated = db.execute(
                    """
                    SELECT p.*, u.display_name AS author_name, u.avatar_symbol AS author_avatar
                    FROM posts p JOIN users u ON u.id = p.author_id
                    WHERE p.id = ?
                    """,
                    (post_id,),
                ).fetchone()
                result = self._serialize_post(db, updated, user_id)
        self._emit('feed', post_id, 'post_visibility_changed', version=result['version'])
        return result

    def delete_post(self, post_id: str, user_id: str) -> dict[str, Any]:
        with closing(self._connect()) as db:
            with db:
                row = db.execute('SELECT * FROM posts WHERE id = ?', (post_id,)).fetchone()
                if not row:
                    raise ServiceError(404, 'not_found', '动态不存在')
                if row['author_id'] != user_id:
                    raise ServiceError(403, 'forbidden', '仅作者可删除动态')
                if row['deleted_at'] is not None:
                    return {'deleted': True, 'postId': post_id, 'version': row['version']}
                new_version = int(row['version']) + 1
                db.execute(
                    'UPDATE posts SET deleted_at = ?, updated_at = ?, version = ? WHERE id = ?',
                    (_iso_now(), _iso_now(), new_version, post_id),
                )
        self._emit('feed', post_id, 'post_deleted', version=new_version)
        return {'deleted': True, 'postId': post_id, 'version': new_version}

    def _require_visible_active_post(self, db: sqlite3.Connection, post_id: str, user_id: str) -> sqlite3.Row:
        row = db.execute('SELECT * FROM posts WHERE id = ?', (post_id,)).fetchone()
        if not row or row['deleted_at'] is not None:
            raise ServiceError(404, 'not_found', '动态不存在或已删除')
        if not self._can_view_post(db, row, user_id):
            raise ServiceError(404, 'not_found', '动态不存在或无权操作')
        return row

    def set_like(self, post_id: str, user_id: str, liked: bool) -> dict[str, Any]:
        with closing(self._connect()) as db:
            with db:
                self._require_visible_active_post(db, post_id, user_id)
                if liked:
                    db.execute(
                        'INSERT OR IGNORE INTO post_likes (post_id, user_id, created_at) VALUES (?, ?, ?)',
                        (post_id, user_id, _iso_now()),
                    )
                else:
                    db.execute('DELETE FROM post_likes WHERE post_id = ? AND user_id = ?', (post_id, user_id))
                count = db.execute('SELECT COUNT(*) FROM post_likes WHERE post_id = ?', (post_id,)).fetchone()[0]
        return {'postId': post_id, 'liked': liked, 'likesCount': count}

    def set_bookmark(self, post_id: str, user_id: str, bookmarked: bool) -> dict[str, Any]:
        with closing(self._connect()) as db:
            with db:
                self._require_visible_active_post(db, post_id, user_id)
                if bookmarked:
                    db.execute(
                        'INSERT OR IGNORE INTO post_bookmarks (post_id, user_id, created_at) VALUES (?, ?, ?)',
                        (post_id, user_id, _iso_now()),
                    )
                else:
                    db.execute('DELETE FROM post_bookmarks WHERE post_id = ? AND user_id = ?', (post_id, user_id))
                count = db.execute('SELECT COUNT(*) FROM post_bookmarks WHERE post_id = ?', (post_id,)).fetchone()[0]
        return {'postId': post_id, 'bookmarked': bookmarked, 'bookmarksCount': count}

    def add_comment(self, post_id: str, user_id: str, text: str) -> dict[str, Any]:
        clean = text.strip()
        if not clean:
            raise ServiceError(422, 'empty_comment', '评论内容不能为空')
        if len(clean) > 500:
            raise ServiceError(422, 'comment_too_long', '评论不能超过 500 字')
        comment_id = f'cmt_{uuid.uuid4().hex}'
        now_iso = _iso_now()
        with closing(self._connect()) as db:
            with db:
                self._require_visible_active_post(db, post_id, user_id)
                db.execute(
                    'INSERT INTO post_comments (id, post_id, author_id, body, created_at) VALUES (?, ?, ?, ?, ?)',
                    (comment_id, post_id, user_id, clean, now_iso),
                )
                author = db.execute('SELECT display_name, avatar_symbol FROM users WHERE id = ?', (user_id,)).fetchone()
        self._emit('feed', post_id, 'comment_created')
        return {
            'id': comment_id,
            'postId': post_id,
            'authorId': user_id,
            'authorName': author['display_name'],
            'authorAvatar': author['avatar_symbol'],
            'text': clean,
            'createdAt': now_iso,
        }

    def list_comments(self, post_id: str, viewer_id: str | None = None) -> list[dict[str, Any]]:
        with closing(self._connect()) as db:
            row = db.execute('SELECT * FROM posts WHERE id = ?', (post_id,)).fetchone()
            if not row or not self._can_view_post(db, row, viewer_id):
                raise ServiceError(404, 'not_found', '动态不存在或无权查看')
            rows = db.execute(
                """
                SELECT c.id, c.post_id, c.author_id, c.body, c.created_at,
                       u.display_name AS author_name, u.avatar_symbol AS author_avatar
                FROM post_comments c
                JOIN users u ON u.id = c.author_id
                WHERE c.post_id = ?
                ORDER BY c.created_at ASC
                """,
                (post_id,),
            ).fetchall()
            result: list[dict[str, Any]] = []
            for item in rows:
                if self._is_blocked(db, viewer_id, item['author_id']):
                    continue
                result.append(
                    {
                        'id': item['id'],
                        'postId': item['post_id'],
                        'authorId': item['author_id'],
                        'authorName': item['author_name'],
                        'authorAvatar': item['author_avatar'],
                        'text': item['body'],
                        'createdAt': item['created_at'],
                    }
                )
            return result

    def set_follow(self, follower_id: str, target_user_id: str, following: bool) -> dict[str, Any]:
        if follower_id == target_user_id:
            raise ServiceError(422, 'cannot_follow_self', '不能关注自己')
        with closing(self._connect()) as db:
            with db:
                exists = db.execute(
                    'SELECT 1 FROM users WHERE id = ? AND deleted_at IS NULL', (target_user_id,)
                ).fetchone()
                if not exists:
                    raise ServiceError(404, 'not_found', '目标用户不存在')
                if following:
                    db.execute(
                        'INSERT OR IGNORE INTO follows (follower_id, followee_id, created_at) VALUES (?, ?, ?)',
                        (follower_id, target_user_id, _iso_now()),
                    )
                else:
                    db.execute(
                        'DELETE FROM follows WHERE follower_id = ? AND followee_id = ?',
                        (follower_id, target_user_id),
                    )
        return {'targetUserId': target_user_id, 'following': following}

    def list_circles(self, viewer_id: str | None = None) -> list[dict[str, Any]]:
        with closing(self._connect()) as db:
            counts = {
                row['circle_id']: row['cnt']
                for row in db.execute(
                    'SELECT circle_id, COUNT(*) AS cnt FROM circle_memberships GROUP BY circle_id'
                ).fetchall()
            }
            joined_set: set[str] = set()
            if viewer_id:
                joined_set = {
                    row['circle_id']
                    for row in db.execute(
                        'SELECT circle_id FROM circle_memberships WHERE user_id = ?', (viewer_id,)
                    ).fetchall()
                }
        return [
            {
                **circle,
                'memberCount': counts.get(circle['id'], 0),
                'joined': circle['id'] in joined_set,
            }
            for circle in CIRCLES
        ]

    def set_circle_membership(self, user_id: str, circle_id: str, joined: bool) -> dict[str, Any]:
        if circle_id not in CIRCLE_IDS:
            raise ServiceError(404, 'not_found', f'未知训练圈子: {circle_id}')
        with closing(self._connect()) as db:
            with db:
                if joined:
                    db.execute(
                        'INSERT OR IGNORE INTO circle_memberships (user_id, circle_id, joined_at) VALUES (?, ?, ?)',
                        (user_id, circle_id, _iso_now()),
                    )
                else:
                    db.execute(
                        'DELETE FROM circle_memberships WHERE user_id = ? AND circle_id = ?',
                        (user_id, circle_id),
                    )
                cnt = db.execute(
                    'SELECT COUNT(*) FROM circle_memberships WHERE circle_id = ?', (circle_id,)
                ).fetchone()[0]
        return {'circleId': circle_id, 'joined': joined, 'memberCount': cnt}

    def create_report(self, reporter_id: str, target_type: str, target_id: str, reason: str) -> dict[str, Any]:
        if target_type not in {'post', 'comment', 'user'}:
            raise ServiceError(422, 'invalid_target', '举报目标仅支持 post / comment / user')
        clean_reason = reason.strip()
        if not clean_reason:
            raise ServiceError(422, 'empty_reason', '请填写举报原因')
        report_id = f'rpt_{uuid.uuid4().hex}'
        now_iso = _iso_now()
        with closing(self._connect()) as db:
            with db:
                db.execute(
                    """
                    INSERT INTO reports (id, reporter_id, target_type, target_id, reason, created_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (report_id, reporter_id, target_type, target_id, clean_reason[:200], now_iso),
                )
        return {'id': report_id, 'accepted': True, 'createdAt': now_iso}

    def set_block(self, blocker_id: str, target_user_id: str, blocked: bool) -> dict[str, Any]:
        if blocker_id == target_user_id:
            raise ServiceError(422, 'cannot_block_self', '不能屏蔽自己')
        with closing(self._connect()) as db:
            with db:
                if blocked:
                    db.execute(
                        'INSERT OR IGNORE INTO blocks (blocker_id, blocked_user_id, created_at) VALUES (?, ?, ?)',
                        (blocker_id, target_user_id, _iso_now()),
                    )
                    db.execute(
                        'DELETE FROM follows WHERE follower_id = ? AND followee_id = ?',
                        (blocker_id, target_user_id),
                    )
                else:
                    db.execute(
                        'DELETE FROM blocks WHERE blocker_id = ? AND blocked_user_id = ?',
                        (blocker_id, target_user_id),
                    )
        return {'targetUserId': target_user_id, 'blocked': blocked}

    def list_blocks(self, user_id: str) -> list[str]:
        with closing(self._connect()) as db:
            rows = db.execute('SELECT blocked_user_id FROM blocks WHERE blocker_id = ?', (user_id,)).fetchall()
            return [row['blocked_user_id'] for row in rows]

    # ------------------------------------------------------------------
    # 知识卡、每日辨误、打卡榜、媒体上传/读取
    # ------------------------------------------------------------------

    def list_knowledge(self, category: str | None = None) -> list[dict[str, Any]]:
        if not category:
            return [dict(item) for item in KNOWLEDGE_CARDS]
        return [dict(item) for item in KNOWLEDGE_CARDS if item['category'] == category]

    def get_today_quiz(self, local_date: str, viewer_id: str | None = None) -> dict[str, Any]:
        # 基于日期稳定映射到 1..8 天（每日 3 题）
        try:
            ordinal = datetime.strptime(local_date, '%Y-%m-%d').date().toordinal()
        except ValueError as exc:
            raise ServiceError(422, 'invalid_date', 'localDate 须为 YYYY-MM-DD') from exc
        day_index = (ordinal % 8) + 1
        questions = [dict(q) for q in QUIZ_BANK if q['dayIndex'] == day_index]
        answered: dict[str, dict[str, Any]] = {}
        if viewer_id:
            with closing(self._connect()) as db:
                rows = db.execute(
                    'SELECT quiz_id, selected_index, is_correct, xp_awarded FROM quiz_submissions WHERE user_id = ? AND local_date = ?',
                    (viewer_id, local_date),
                ).fetchall()
                for r in rows:
                    answered[r['quiz_id']] = {
                        'selectedIndex': r['selected_index'],
                        'isCorrect': bool(r['is_correct']),
                        'xpAwarded': r['xp_awarded'],
                    }
        for q in questions:
            q['submission'] = answered.get(q['quizId'])
        return {'localDate': local_date, 'dayIndex': day_index, 'questions': questions}

    def submit_quiz_answer(self, user_id: str, quiz_id: str, local_date: str, selected_index: int) -> dict[str, Any]:
        try:
            datetime.strptime(local_date, '%Y-%m-%d')
        except ValueError as exc:
            raise ServiceError(422, 'invalid_date', 'localDate 须为 YYYY-MM-DD') from exc
        quiz = next((q for q in QUIZ_BANK if q['quizId'] == quiz_id), None)
        if not quiz:
            raise ServiceError(404, 'not_found', f'未知辨误题: {quiz_id}')
        if selected_index < 0 or selected_index >= len(quiz['options']):
            raise ServiceError(422, 'invalid_option', '选项索引越界')

        is_correct = selected_index == quiz['correctIndex']
        xp = int(quiz['xpReward']) if is_correct else 0

        with closing(self._connect()) as db:
            with db:
                existing = db.execute(
                    """
                    SELECT selected_index, is_correct, xp_awarded
                    FROM quiz_submissions
                    WHERE user_id = ? AND quiz_id = ? AND local_date = ?
                    """,
                    (user_id, quiz_id, local_date),
                ).fetchone()
                if existing:
                    return {
                        'quizId': quiz_id,
                        'localDate': local_date,
                        'isCorrect': bool(existing['is_correct']),
                        'xpAwarded': 0,
                        'alreadySubmitted': True,
                        'explanation': quiz['explanation'],
                    }
                # 每日上限 3 题
                today_count = db.execute(
                    'SELECT COUNT(*) FROM quiz_submissions WHERE user_id = ? AND local_date = ?',
                    (user_id, local_date),
                ).fetchone()[0]
                if today_count >= 3:
                    raise ServiceError(429, 'daily_quiz_limit', '今日 3 题辨误上限已满')
                db.execute(
                    """
                    INSERT INTO quiz_submissions (
                        user_id, quiz_id, local_date, selected_index, is_correct, xp_awarded, created_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    (user_id, quiz_id, local_date, selected_index, 1 if is_correct else 0, xp, _iso_now()),
                )
        return {
            'quizId': quiz_id,
            'localDate': local_date,
            'isCorrect': is_correct,
            'xpAwarded': xp,
            'alreadySubmitted': False,
            'explanation': quiz['explanation'],
        }

    def checkin_leaderboard(self, user_id: str, scope: str, local_date: str, score: int = 1) -> dict[str, Any]:
        if scope not in {'global', 'friends'} and scope not in CIRCLE_IDS:
            raise ServiceError(422, 'invalid_scope', '无效榜单 scope')
        try:
            datetime.strptime(local_date, '%Y-%m-%d')
        except ValueError as exc:
            raise ServiceError(422, 'invalid_date', 'localDate 须为 YYYY-MM-DD') from exc
        safe_score = max(1, min(int(score), 100))
        with closing(self._connect()) as db:
            with db:
                cur = db.execute(
                    """
                    INSERT OR IGNORE INTO leaderboard_checkins (scope, user_id, local_date, score, created_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    (scope, user_id, local_date, safe_score, _iso_now()),
                )
                duplicate = cur.rowcount == 0
        return {'scope': scope, 'localDate': local_date, 'accepted': not duplicate, 'duplicate': duplicate}

    def get_leaderboard(self, scope: str = 'global', limit: int = 20) -> list[dict[str, Any]]:
        safe_limit = max(1, min(int(limit), 50))
        with closing(self._connect()) as db:
            rows = db.execute(
                """
                SELECT c.user_id, u.display_name, u.avatar_symbol,
                       COUNT(*) AS days_checked, SUM(c.score) AS total_score
                FROM leaderboard_checkins c
                JOIN users u ON u.id = c.user_id
                WHERE c.scope = ? AND u.deleted_at IS NULL
                GROUP BY c.user_id
                ORDER BY total_score DESC, days_checked DESC, u.created_at ASC
                LIMIT ?
                """,
                (scope, safe_limit),
            ).fetchall()
            return [
                {
                    'rank': idx + 1,
                    'userId': row['user_id'],
                    'displayName': row['display_name'],
                    'avatarSymbol': row['avatar_symbol'],
                    'daysChecked': row['days_checked'],
                    'totalScore': row['total_score'],
                }
                for idx, row in enumerate(rows)
            ]

    def store_media(self, owner_id: str, content_type: str, data: bytes) -> dict[str, Any]:
        clean_type = content_type.split(';', 1)[0].strip().lower()
        if clean_type not in ALLOWED_MEDIA_TYPES:
            raise ServiceError(415, 'unsupported_media_type', f'不支持的媒体类型: {clean_type}')
        if not data or len(data) > MAX_MEDIA_BYTES:
            raise ServiceError(413, 'media_too_large', '媒体为空或超过 10 MB 限制')
        ext_map = {
            'image/jpeg': '.jpg',
            'image/png': '.png',
            'image/webp': '.webp',
            'image/heic': '.heic',
            'video/mp4': '.mp4',
            'audio/mp4': '.m4a',
            'audio/m4a': '.m4a',
        }
        media_id = f'med_{uuid.uuid4().hex}'
        file_name = f'{media_id}{ext_map[clean_type]}'
        target = self.media_dir / file_name
        tmp = self.media_dir / f'.{file_name}.tmp'
        tmp.write_bytes(data)
        os.replace(tmp, target)
        with closing(self._connect()) as db:
            with db:
                db.execute(
                    """
                    INSERT INTO media_blobs (id, owner_id, content_type, size_bytes, file_name, created_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (media_id, owner_id, clean_type, len(data), file_name, _iso_now()),
                )
        return {
            'mediaId': media_id,
            'contentType': clean_type,
            'sizeBytes': len(data),
            'url': f'/v1/media/{media_id}',
        }

    def load_media(self, media_id: str) -> tuple[str, bytes]:
        with closing(self._connect()) as db:
            row = db.execute(
                'SELECT content_type, file_name FROM media_blobs WHERE id = ?',
                (media_id,),
            ).fetchone()
            if not row:
                raise ServiceError(404, 'not_found', '媒体资源不存在')
            target = self.media_dir / row['file_name']
            if not target.exists():
                raise ServiceError(404, 'not_found', '媒体文件已缺失')
            return row['content_type'], target.read_bytes()

    # ------------------------------------------------------------------
    # P2-4: 好友申请与 5 类富媒体私聊
    # ------------------------------------------------------------------

    @staticmethod
    def _ordered_pair(user_a: str, user_b: str) -> tuple[str, str]:
        return (user_a, user_b) if user_a < user_b else (user_b, user_a)

    def send_friend_request(self, sender_id: str, receiver_id: str, message: str = '') -> dict[str, Any]:
        if sender_id == receiver_id:
            raise ServiceError(422, 'cannot_add_self', '不能向自己发送好友申请')
        clean_msg = message.strip()[:200]
        with closing(self._connect()) as db:
            with db:
                target = db.execute(
                    'SELECT id, display_name, avatar_symbol FROM users WHERE id = ? AND deleted_at IS NULL',
                    (receiver_id,),
                ).fetchone()
                if not target:
                    raise ServiceError(404, 'not_found', '目标用户不存在')
                if self._is_blocked(db, receiver_id, sender_id):
                    raise ServiceError(403, 'blocked', '对方已屏蔽你的消息')
                if self._are_friends(db, sender_id, receiver_id):
                    raise ServiceError(409, 'already_friends', '你们已经是好友')
                pending = db.execute(
                    """
                    SELECT * FROM friend_requests
                    WHERE sender_id = ? AND receiver_id = ? AND status = 'pending'
                    """,
                    (sender_id, receiver_id),
                ).fetchone()
                if pending:
                    return {
                        'id': pending['id'],
                        'senderId': pending['sender_id'],
                        'receiverId': pending['receiver_id'],
                        'message': pending['message'],
                        'status': pending['status'],
                        'seen': bool(pending['seen']),
                        'createdAt': pending['created_at'],
                    }
                req_id = f'fr_{uuid.uuid4().hex}'
                now_iso = _iso_now()
                db.execute(
                    """
                    INSERT INTO friend_requests (id, sender_id, receiver_id, message, status, seen, created_at)
                    VALUES (?, ?, ?, ?, 'pending', 0, ?)
                    """,
                    (req_id, sender_id, receiver_id, clean_msg, now_iso),
                )
        self._emit('chat', req_id, 'friend_request_received', recipients=[receiver_id])
        return {
            'id': req_id,
            'senderId': sender_id,
            'receiverId': receiver_id,
            'message': clean_msg,
            'status': 'pending',
            'seen': False,
            'createdAt': now_iso,
        }

    def list_friend_requests(self, user_id: str) -> dict[str, Any]:
        with closing(self._connect()) as db:
            rows = db.execute(
                """
                SELECT fr.*, u.display_name AS sender_name, u.avatar_symbol AS sender_avatar
                FROM friend_requests fr
                JOIN users u ON u.id = fr.sender_id
                WHERE fr.receiver_id = ? AND u.deleted_at IS NULL
                ORDER BY fr.created_at DESC
                """,
                (user_id,),
            ).fetchall()
            items = [
                {
                    'id': row['id'],
                    'senderId': row['sender_id'],
                    'senderName': row['sender_name'],
                    'senderAvatar': row['sender_avatar'],
                    'message': row['message'],
                    'status': row['status'],
                    'seen': bool(row['seen']),
                    'createdAt': row['created_at'],
                }
                for row in rows
            ]
            unseen_count = sum(1 for item in items if item['status'] == 'pending' and not item['seen'])
        return {'items': items, 'unseenCount': unseen_count}

    def mark_friend_requests_seen(self, user_id: str) -> dict[str, Any]:
        with closing(self._connect()) as db:
            with db:
                db.execute(
                    "UPDATE friend_requests SET seen = 1 WHERE receiver_id = ? AND seen = 0",
                    (user_id,),
                )
        return {'unseenCount': 0}

    def respond_friend_request(self, user_id: str, request_id: str, action: str) -> dict[str, Any]:
        if action not in {'accept', 'decline'}:
            raise ServiceError(422, 'invalid_action', 'action 必须是 accept 或 decline')
        now_iso = _iso_now()
        conversation_id: str | None = None
        sender_id: str | None = None

        with closing(self._connect()) as db:
            with db:
                req = db.execute('SELECT * FROM friend_requests WHERE id = ?', (request_id,)).fetchone()
                if not req:
                    raise ServiceError(404, 'not_found', '好友申请不存在')
                if req['receiver_id'] != user_id:
                    raise ServiceError(403, 'forbidden', '仅接收者可处理该好友申请')
                if req['status'] != 'pending':
                    raise ServiceError(409, 'already_handled', '该好友申请已处理')

                sender_id = req['sender_id']
                new_status = 'accepted' if action == 'accept' else 'declined'
                db.execute(
                    'UPDATE friend_requests SET status = ?, seen = 1, responded_at = ? WHERE id = ?',
                    (new_status, now_iso, request_id),
                )

                if action == 'accept':
                    db.execute(
                        'INSERT OR IGNORE INTO friendships (user_id, friend_id, created_at) VALUES (?, ?, ?)',
                        (user_id, sender_id, now_iso),
                    )
                    db.execute(
                        'INSERT OR IGNORE INTO friendships (user_id, friend_id, created_at) VALUES (?, ?, ?)',
                        (sender_id, user_id, now_iso),
                    )
                    user_a, user_b = self._ordered_pair(user_id, sender_id)
                    existing_conv = db.execute(
                        'SELECT id FROM conversations WHERE user_a = ? AND user_b = ?',
                        (user_a, user_b),
                    ).fetchone()
                    if existing_conv:
                        conversation_id = existing_conv['id']
                    else:
                        conversation_id = f'conv_{uuid.uuid4().hex}'
                        db.execute(
                            'INSERT INTO conversations (id, user_a, user_b, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
                            (conversation_id, user_a, user_b, now_iso, now_iso),
                        )
                    # 把验证消息写入会话首条消息，还原前端体验
                    intro_text = req['message'] or '已通过好友申请，可以开始聊训练啦'
                    db.execute(
                        """
                        INSERT INTO chat_messages (id, conversation_id, sender_id, kind, payload_json, created_at)
                        VALUES (?, ?, ?, 'text', ?, ?)
                        """,
                        (
                            f'msg_{uuid.uuid4().hex}',
                            conversation_id,
                            sender_id,
                            json.dumps({'text': intro_text}, ensure_ascii=False),
                            now_iso,
                        ),
                    )

        if sender_id and action == 'accept' and conversation_id:
            self._emit('chat', conversation_id, 'friend_request_accepted', recipients=[sender_id, user_id])
        return {'id': request_id, 'status': new_status, 'conversationId': conversation_id}

    def _require_conversation_participant(self, db: sqlite3.Connection, conversation_id: str, user_id: str) -> sqlite3.Row:
        conv = db.execute('SELECT * FROM conversations WHERE id = ?', (conversation_id,)).fetchone()
        if not conv:
            raise ServiceError(404, 'not_found', '会话不存在')
        if user_id not in (conv['user_a'], conv['user_b']):
            raise ServiceError(403, 'forbidden', '非该会话成员，无权访问')
        other_id = conv['user_b'] if conv['user_a'] == user_id else conv['user_a']
        if not self._are_friends(db, user_id, other_id):
            raise ServiceError(403, 'not_friends', '仅互为好友的用户可收发私聊消息')
        return conv

    def list_conversations(self, user_id: str) -> list[dict[str, Any]]:
        with closing(self._connect()) as db:
            rows = db.execute(
                """
                SELECT * FROM conversations
                WHERE user_a = ? OR user_b = ?
                ORDER BY updated_at DESC
                """,
                (user_id, user_id),
            ).fetchall()
            result: list[dict[str, Any]] = []
            for conv in rows:
                peer_id = conv['user_b'] if conv['user_a'] == user_id else conv['user_a']
                peer = db.execute(
                    'SELECT id, display_name, avatar_symbol FROM users WHERE id = ? AND deleted_at IS NULL',
                    (peer_id,),
                ).fetchone()
                if not peer:
                    continue
                last_msg = db.execute(
                    """
                    SELECT id, sender_id, kind, payload_json, created_at
                    FROM chat_messages
                    WHERE conversation_id = ?
                    ORDER BY created_at DESC, id DESC
                    LIMIT 1
                    """,
                    (conv['id'],),
                ).fetchone()
                read_row = db.execute(
                    'SELECT last_read_at FROM conversation_reads WHERE conversation_id = ? AND user_id = ?',
                    (conv['id'], user_id),
                ).fetchone()
                last_read_at = read_row['last_read_at'] if read_row else ''
                unread_count = db.execute(
                    """
                    SELECT COUNT(*) FROM chat_messages
                    WHERE conversation_id = ? AND sender_id != ? AND created_at > ?
                    """,
                    (conv['id'], user_id, last_read_at),
                ).fetchone()[0]
                result.append(
                    {
                        'id': conv['id'],
                        'peer': {
                            'id': peer['id'],
                            'displayName': peer['display_name'],
                            'avatarSymbol': peer['avatar_symbol'],
                        },
                        'unreadCount': unread_count,
                        'updatedAt': conv['updated_at'],
                        'lastMessage': (
                            {
                                'id': last_msg['id'],
                                'senderId': last_msg['sender_id'],
                                'kind': last_msg['kind'],
                                'payload': _safe_json_loads(last_msg['payload_json'], {}),
                                'createdAt': last_msg['created_at'],
                            }
                            if last_msg
                            else None
                        ),
                    }
                )
            return result

    def list_messages(self, conversation_id: str, user_id: str, limit: int = 50) -> list[dict[str, Any]]:
        safe_limit = max(1, min(int(limit), 100))
        with closing(self._connect()) as db:
            self._require_conversation_participant(db, conversation_id, user_id)
            rows = db.execute(
                """
                SELECT id, conversation_id, sender_id, kind, payload_json, created_at
                FROM chat_messages
                WHERE conversation_id = ?
                ORDER BY created_at ASC, id ASC
                LIMIT ?
                """,
                (conversation_id, safe_limit),
            ).fetchall()
            return [
                {
                    'id': row['id'],
                    'conversationId': row['conversation_id'],
                    'senderId': row['sender_id'],
                    'kind': row['kind'],
                    'payload': _safe_json_loads(row['payload_json'], {}),
                    'createdAt': row['created_at'],
                }
                for row in rows
            ]

    def _validate_chat_payload(self, kind: str, payload: dict[str, Any]) -> dict[str, Any]:
        if kind not in ALLOWED_CHAT_KINDS:
            raise ServiceError(422, 'invalid_message_kind', '消息类型仅支持 text / image / video / voice / location')
        _scan_forbidden_keys(payload)
        if kind == 'text':
            text = str(payload.get('text', '')).strip()
            if not text:
                raise ServiceError(422, 'empty_message', '文字消息不能为空')
            return {'text': text[:2000]}
        if kind == 'image':
            media_id = str(payload.get('mediaId', '')).strip()
            if not media_id:
                raise ServiceError(422, 'missing_media', '图片消息缺少 mediaId')
            return {'mediaId': media_id, 'caption': str(payload.get('caption', '')).strip()[:200]}
        if kind == 'video':
            media_id = str(payload.get('mediaId', '')).strip()
            if not media_id:
                raise ServiceError(422, 'missing_media', '视频消息缺少 mediaId')
            return {
                'mediaId': media_id,
                'thumbnailMediaId': str(payload.get('thumbnailMediaId', '')).strip() or None,
                'durationSeconds': max(1, int(payload.get('durationSeconds', 1))),
            }
        if kind == 'voice':
            seconds = int(payload.get('seconds', 0))
            if seconds <= 0 or seconds > 300:
                raise ServiceError(422, 'invalid_voice_duration', '语音时长需在 1–300 秒内')
            return {
                'seconds': seconds,
                'mediaId': str(payload.get('mediaId', '')).strip() or None,
            }
        # location
        name = str(payload.get('name', '')).strip()
        address = str(payload.get('address', '')).strip()
        if not name:
            raise ServiceError(422, 'invalid_location', '定位消息缺少地点名称')
        clean_loc: dict[str, Any] = {'name': name[:120], 'address': address[:240]}
        if 'latitude' in payload and 'longitude' in payload:
            clean_loc['latitude'] = float(payload['latitude'])
            clean_loc['longitude'] = float(payload['longitude'])
        return clean_loc

    def send_message(self, conversation_id: str, sender_id: str, kind: str, payload: dict[str, Any]) -> dict[str, Any]:
        clean_payload = self._validate_chat_payload(kind, payload)
        msg_id = f'msg_{uuid.uuid4().hex}'
        now_iso = _iso_now()
        with closing(self._connect()) as db:
            with db:
                conv = self._require_conversation_participant(db, conversation_id, sender_id)
                peer_id = conv['user_b'] if conv['user_a'] == sender_id else conv['user_a']
                db.execute(
                    """
                    INSERT INTO chat_messages (id, conversation_id, sender_id, kind, payload_json, created_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (msg_id, conversation_id, sender_id, kind, json.dumps(clean_payload, ensure_ascii=False), now_iso),
                )
                db.execute('UPDATE conversations SET updated_at = ? WHERE id = ?', (now_iso, conversation_id))
        self._emit('chat', conversation_id, 'chat_message_created', recipients=[sender_id, peer_id])
        return {
            'id': msg_id,
            'conversationId': conversation_id,
            'senderId': sender_id,
            'kind': kind,
            'payload': clean_payload,
            'createdAt': now_iso,
        }

    def mark_conversation_read(self, conversation_id: str, user_id: str) -> dict[str, Any]:
        now_iso = _iso_now()
        with closing(self._connect()) as db:
            with db:
                self._require_conversation_participant(db, conversation_id, user_id)
                db.execute(
                    """
                    INSERT INTO conversation_reads (conversation_id, user_id, last_read_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(conversation_id, user_id) DO UPDATE SET last_read_at = excluded.last_read_at
                    """,
                    (conversation_id, user_id, now_iso),
                )
        return {'conversationId': conversation_id, 'unreadCount': 0, 'readAt': now_iso}
