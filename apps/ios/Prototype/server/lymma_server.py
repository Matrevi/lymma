#!/usr/bin/env python3
"""Lymma 社区服务器：用本机 Mac 做服务器，iPhone App 通过局域网访问。

只用 Python 标准库（http.server + sqlite3），不需要安装任何依赖。
数据都在 server/data/：lymma.db（SQLite）和 media/（图片）。

接口（JSON，除注册与健康检查外都需要请求头 Authorization: Bearer <token>）：
  GET  /api/health                         服务状态
  POST /api/register {name}                注册，返回 user + token
  GET  /api/me     PATCH /api/me           我的资料（昵称、体重 kg、身高、简介…）
  GET  /api/users/<id>                     他人资料（好友可见更多）
  GET  /api/presets                        内置器械动作库
  GET/POST /api/exercises                  我的器械动作（名称、器械、肌群、常用重量 kg、次数、组数）
  PATCH/DELETE /api/exercises/<id>
  GET/POST /api/exercises/<id>/logs        训练记录（重量 kg × 次数 × 组数）
  GET/POST /api/standards                  标准动作（手表录下的一次动作：三维轨迹、行程、峰速…）
  GET/DELETE /api/standards/<id>
  GET/POST/DELETE /api/friends             好友（用好友码互加）
  GET  /api/feed?before=<时间>              朋友圈（自己 + 好友）
  POST /api/posts   DELETE /api/posts/<id>
  POST /api/posts/<id>/like                点赞 / 取消
  POST /api/posts/<id>/comments            评论
  POST /api/media                          上传图片（请求体为 JPEG/PNG 原始数据），返回 /media/<文件名>
  GET  /media/<文件名>
"""

from __future__ import annotations

import argparse
import json
import os
import re
import secrets
import sqlite3
import string
import sys
import threading
import time
import traceback
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

VERSION = "1.0"
ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data"
MEDIA = DATA / "media"
MAX_JSON = 4 * 1024 * 1024
MAX_MEDIA = 10 * 1024 * 1024

SCHEMA = """
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS users (
    id TEXT PRIMARY KEY,
    token TEXT NOT NULL UNIQUE,
    friend_code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    avatar TEXT NOT NULL DEFAULT '💪',
    bio TEXT NOT NULL DEFAULT '',
    gender TEXT NOT NULL DEFAULT '',
    birth_year INTEGER,
    height_cm REAL,
    body_weight_kg REAL,
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS exercises (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    equipment TEXT NOT NULL DEFAULT '',
    muscle TEXT NOT NULL DEFAULT '',
    default_kg REAL,
    default_reps INTEGER,
    default_sets INTEGER,
    notes TEXT NOT NULL DEFAULT '',
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS exercises_user ON exercises(user_id);
CREATE TABLE IF NOT EXISTS exercise_logs (
    id TEXT PRIMARY KEY,
    exercise_id TEXT NOT NULL REFERENCES exercises(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kg REAL NOT NULL DEFAULT 0,
    reps INTEGER NOT NULL DEFAULT 0,
    sets INTEGER NOT NULL DEFAULT 1,
    session_id TEXT,
    notes TEXT NOT NULL DEFAULT '',
    performed_at REAL NOT NULL,
    created_at REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS logs_exercise ON exercise_logs(exercise_id, performed_at DESC);
CREATE TABLE IF NOT EXISTS standards (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    exercise_id TEXT REFERENCES exercises(id) ON DELETE SET NULL,
    name TEXT NOT NULL,
    kg REAL,
    data TEXT NOT NULL,
    created_at REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS standards_user ON standards(user_id, exercise_id);
CREATE TABLE IF NOT EXISTS friends (
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    friend_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at REAL NOT NULL,
    PRIMARY KEY (user_id, friend_id)
);
CREATE TABLE IF NOT EXISTS posts (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    text TEXT NOT NULL DEFAULT '',
    images TEXT NOT NULL DEFAULT '[]',
    workout TEXT,
    standard_id TEXT REFERENCES standards(id) ON DELETE SET NULL,
    created_at REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS posts_time ON posts(created_at DESC);
CREATE TABLE IF NOT EXISTS likes (
    post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at REAL NOT NULL,
    PRIMARY KEY (post_id, user_id)
);
CREATE TABLE IF NOT EXISTS comments (
    id TEXT PRIMARY KEY,
    post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    text TEXT NOT NULL,
    created_at REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS comments_post ON comments(post_id, created_at);
"""

