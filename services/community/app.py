"""数据库异常只影响就绪状态，保留存活探测以便排查。"""

import logging
import os
import sqlite3
from pathlib import Path

from runtime import operations
from .store import initialize, ready

database = Path(os.environ.get('LYMMA_DATA', '/data')) / 'community.sqlite'
try:
    initialize(database)
except (OSError, sqlite3.Error):
    logging.error('community_storage_unavailable')

app = operations('community', lambda: ready(database))
