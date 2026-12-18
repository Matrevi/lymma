"""让写连接保持开启，确保快照包含尚未检查点的 WAL 内容。"""

import os
import sqlite3
import subprocess
import sys
from contextlib import closing


def test_online_backup_and_isolated_restore(tmp_path):
    database = tmp_path / 'community.sqlite'

    def run(operation, data=b''):
        return subprocess.run([sys.executable, '-m', 'community.backup', operation],
                              env={'LYMMA_DATA': str(tmp_path)}, cwd='..', input=data,
                              capture_output=True, timeout=10)

    assert run('snapshot').returncode != 0 and not database.exists()
    with closing(sqlite3.connect(database)) as db:
        db.execute('PRAGMA journal_mode=WAL')
        db.execute('CREATE TABLE service_metadata (version INTEGER PRIMARY KEY)')
        db.execute('INSERT INTO service_metadata VALUES (1)')
        db.execute('CREATE TABLE demo (marker TEXT)')
        db.execute("INSERT INTO demo VALUES ('synthetic')")
        db.commit()
        result = run('snapshot')
        assert result.returncode == 0
        saved = tmp_path / 'snapshot.sqlite'
        saved.write_bytes(result.stdout)
        with closing(sqlite3.connect(saved)) as copy:
            assert copy.execute('SELECT * FROM demo').fetchall() == [('synthetic',)]
        db.execute('DELETE FROM demo')
        db.commit()
        assert run('restore-check', result.stdout).returncode == 0
        assert run('restore-check', b'broken').returncode != 0
        assert db.execute('SELECT * FROM demo').fetchall() == []
        db.execute('UPDATE service_metadata SET version=2')
        db.commit()
        assert run('snapshot').returncode != 0