# 内置器械动作库（名称, 器械, 主要肌群）
PRESETS = [
    ("杠铃卧推", "杠铃", "胸"), ("上斜哑铃卧推", "哑铃", "胸"), ("器械夹胸", "固定器械", "胸"), ("双杠臂屈伸", "自重", "胸 / 三头"),
    ("杠铃深蹲", "杠铃", "腿"), ("腿举", "固定器械", "腿"), ("腿屈伸", "固定器械", "股四头"), ("腿弯举", "固定器械", "腘绳肌"),
    ("罗马尼亚硬拉", "杠铃", "腘绳肌 / 臀"), ("传统硬拉", "杠铃", "背 / 腿"), ("臀推", "杠铃", "臀"),
    ("引体向上", "自重", "背"), ("高位下拉", "绳索", "背"), ("坐姿划船", "绳索", "背"), ("杠铃划船", "杠铃", "背"), ("单臂哑铃划船", "哑铃", "背"),
    ("站姿推举", "杠铃", "肩"), ("哑铃推肩", "哑铃", "肩"), ("哑铃侧平举", "哑铃", "三角肌中束"), ("面拉", "绳索", "三角肌后束"),
    ("杠铃弯举", "杠铃", "二头"), ("哑铃弯举", "哑铃", "二头"), ("锤式弯举", "哑铃", "肱肌"),
    ("绳索下压", "绳索", "三头"), ("仰卧臂屈伸", "杠铃", "三头"),
    ("壶铃摇摆", "壶铃", "臀 / 核心"), ("药球砸地", "药球", "全身爆发"), ("卷腹", "自重", "核心"),
]

PROFILE_FIELDS = {"name": str, "avatar": str, "bio": str, "gender": str, "birth_year": int, "height_cm": float, "body_weight_kg": float}
EXERCISE_FIELDS = {"name": str, "equipment": str, "muscle": str, "default_kg": float, "default_reps": int, "default_sets": int, "notes": str}


def now() -> float:
    return time.time()


def new_id() -> str:
    return secrets.token_hex(8)


class ApiError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


class Store:
    """SQLite 存储。每个线程一个连接，写操作串行。"""

    def __init__(self, path: Path):
        self.path = path
        self.local = threading.local()
        self.write_lock = threading.Lock()
        with self.conn() as c:
            c.executescript(SCHEMA)

    def conn(self) -> sqlite3.Connection:
        c = getattr(self.local, "c", None)
        if c is None:
            c = sqlite3.connect(self.path, timeout=10, isolation_level=None)
            c.row_factory = sqlite3.Row
            c.execute("PRAGMA foreign_keys = ON")
            self.local.c = c
        return c

    def q(self, sql: str, *args) -> list[sqlite3.Row]:
        return self.conn().execute(sql, args).fetchall()

    def one(self, sql: str, *args) -> sqlite3.Row | None:
        return self.conn().execute(sql, args).fetchone()

    def run(self, sql: str, *args) -> int:
        with self.write_lock:
            return self.conn().execute(sql, args).rowcount

    def tx(self, statements: list[tuple]) -> None:
        with self.write_lock:
            c = self.conn()
            c.execute("BEGIN")
            try:
                for sql, *args in statements:
                    c.execute(sql, args)
                c.execute("COMMIT")
            except Exception:
                c.execute("ROLLBACK")
                raise


# ---------- 数据整形 ----------

