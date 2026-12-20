"""单独确认的固定合成演练。不提供训练备份接口。"""
import json
import re
from contextlib import closing

from fastapi import Request
from fastapi.responses import JSONResponse
from starlette.concurrency import run_in_threadpool
from services.community.service import ServiceError
from services.community.store import connect, initialize

RUN = re.compile(r'qa-[0-9a-f]{16}')


def sample(run):
    return dict(run=run, consent=True, counts=[0, 4, 8], item=dict(
        schema=1, id='00000000-0000-4000-8000-000000000001', exercise='bodyweight-squat',
        finishedAt='2026-01-01T00:00:00Z', reps=8))


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False)


def validate(run, payload):
    if not RUN.fullmatch(run) or canonical(payload) != canonical(sample(run)):
        raise ServiceError(422, 'synthetic_only', '仅允许明确确认的固定合成训练')


def register_replays(app, path):
    path.parent.mkdir(mode=0o700, exist_ok=True)
    initialize(path)
    with closing(connect(path, 'rw')) as db, db:
        db.execute('CREATE TABLE IF NOT EXISTS samples (owner_id TEXT, run TEXT, body TEXT NOT NULL, '
                   'PRIMARY KEY(owner_id, run))')

    def read(owner, run):
        with closing(connect(path, 'rw')) as db:
            row = db.execute('SELECT body FROM samples WHERE owner_id=? AND run=?', (owner, run)).fetchone()
        if not row:
            raise ServiceError(404, 'missing', '尚未收到样本')
        if not RUN.fullmatch(run) or row[0] != canonical(sample(run)):
            raise ServiceError(503, 'unverified', '样本核对失败')
        return dict(environment='lymma-lan', verified=True, record=sample(run))

    @app.get('/v1/me/replays/{run}')
    def fetch(request: Request, run: str):
        return read(request.state.member, run)

    def save(owner, run, body):
        validate(run, body)
        with closing(connect(path, 'rw')) as db, db:
            saved = db.execute('INSERT OR IGNORE INTO samples VALUES (?,?,?)',
                               (owner, run, canonical(body))).rowcount
        return JSONResponse(read(owner, run), status_code=201 if saved else 200)

    @app.put('/v1/me/replays/{run}')
    async def put(request: Request, run: str):
        return await run_in_threadpool(save, request.state.member, run, await request.json())
