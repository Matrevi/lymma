"""本地与 Jenkins 的共同入口。"""

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
import unittest
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

from . import checks, delivery, jobs, overlap
from .changes import Blocked, changed, create_spec, plan, revision

OUT = Path('build')
DIST = OUT / 'dist'


def test():
    suite = unittest.defaultTestLoader.discover('tests', pattern='test_repo*.py')
    if suite.countTestCases() == 0:
        raise ValueError('未找到仓库测试')
    result = unittest.TextTestRunner(verbosity=1).run(suite)
    if not result.wasSuccessful() or result.testsRun == len(result.skipped):
        raise ValueError('仓库测试失败或未执行')


def check(base):
    report_file = OUT / 'checks.json'
    report_file.unlink(missing_ok=True)
    changes = changed(base)
    selected, scopes = plan(changes)
    # 入包素材没有 Spec 范围，与服务同改时仍要安排跨端联测。
    if 'C' in selected and not scopes.intersection({'apps', 'packages/training-core'}):
        scopes.add('apps')
    errors = checks.check(changes)
    if errors:
        raise ValueError('\n'.join(errors))
    test()
    report = dict(head=revision('HEAD'), base='all' if base == 'all' else revision(base),
                  python=platform.python_version(), changes=len(changes), jobs=selected,
                  scopes=sorted(scopes), repository='passed')
    OUT.mkdir(exist_ok=True)
    report_file.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    print(f'仓库检查 A 通过。本次变更涉及 {selected}')
    return selected, scopes


def doctor():
    jobs.configure_xcode()
    if os.environ.get('DEVELOPER_DIR'):
        print('DEVELOPER_DIR', os.environ['DEVELOPER_DIR'])
    for tool, arg in [('git', '--version'), ('make', '--version'), ('swift', '--version'),
                      ('xcodebuild', '-version')]:
        cmd = shutil.which(tool)
        result = subprocess.run([cmd, arg], capture_output=True, text=True) if cmd else None
        label = result.stdout.splitlines()[0] if result and not result.returncode and result.stdout else '不可用'
        print(f'{tool}  {label}')
    print('Python', platform.python_version())
    for path in ['packages/training-core/Package.swift',
                 jobs.xcode_project(),
                 'services/sync/Makefile', 'services/community/Makefile',
                 'services/inference/Makefile', 'tests/integration/Makefile']:
        print(path, '已找到' if Path(path).exists() else '未接入')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['check', 'ci', 'plan', 'overlap', 'job', 'test', 'doctor',
                                            'sync-agents', 'spec', 'dist', 'verify-dist'])
    parser.add_argument('--base', default=os.environ.get('BASE'))
    parser.add_argument('--job', choices=list('BCDEFG'))
    args = parser.parse_args()
    command = args.command
    base = args.base or 'HEAD'
    if command == 'doctor':
        doctor()
    elif command == 'test':
        test()
    elif command == 'sync-agents':
        if Path('CLAUDE.md').is_symlink():
            raise ValueError('CLAUDE.md 不能是符号链接')
        shutil.copyfile('AGENTS.md', 'CLAUDE.md')
    elif command == 'spec':
        print(create_spec(os.getenv('NAME', ''), os.getenv('TITLE', ''),
                          (os.getenv('SCOPE') or 'repo').split()))
    elif command == 'plan':
        print(plan(changed(base))[0])
    elif command == 'overlap':
        print(overlap.report(args.base or 'origin/main'))
    elif command == 'job':
        if not args.job:
            parser.error('job 需要 --job')
        scopes = set(os.environ.get('CI_SCOPES', '').split())
        jobs.run(args.job, scopes)
    elif command == 'verify-dist':
        print('SHA-256', delivery.verify(DIST))
    else:
        selected, scopes = check(base)
        if command == 'ci':
            for job in selected.replace('A', '').replace('E', ''):
                jobs.run(job, scopes)
            if 'E' in selected:
                jobs.run('E', scopes)
        elif command == 'dist':
            print('SHA-256', delivery.build(DIST))


if __name__ == '__main__':
    try:
        main()
    except Blocked as exc:
        print(f'受阻：{exc}', file=sys.stderr)
        sys.exit(2)
    except (ValueError, OSError, subprocess.CalledProcessError, ET.ParseError, zipfile.BadZipFile) as exc:
        print(f'失败：{exc}', file=sys.stderr)
        sys.exit(1)