def clean_fields(body: dict, spec: dict, partial: bool) -> dict:
    out = {}
    for k, typ in spec.items():
        if k not in body:
            continue
        v = body[k]
        if v is None or v == "":
            if typ is str:
                out[k] = ""
            else:
                out[k] = None
            continue
        try:
            v = typ(v)
        except (TypeError, ValueError):
            raise ApiError(400, f"字段 {k} 格式不对")
        if typ is str:
            v = v.strip()[:500]
        if typ is float and not (0 <= v < 10000):
            raise ApiError(400, f"字段 {k} 超出范围")
        out[k] = v
    if not partial and "name" in spec and not out.get("name"):
        raise ApiError(400, "名称不能为空")
    if "name" in out and not out["name"]:
        raise ApiError(400, "名称不能为空")
    return out


def user_public(r: sqlite3.Row, full: bool = False) -> dict:
    d = {"id": r["id"], "name": r["name"], "avatar": r["avatar"], "bio": r["bio"]}
    if full:
        d.update({k: r[k] for k in ("friend_code", "gender", "birth_year", "height_cm", "body_weight_kg", "created_at")})
    return d


def exercise_dict(r: sqlite3.Row, store: Store) -> dict:
    d = dict(r)
    best = store.one("SELECT MAX(kg) AS kg FROM exercise_logs WHERE exercise_id = ?", r["id"])
    last = store.one("SELECT kg, reps, sets, performed_at FROM exercise_logs WHERE exercise_id = ? ORDER BY performed_at DESC LIMIT 1", r["id"])
    d["best_kg"] = best["kg"] if best else None
    d["last_log"] = dict(last) if last else None
    d["standard_count"] = store.one("SELECT COUNT(*) AS n FROM standards WHERE exercise_id = ?", r["id"])["n"]
    return d


def standard_dict(r: sqlite3.Row, with_data: bool) -> dict:
    d = {k: r[k] for k in ("id", "user_id", "exercise_id", "name", "kg", "created_at")}
    data = json.loads(r["data"])
    # 摘要指标总是返回；三维轨迹点只在详情里返回
    d["metrics"] = {k: v for k, v in data.items() if isinstance(v, (int, float)) and not isinstance(v, bool)}
    d["source"] = data.get("source")
    if with_data:
        d["trajectory"] = data.get("trajectory", [])
        d["axis"] = data.get("axis")
        d["velocity"] = data.get("velocity", [])
    return d


# ---------- HTTP ----------

ROUTES: list[tuple[str, re.Pattern, str, bool]] = []


def route(method: str, pattern: str, auth: bool = True):
    def deco(fn):
        ROUTES.append((method, re.compile("^" + pattern + "$"), fn.__name__, auth))
        return fn
    return deco


