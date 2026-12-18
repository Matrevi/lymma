"""单实例 SQLite 运维基线。只有首次初始化可创建数据库。"""

import sqlite3
from contextlib import closing
from pathlib import Path


def connect(path: Path, mode: str):
    return sqlite3.connect(f'{path.resolve().as_uri()}?mode={mode}', uri=True, timeout=0.4)


def initialize(path: Path) -> None:
    marker = path.parent / '.initialized'
    if marker.exists() or path.exists():
        return
    with closing(connect(path, 'rwc')) as db:
        db.execute('PRAGMA journal_mode=WAL')
        with db:
            db.execute('CREATE TABLE service_metadata (version INTEGER PRIMARY KEY)')
            db.execute('INSERT INTO service_metadata VALUES (1)')
    marker.touch(exist_ok=False)


def ready(path: Path) -> bool:
    try:
        with closing(connect(path, 'rw')) as db:
            if db.execute('PRAGMA journal_mode').fetchone() != ('wal',):
                return False
            db.execute('BEGIN IMMEDIATE')
            # 不改数据，检查独占写入资格与版本。关闭连接时回滚。
            return db.execute('SELECT version FROM service_metadata').fetchall() == [(1,)]
    except (OSError, sqlite3.Error):
        return False
