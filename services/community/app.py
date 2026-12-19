"""数据库异常只影响就绪状态，保留存活探测以便排查。

当环境变量 LYMMA_COMMUNITY_API=1 时挂载 P2 公开认证、广场与私聊路由；
默认仅暴露运维探针，确保既有单实例运维与零泄露边界检查保持兼容。
"""

import logging
import os
import sqlite3
from pathlib import Path

from runtime import operations
from .store import initialize, ready


def create_app(db_path: Path, enable_api: bool | None = None):
    should_enable = (
        os.environ.get('LYMMA_COMMUNITY_API', '0') == '1'
        if enable_api is None
        else enable_api
    )
    try:
        initialize(db_path)
    except (OSError, sqlite3.Error):
        logging.error('community_storage_unavailable')

    application = operations('community', lambda: ready(db_path))
    if should_enable:
        from .routes import register_routes
        from .service import CommunityService

        try:
            service = CommunityService(db_path)
            register_routes(application, service)
        except (OSError, sqlite3.Error):
            logging.error('community_api_bootstrap_failed')
    return application


database = Path(os.environ.get('LYMMA_DATA', '/data')) / 'community.sqlite'
app = create_app(database)
