"""受控安装的自动会话与独立合成测试邀请。"""
import hashlib
import re
import secrets
import time
from contextlib import closing
from pathlib import Path

from services.community.service import CommunityService, ServiceError, _hash_password, _iso_now
from services.community.store import initialize


def identity(root: Path):
    path = root / 'community/community.sqlite'
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    initialize(path)
    service = CommunityService(path)
    with closing(service._connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS lan_installs (
                digest TEXT PRIMARY KEY, expires INTEGER NOT NULL);
            CREATE TABLE IF NOT EXISTS lan_accounts (
                installation TEXT NOT NULL REFERENCES lan_installs(digest),
                account_hash TEXT NOT NULL, member TEXT UNIQUE NOT NULL REFERENCES users(id),
                PRIMARY KEY (installation, account_hash));
            CREATE TABLE IF NOT EXISTS lan_members (
                alias TEXT PRIMARY KEY, member TEXT UNIQUE NOT NULL REFERENCES users(id));
            CREATE TABLE IF NOT EXISTS lan_invites (
                digest TEXT PRIMARY KEY, member TEXT NOT NULL REFERENCES users(id), expires INTEGER NOT NULL);
        """)
    return service


def create_member(root: Path, alias: str):
    if not re.fullmatch(r'qa-[a-z0-9-]{1,20}', alias):
        raise ValueError('请指定 qa- 开头的合成成员')
    service = identity(root)
    with closing(service._connect()) as db, db:
        if db.execute('SELECT member FROM lan_members WHERE alias=?', (alias,)).fetchone():
            return
        account = service.register(secrets.token_hex(16) + '@example.invalid',
                                   secrets.token_urlsafe(32), display_name=alias)
        service.logout(account['tokens']['accessToken'])
        db.execute('INSERT INTO lan_members VALUES (?, ?)', (alias, account['user']['id']))


def issue_invite(root: Path, member: str) -> str:
    service = identity(root)
    code = secrets.token_urlsafe(32)
    with closing(service._connect()) as db, db:
        row = db.execute('SELECT member FROM lan_members WHERE alias=?', (member,)).fetchone()
        if not row:
            raise ValueError('请先创建合成成员')
        db.execute('DELETE FROM lan_invites WHERE expires<=?', (time.time(),))
        db.execute('INSERT INTO lan_invites VALUES (?,?,?)',
                   (hashlib.sha256(code.encode()).hexdigest(), row[0], int(time.time()) + 1800))
    return code


def activate(service, code):
    if not isinstance(code, str) or not re.fullmatch(r'[A-Za-z0-9_-]{43}', code):
        raise ServiceError(401, 'activation', '请重新配对 Mac')
    with closing(service._connect()) as db, db:
        row = db.execute('DELETE FROM lan_invites WHERE digest=? AND expires>? RETURNING member',
                         (hashlib.sha256(code.encode()).hexdigest(), time.time())).fetchone()
        if not row:
            raise ServiceError(401, 'activation', '邀请已过期或已使用')
        user = db.execute('SELECT * FROM users WHERE id=? AND deleted_at IS NULL', (row[0],)).fetchone()
        if not user:
            raise ServiceError(401, 'activation', '成员已失效')
        return service._issue_session(db, user)


def provision(root: Path) -> str:
    """每次安装独立授权，不能作为业务访问令牌。"""
    service = identity(root)
    grant = secrets.token_urlsafe(32)
    with closing(service._connect()) as db, db:
        db.execute('INSERT INTO lan_installs VALUES (?, ?)',
                   (hashlib.sha256(grant.encode()).hexdigest(), int(time.time()) + 29 * 86400))
    return grant


def device_session(service, grant, account):
    if not (isinstance(grant, str) and re.fullmatch(r'[A-Za-z0-9_-]{43}', grant)
            and isinstance(account, str) and re.fullmatch(r'[0-9a-f]{64}', account)):
        raise ServiceError(401, 'credentials', '无法验证设备')
    installation = hashlib.sha256(grant.encode()).hexdigest()
    key = hashlib.sha256(account.encode()).hexdigest()
    with closing(service._connect()) as db, db:
        db.execute('BEGIN IMMEDIATE')
        if not db.execute('SELECT 1 FROM lan_installs WHERE digest=? AND expires>?',
                          (installation, time.time())).fetchone():
            raise ServiceError(401, 'credentials', '设备授权已失效')
        binding = db.execute('SELECT member FROM lan_accounts WHERE installation=? AND account_hash=?',
                             (installation, key)).fetchone()
        if binding:
            member = binding[0]
        else:
            if db.execute('SELECT COUNT(*) FROM lan_accounts WHERE installation=?',
                          (installation,)).fetchone()[0] >= 16:
                raise ServiceError(403, 'capacity', '设备账号已达上限')
            # 设备凭据只绑定新主体，绝不按本地声明的用户名或邮箱接管既有账号。
            member = 'usr_' + secrets.token_hex(16)
            salt, password_hash = _hash_password(secrets.token_urlsafe(32))
            db.execute('INSERT INTO users (id, email, display_name, password_salt, password_hash, created_at) '
                       'VALUES (?, ?, ?, ?, ?, ?)', (member, secrets.token_hex(16) + '@example.invalid',
                                                    'Lymma 用户', salt, password_hash, _iso_now()))
            db.execute('INSERT INTO lan_accounts VALUES (?, ?, ?)', (installation, key, member))
        user = db.execute('SELECT * FROM users WHERE id=? AND deleted_at IS NULL', (member,)).fetchone()
        if user is None:
            raise ServiceError(401, 'credentials', '账号已失效')
        return service._issue_session(db, user)