class Handler(BaseHTTPRequestHandler):
    server_version = "Lymma/" + VERSION
    store: Store

    # 日志用中文、单行
    def log_message(self, fmt, *args):
        sys.stderr.write("[%s] %s %s\n" % (time.strftime("%H:%M:%S"), self.address_string(), fmt % args))

    def do_GET(self): self.dispatch("GET")
    def do_POST(self): self.dispatch("POST")
    def do_PATCH(self): self.dispatch("PATCH")
    def do_DELETE(self): self.dispatch("DELETE")

    def dispatch(self, method: str):
        url = urlparse(self.path)
        self.query = {k: v[-1] for k, v in parse_qs(url.query).items()}
        try:
            if method == "GET" and url.path.startswith("/media/"):
                return self.serve_media(url.path[len("/media/"):])
            if method == "GET" and url.path in ("/", "/index.html"):
                return self.send_text(self.status_page(), "text/html; charset=utf-8")
            for m, pat, name, auth in ROUTES:
                if m != method:
                    continue
                match = pat.match(url.path)
                if not match:
                    continue
                self.user = self.authenticate() if auth else None
                result = getattr(self, name)(*match.groups())
                return self.send_json(result if result is not None else {"ok": True})
            raise ApiError(404, "没有这个接口")
        except ApiError as e:
            self.send_json({"error": e.message}, e.status)
        except Exception as e:  # noqa: BLE001
            traceback.print_exc()
            self.send_json({"error": f"服务器出错：{e}"}, 500)

    # ----- 基础工具 -----

    def authenticate(self) -> sqlite3.Row:
        h = self.headers.get("Authorization", "")
        token = h[7:].strip() if h.startswith("Bearer ") else ""
        u = self.store.one("SELECT * FROM users WHERE token = ?", token) if token else None
        if not u:
            raise ApiError(401, "未登录或登录已失效")
        return u

    def body_bytes(self, limit: int) -> bytes:
        n = int(self.headers.get("Content-Length") or 0)
        if n > limit:
            raise ApiError(413, "数据太大")
        return self.rfile.read(n) if n else b""

    def json_body(self) -> dict:
        raw = self.body_bytes(MAX_JSON)
        if not raw:
            return {}
        try:
            d = json.loads(raw)
        except json.JSONDecodeError:
            raise ApiError(400, "请求不是合法的 JSON")
        if not isinstance(d, dict):
            raise ApiError(400, "请求必须是 JSON 对象")
        return d

    def send_json(self, obj, status: int = 200):
        data = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def send_text(self, text: str, ctype: str):
        data = text.encode()
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def serve_media(self, name: str):
        if not re.fullmatch(r"[0-9a-f]{16}\.(jpg|png|heic)", name):
            raise ApiError(404, "文件不存在")
        p = MEDIA / name
        if not p.exists():
            raise ApiError(404, "文件不存在")
        data = p.read_bytes()
        ctype = {"jpg": "image/jpeg", "png": "image/png", "heic": "image/heic"}[name.rsplit(".", 1)[1]]
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "public, max-age=31536000, immutable")
        self.end_headers()
        self.wfile.write(data)

    def status_page(self) -> str:
        s = self.store
        n = {t: s.one(f"SELECT COUNT(*) AS n FROM {t}")["n"] for t in ("users", "exercises", "standards", "posts", "comments")}
        return f"""<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Lymma 服务器</title>
<style>
:root{{color-scheme:light dark;--bg:#f5f5f3;--card:#fcfcfb;--fg:#1d1d1b;--mut:#6b6b66;--fw:600}}
@media (prefers-color-scheme:dark){{:root{{--bg:#0b0b0a;--card:#1a1a19;--fg:#ecece8;--mut:#9a9a94;--fw:560}}}}
body{{font:16px/1.5 -apple-system,system-ui,sans-serif;background:var(--bg);color:var(--fg);margin:0;padding:32px}}
h1{{font-weight:var(--fw);text-wrap:balance}} .g{{display:grid;grid-template-columns:repeat(auto-fill,minmax(140px,1fr));gap:12px;max-width:760px}}
.c{{background:var(--card);border-radius:14px;padding:14px 16px}} .n{{font-size:28px;font-weight:var(--fw);font-variant-numeric:tabular-nums}}
.m{{color:var(--mut);font-size:13px}} p{{color:var(--mut);text-wrap:pretty;max-width:760px}}
</style>
<h1>Lymma 社区服务器运行中</h1>
<div class="g">
<div class="c"><div class="n">{n['users']}</div><div class="m">用户</div></div>
<div class="c"><div class="n">{n['exercises']}</div><div class="m">器械动作</div></div>
<div class="c"><div class="n">{n['standards']}</div><div class="m">标准动作</div></div>
<div class="c"><div class="n">{n['posts']}</div><div class="m">朋友圈动态</div></div>
<div class="c"><div class="n">{n['comments']}</div><div class="m">评论</div></div>
</div>
<p>版本 {VERSION} · 数据目录 {DATA} · iPhone App 在「我的 → 服务器」里会自动发现本机。</p>"""

    def visible_post(self, post_id: str) -> sqlite3.Row:
        p = self.store.one("SELECT * FROM posts WHERE id = ?", post_id)
        if not p or not self.can_see(p["user_id"]):
            raise ApiError(404, "动态不存在")
        return p

    def can_see(self, owner: str) -> bool:
        if owner == self.user["id"]:
            return True
        return self.store.one("SELECT 1 FROM friends WHERE user_id = ? AND friend_id = ?", self.user["id"], owner) is not None

    def own(self, table: str, rid: str) -> sqlite3.Row:
        r = self.store.one(f"SELECT * FROM {table} WHERE id = ?", rid)
        if not r or r["user_id"] != self.user["id"]:
            raise ApiError(404, "记录不存在")
        return r

    # ----- 账号 / 资料 -----

    @route("GET", "/api/health", auth=False)
    def health(self):
        return {"ok": True, "name": "Lymma", "version": VERSION, "time": now(),
                "users": self.store.one("SELECT COUNT(*) AS n FROM users")["n"]}

    @route("POST", "/api/register", auth=False)
    def register(self):
        b = self.json_body()
        f = clean_fields(b, PROFILE_FIELDS, partial=False)
        uid, token, t = new_id(), secrets.token_urlsafe(32), now()
        alphabet = string.ascii_uppercase.replace("O", "").replace("I", "") + "23456789"
        for _ in range(20):
            code = "".join(secrets.choice(alphabet) for _ in range(6))
            if not self.store.one("SELECT 1 FROM users WHERE friend_code = ?", code):
                break
        cols = ["id", "token", "friend_code", "created_at", "updated_at"] + list(f)
        vals = [uid, token, code, t, t] + list(f.values())
        self.store.run(f"INSERT INTO users ({','.join(cols)}) VALUES ({','.join('?' * len(cols))})", *vals)
        u = self.store.one("SELECT * FROM users WHERE id = ?", uid)
        return {"user": user_public(u, full=True), "token": token}

    @route("GET", "/api/me")
    def me(self):
        return user_public(self.user, full=True)

    @route("PATCH", "/api/me")
    def update_me(self):
        f = clean_fields(self.json_body(), PROFILE_FIELDS, partial=True)
        if f:
            sets = ",".join(f"{k} = ?" for k in f)
            self.store.run(f"UPDATE users SET {sets}, updated_at = ? WHERE id = ?", *f.values(), now(), self.user["id"])
        return user_public(self.store.one("SELECT * FROM users WHERE id = ?", self.user["id"]), full=True)

    @route("GET", r"/api/users/([0-9a-f]+)")
    def get_user(self, uid):
        u = self.store.one("SELECT * FROM users WHERE id = ?", uid)
        if not u:
            raise ApiError(404, "用户不存在")
        friend = self.can_see(uid)
        d = user_public(u, full=False)
        d["is_friend"] = friend and uid != self.user["id"]
        if friend:
            d["body_weight_kg"] = u["body_weight_kg"]
            d["exercises"] = [exercise_dict(r, self.store) for r in self.store.q(
                "SELECT * FROM exercises WHERE user_id = ? ORDER BY updated_at DESC", uid)]
        return d

    # ----- 器械动作 -----

    @route("GET", "/api/presets", auth=False)
    def presets(self):
        return [{"name": n, "equipment": e, "muscle": m} for n, e, m in PRESETS]

    @route("GET", "/api/exercises")
    def list_exercises(self):
        rows = self.store.q("SELECT * FROM exercises WHERE user_id = ? ORDER BY updated_at DESC", self.user["id"])
        return [exercise_dict(r, self.store) for r in rows]

    @route("POST", "/api/exercises")
    def create_exercise(self):
        f = clean_fields(self.json_body(), EXERCISE_FIELDS, partial=False)
        rid, t = new_id(), now()
        cols = ["id", "user_id", "created_at", "updated_at"] + list(f)
        self.store.run(f"INSERT INTO exercises ({','.join(cols)}) VALUES ({','.join('?' * len(cols))})",
                       rid, self.user["id"], t, t, *f.values())
        return exercise_dict(self.store.one("SELECT * FROM exercises WHERE id = ?", rid), self.store)

    @route("PATCH", r"/api/exercises/([0-9a-f]+)")
    def update_exercise(self, rid):
        self.own("exercises", rid)
        f = clean_fields(self.json_body(), EXERCISE_FIELDS, partial=True)
        if f:
            sets = ",".join(f"{k} = ?" for k in f)
            self.store.run(f"UPDATE exercises SET {sets}, updated_at = ? WHERE id = ?", *f.values(), now(), rid)
        return exercise_dict(self.store.one("SELECT * FROM exercises WHERE id = ?", rid), self.store)

    @route("DELETE", r"/api/exercises/([0-9a-f]+)")
    def delete_exercise(self, rid):
        self.own("exercises", rid)
        self.store.run("DELETE FROM exercises WHERE id = ?", rid)

    @route("GET", r"/api/exercises/([0-9a-f]+)/logs")
    def list_logs(self, rid):
        self.own("exercises", rid)
        return [dict(r) for r in self.store.q(
            "SELECT * FROM exercise_logs WHERE exercise_id = ? ORDER BY performed_at DESC LIMIT 200", rid)]

    @route("POST", r"/api/exercises/([0-9a-f]+)/logs")
    def create_log(self, rid):
        self.own("exercises", rid)
        b = self.json_body()
        f = clean_fields(b, {"kg": float, "reps": int, "sets": int, "notes": str, "session_id": str}, partial=True)
        lid, t = new_id(), now()
        performed = float(b.get("performed_at") or t)
        self.store.tx([
            ("INSERT INTO exercise_logs (id, exercise_id, user_id, kg, reps, sets, session_id, notes, performed_at, created_at)"
             " VALUES (?,?,?,?,?,?,?,?,?,?)", lid, rid, self.user["id"], f.get("kg") or 0, f.get("reps") or 0,
             f.get("sets") or 1, f.get("session_id"), f.get("notes") or "", performed, t),
            # 记一笔时，常用重量 / 次数跟着更新
            ("UPDATE exercises SET default_kg = COALESCE(?, default_kg), default_reps = COALESCE(?, default_reps), updated_at = ? WHERE id = ?",
             f.get("kg"), f.get("reps"), t, rid),
        ])
        return dict(self.store.one("SELECT * FROM exercise_logs WHERE id = ?", lid))

    @route("DELETE", r"/api/logs/([0-9a-f]+)")
    def delete_log(self, lid):
        self.own("exercise_logs", lid)
        self.store.run("DELETE FROM exercise_logs WHERE id = ?", lid)

    # ----- 标准动作 -----

    @route("GET", "/api/standards")
    def list_standards(self):
        ex = self.query.get("exercise_id")
        if ex:
            rows = self.store.q("SELECT * FROM standards WHERE user_id = ? AND exercise_id = ? ORDER BY created_at DESC", self.user["id"], ex)
        else:
            rows = self.store.q("SELECT * FROM standards WHERE user_id = ? ORDER BY created_at DESC", self.user["id"])
        return [standard_dict(r, with_data=False) for r in rows]

    @route("POST", "/api/standards")
    def create_standard(self):
        b = self.json_body()
        name = str(b.get("name") or "").strip()[:100]
        if not name:
            raise ApiError(400, "名称不能为空")
        data = b.get("data")
        if not isinstance(data, dict) or not isinstance(data.get("trajectory"), list) or len(data["trajectory"]) < 2:
            raise ApiError(400, "缺少动作轨迹")
        if len(data["trajectory"]) > 2000:
            raise ApiError(400, "轨迹点太多")
        ex = b.get("exercise_id")
        if ex:
            self.own("exercises", ex)
        kg = b.get("kg")
        sid = new_id()
        self.store.run("INSERT INTO standards (id, user_id, exercise_id, name, kg, data, created_at) VALUES (?,?,?,?,?,?,?)",
                       sid, self.user["id"], ex, name, float(kg) if kg not in (None, "") else None,
                       json.dumps(data, ensure_ascii=False), now())
        return standard_dict(self.store.one("SELECT * FROM standards WHERE id = ?", sid), with_data=True)

    @route("GET", r"/api/standards/([0-9a-f]+)")
    def get_standard(self, sid):
        r = self.store.one("SELECT * FROM standards WHERE id = ?", sid)
        # 自己的，或好友分享到朋友圈的标准动作都可以看
        if not r or not self.can_see(r["user_id"]):
            raise ApiError(404, "标准动作不存在")
        return standard_dict(r, with_data=True)

    @route("DELETE", r"/api/standards/([0-9a-f]+)")
    def delete_standard(self, sid):
        self.own("standards", sid)
        self.store.run("DELETE FROM standards WHERE id = ?", sid)

    # ----- 好友 -----

    @route("GET", "/api/friends")
    def list_friends(self):
        rows = self.store.q("SELECT u.* FROM friends f JOIN users u ON u.id = f.friend_id WHERE f.user_id = ? ORDER BY f.created_at DESC",
                            self.user["id"])
        return [user_public(r) for r in rows]

    @route("POST", "/api/friends")
    def add_friend(self):
        code = str(self.json_body().get("code") or "").strip().upper()
        u = self.store.one("SELECT * FROM users WHERE friend_code = ?", code)
        if not u:
            raise ApiError(404, "没有找到这个好友码")
        if u["id"] == self.user["id"]:
            raise ApiError(400, "不能添加自己")
        t = now()
        # 原型阶段：输入好友码即互相成为好友（无需对方确认）
        self.store.tx([
            ("INSERT OR IGNORE INTO friends (user_id, friend_id, created_at) VALUES (?,?,?)", self.user["id"], u["id"], t),
            ("INSERT OR IGNORE INTO friends (user_id, friend_id, created_at) VALUES (?,?,?)", u["id"], self.user["id"], t),
        ])
        return user_public(u)

    @route("DELETE", r"/api/friends/([0-9a-f]+)")
    def remove_friend(self, fid):
        self.store.tx([
            ("DELETE FROM friends WHERE user_id = ? AND friend_id = ?", self.user["id"], fid),
            ("DELETE FROM friends WHERE user_id = ? AND friend_id = ?", fid, self.user["id"]),
        ])

    # ----- 朋友圈 -----

    def post_dict(self, p: sqlite3.Row) -> dict:
        me = self.user["id"]
        author = self.store.one("SELECT * FROM users WHERE id = ?", p["user_id"])
        likes = self.store.q("SELECT u.id, u.name FROM likes l JOIN users u ON u.id = l.user_id WHERE l.post_id = ? ORDER BY l.created_at",
                             p["id"])
        comments = self.store.q("SELECT c.*, u.name AS user_name, u.avatar AS user_avatar FROM comments c JOIN users u ON u.id = c.user_id"
                                " WHERE c.post_id = ? ORDER BY c.created_at", p["id"])
        std = None
        if p["standard_id"]:
            r = self.store.one("SELECT * FROM standards WHERE id = ?", p["standard_id"])
            std = standard_dict(r, with_data=False) if r else None
        return {
            "id": p["id"], "author": user_public(author), "text": p["text"], "images": json.loads(p["images"]),
            "workout": json.loads(p["workout"]) if p["workout"] else None, "standard": std, "created_at": p["created_at"],
            "likes": [dict(x) for x in likes], "liked": any(x["id"] == me for x in likes),
            "comments": [{"id": c["id"], "text": c["text"], "created_at": c["created_at"],
                          "user": {"id": c["user_id"], "name": c["user_name"], "avatar": c["user_avatar"]}} for c in comments],
            "mine": p["user_id"] == me,
        }

    @route("GET", "/api/feed")
    def feed(self):
        before = float(self.query.get("before") or 1e12)
        limit = max(1, min(50, int(self.query.get("limit") or 20)))
        rows = self.store.q(
            "SELECT * FROM posts WHERE created_at < ? AND (user_id = ? OR user_id IN (SELECT friend_id FROM friends WHERE user_id = ?))"
            " ORDER BY created_at DESC LIMIT ?", before, self.user["id"], self.user["id"], limit)
        return [self.post_dict(p) for p in rows]

    @route("POST", "/api/posts")
    def create_post(self):
        b = self.json_body()
        text = str(b.get("text") or "").strip()[:2000]
        images = [str(x) for x in (b.get("images") or [])][:9]
        for x in images:
            if not re.fullmatch(r"/media/[0-9a-f]{16}\.(jpg|png|heic)", x):
                raise ApiError(400, "图片地址不对")
        workout = b.get("workout")
        if workout is not None and not isinstance(workout, dict):
            raise ApiError(400, "训练摘要格式不对")
        std = b.get("standard_id")
        if std:
            self.own("standards", std)
        if not text and not images and not workout and not std:
            raise ApiError(400, "动态不能为空")
        pid = new_id()
        self.store.run("INSERT INTO posts (id, user_id, text, images, workout, standard_id, created_at) VALUES (?,?,?,?,?,?,?)",
                       pid, self.user["id"], text, json.dumps(images), json.dumps(workout, ensure_ascii=False) if workout else None,
                       std, now())
        return self.post_dict(self.store.one("SELECT * FROM posts WHERE id = ?", pid))

    @route("DELETE", r"/api/posts/([0-9a-f]+)")
    def delete_post(self, pid):
        self.own("posts", pid)
        self.store.run("DELETE FROM posts WHERE id = ?", pid)

    @route("POST", r"/api/posts/([0-9a-f]+)/like")
    def toggle_like(self, pid):
        self.visible_post(pid)
        me = self.user["id"]
        if self.store.run("DELETE FROM likes WHERE post_id = ? AND user_id = ?", pid, me) == 0:
            self.store.run("INSERT OR IGNORE INTO likes (post_id, user_id, created_at) VALUES (?,?,?)", pid, me, now())
        return self.post_dict(self.store.one("SELECT * FROM posts WHERE id = ?", pid))

    @route("POST", r"/api/posts/([0-9a-f]+)/comments")
    def add_comment(self, pid):
        self.visible_post(pid)
        text = str(self.json_body().get("text") or "").strip()[:500]
        if not text:
            raise ApiError(400, "评论不能为空")
        self.store.run("INSERT INTO comments (id, post_id, user_id, text, created_at) VALUES (?,?,?,?,?)",
                       new_id(), pid, self.user["id"], text, now())
        return self.post_dict(self.store.one("SELECT * FROM posts WHERE id = ?", pid))

    @route("DELETE", r"/api/comments/([0-9a-f]+)")
    def delete_comment(self, cid):
        self.own("comments", cid)
        self.store.run("DELETE FROM comments WHERE id = ?", cid)

    # ----- 图片 -----

    @route("POST", "/api/media")
    def upload_media(self):
        data = self.body_bytes(MAX_MEDIA)
        if data[:3] == b"\xff\xd8\xff":
            ext = "jpg"
        elif data[:8] == b"\x89PNG\r\n\x1a\n":
            ext = "png"
        elif data[4:12] in (b"ftypheic", b"ftypheix", b"ftypmif1"):
            ext = "heic"
        else:
            raise ApiError(400, "只支持 JPEG / PNG / HEIC 图片")
        name = f"{new_id()}.{ext}"
        (MEDIA / name).write_bytes(data)
        return {"url": f"/media/{name}", "bytes": len(data)}


