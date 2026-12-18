"""在线快照走标准输出。恢复演练只在新建的临时目录写入。"""

import argparse
import os
import shutil
import sys
import tempfile
from contextlib import closing
from pathlib import Path

from .store import connect


def copy_database(source: Path, destination: Path):
    with closing(connect(source, 'ro')) as src, closing(connect(destination, 'rwc')) as dst:
        src.backup(dst)
        if dst.execute('PRAGMA integrity_check').fetchall() != [('ok',)]:
            raise ValueError('数据库完整性检查失败')
        if dst.execute('SELECT version FROM service_metadata').fetchall() != [(1,)]:
            raise ValueError('不支持的数据库版本')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('operation', choices=['snapshot', 'restore-check'])
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        output = Path(temp) / 'copy.sqlite'
        if args.operation == 'snapshot':
            source = Path(os.environ.get('LYMMA_DATA', '/data')) / 'community.sqlite'
            copy_database(source, output)
            with output.open('rb') as stream:
                shutil.copyfileobj(stream, sys.stdout.buffer)
        else:
            source = Path(temp) / 'input.sqlite'
            with source.open('xb') as stream:
                shutil.copyfileobj(sys.stdin.buffer, stream)
            copy_database(source, output)
            print('隔离恢复通过，完整性与版本正常')


if __name__ == '__main__':
    main()
