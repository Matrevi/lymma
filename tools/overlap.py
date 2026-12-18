"""按四人协作约定提示路径重叠，不修改 Git 状态或代替评审。"""

import subprocess
from pathlib import PurePosixPath

from .changes import changed, git, paths


# 主写 → 默认复核。共享路径优先于各端的常规分工。
PAIR = {'PF': 'PF → PB', 'PB': 'PB → PF', 'WF': 'WF → WB', 'WB': 'WB → WF'}
SYNC = ('packages/training-core/Sources/TrainingCore/Sync/',
        'packages/training-core/Tests/TrainingCoreTests/Sync/',
        'packages/training-core/Tests/Fixtures/Sync/')


def assignment(path):
    if path.startswith(('apps/lymma.xcodeproj/', 'apps/Config/')) or (
            path.startswith('apps/') and path.endswith(('/Info.plist', '.entitlements', '.xcprivacy'))):
        return 'PF → WB'
    if path.startswith(SYNC) or path == 'docs/specs/training-interfaces-v1.md':
        return 'WB → PB'
    if path.startswith('packages/training-core/'):
        return 'PB → WB'
    if path.startswith('tests/integration/') or path == 'docs/verification.md':
        return 'WF → PF'
    for role, pair in PAIR.items():
        if path.startswith(f'docs/specs/{role.lower()}-') and path.endswith('.md'):
            return pair
    for platform, prefix in [('ios', 'P'), ('watchos', 'W')]:
        if path.startswith(f'apps/{platform}/'):
            parts = PurePosixPath(path).parts[2:]
            if parts[:1] == ('Tests',):
                parts = parts[1:]
            if parts and parts[0] in ('App', 'Features', 'PreviewSupport', 'Resources', 'UITests'):
                return PAIR[prefix + 'F']
            if parts and parts[0] in ('Contracts', 'Adapters'):
                return PAIR[prefix + 'B']
    return 'Issue 分配'


def report(ref):
    try:
        peer = git('rev-parse', '--verify', '--quiet', '--end-of-options', ref + '^{commit}').decode().strip()
    except subprocess.CalledProcessError as error:
        raise ValueError(f'找不到提交引用 {ref}，请确认分支名并更新本地引用') from error
    try:
        fork = git('merge-base', 'HEAD', peer).decode().strip()
    except subprocess.CalledProcessError as error:
        raise ValueError('找不到共同祖先，请核对仓库与提交历史') from error

    other = {}
    for path in sorted(paths('diff', '--name-only', '--no-renames', '-z', fork, peer, '--')):
        other.setdefault(path.casefold(), []).append(path)
    local = changed(fork)
    rows = []
    count = 0
    for path in sorted(local):
        matches = other.get(path.casefold(), [])
        label = '重叠' if matches else '本方'
        if matches:
            count += 1
        note = f'（对方 {", ".join(matches)}）' if matches and matches != [path] else ''
        rows.append(f'[{label}] {assignment(path)}  {path}{note}')
    return '\n'.join([
        f'共同祖先 {fork[:12]}，对方 {ref} ({peer[:12]})，本方 {len(local)}，重叠 {count}',
        '主写 → 建议复核。只比较路径，请另行核对接口与合并结果。',
        *rows,
    ])