def main():
    global DATA, MEDIA
    ap = argparse.ArgumentParser(description="Lymma 社区服务器")
    ap.add_argument("--host", default="0.0.0.0", help="监听地址（默认所有网卡，局域网内的 iPhone 可以访问）")
    ap.add_argument("--port", type=int, default=int(os.environ.get("LS_PORT", 8787)))
    ap.add_argument("--data", default=str(DATA), help="数据目录")
    args = ap.parse_args()

    DATA = Path(args.data).resolve()
    MEDIA = DATA / "media"
    MEDIA.mkdir(parents=True, exist_ok=True)

    # 改名前的数据库（luckystar.db）自动迁移，账号与数据保持不变
    old, new = DATA / "luckystar.db", DATA / "lymma.db"
    if old.exists() and not new.exists():
        for suffix in ("", "-wal", "-shm"):
            src = Path(str(old) + suffix)
            if src.exists():
                src.rename(Path(str(new) + suffix))
        print(f"已把旧数据库 {old.name} 迁移为 {new.name}", flush=True)

    Handler.store = Store(new)
    httpd = ThreadingHTTPServer((args.host, args.port), Handler)
    httpd.daemon_threads = True
    print(f"Lymma 服务器已启动：http://{args.host}:{args.port}  数据：{DATA}", flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()


if __name__ == "__main__":
    main()
