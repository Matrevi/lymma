"""按 Git 快照计算检查范围与规格归属。"""

import os
import re
import subprocess
from pathlib import Path


class Blocked(Exception):
    """构建输入或运行环境尚未就绪。"""


def git(*args):
    return subprocess.check_output(['git', *args])


def revision(ref):
    return git('rev-parse', '--verify', '--end-of-options', ref + '^{commit}').decode().strip()


def paths(*args):
    return set(filter(None, os.fsdecode(git(*args)).split('\0')))


def files():
    # 同时检查尚未提交的新文件。不要跟随符号链接读取工作区外的内容。
    names = paths('ls-files', '-z', '--cached', '--others', '--exclude-standard')
    return {p for p in names if os.path.lexists(p)}


def changed(base):
    if base == 'all':
        return files()
    base = revision(base)
    return (paths('diff', '--name-only', '--no-renames', '-z', base, '--')
            | paths('ls-files', '-z', '--others', '--exclude-standard'))


# 检查项和 Spec 的范围分别维护。新增产品目录默认进入全量检查。
SCOPES = {
    'repo': 'A',
    'apps': 'ABCEF',
    'packages/training-core': 'ABCEF',
    'services/sync': 'AD',
    'services/community': 'AF',
    'services/inference': 'AF',
}
REPO_FILES = {'Makefile', 'Jenkinsfile', '.editorconfig', '.gitattributes', '.gitignore'}
SUBMISSION_FILES = {'LICENSE', 'assets/LICENSE', 'cover.jpg', 'deck.pdf', 'THIRD_PARTY_NOTICES.md'}
DOC_ASSETS = ('assets/badges/', 'assets/previews/', 'assets/media/')
SECTIONS = ('需求与边界', '行为与异常', '验收条件', '执行记录')


def classify(path):
    if path in SUBMISSION_FILES or path.endswith('.md') or path.startswith(('.agents/', '.gitee/')):
        return 'A', None
    if path.startswith('docker/') or path == 'tools/containers.py':
        return 'AG', 'repo'
    if path.startswith('services/runtime/') or path == 'services/.dockerignore':
        return 'AFG', ('services/community', 'services/inference')
    if path.startswith('assets/'):
        if path.startswith(DOC_ASSETS):
            return 'A', None
        # 跨版本比较时，Git 也会列出迁移前删除的旧路径。
        if path.startswith('assets/badge-') or path == 'assets/training-preview.svg':
            return 'A', None
        return 'ABCEF', None
    # 跨原型搬迁比较时，--no-renames 还会列出已移入 apps 的旧应用路径。
    if path.startswith(('Mobile/', 'Watch/')) and not os.path.lexists(path):
        return 'ABCEF', 'apps'
    if path.startswith('tests/integration/live-link/'):
        return 'ABCEF', 'apps'
    if path.startswith('tests/integration/'):
        return 'AF', 'apps'
    if path.startswith(('ci/', 'tools/', 'tests/')) or path in REPO_FILES:
        return 'A', 'repo'
    for scope, checks in SCOPES.items():
        if scope != 'repo' and path.startswith(scope + '/'):
            if scope in ('services/community', 'services/inference') and path.endswith(('/Dockerfile', '.py')):
                return 'AFG', scope
            return checks, scope
    return 'ABCDEF', 'repo'


def plan(changes):
    jobs, scopes = {'A'}, set()
    for path in changes:
        checks, scope = classify(path)
        jobs.update(checks)
        if isinstance(scope, tuple):
            scopes.update(scope)
        elif scope:
            scopes.add(scope)
    return ''.join(sorted(jobs)), scopes


def spec_errors(changes, present):
    """检查本次交付的规格证据。仅写规格时允许先提交尚未实现的草稿。"""
    _, required = plan(changes)
    if not required:
        return []
    errors = []
    covered = set()
    incomplete = []
    for name in sorted(changes & present):
        if not re.fullmatch(r'docs/specs/[a-z0-9-]+\.md', name):
            continue
        body = re.sub(r'<!--.*?-->', '', Path(name).read_text(encoding='utf-8'), flags=re.S)
        line = re.search(r'^涉及范围[ \t]+(.+)$', body, re.M)
        scopes = set(re.findall(r'`([^`]+)`', line[1])) if line else set()
        if not scopes or scopes - SCOPES.keys():
            errors.append(f'{name} 请在「涉及范围」填写有效的模块名')
            continue
        if scopes.isdisjoint(required):
            continue
        parts = re.split(r'^##[ \t]+([^\n]+)\n', body, flags=re.M)
        sections = dict(zip(parts[1::2], parts[2::2]))
        missing = []
        for key in SECTIONS:
            value = sections.get(key, '').strip()
            if not value or re.fullmatch(r'(待验证|待填写|未执行|TODO|TBD)[。.]?', value, re.I):
                missing.append(key)
        if missing:
            incomplete.append((scopes, f'{name} 未填写「{"、".join(missing)}」'))
        else:
            covered.update(scopes)
    required.difference_update(covered)
    if required:
        errors.extend(message for scopes, message in incomplete if scopes & required)
        errors.append('请更新 docs/specs/ 下相关规格与执行记录，缺少范围 ' + ', '.join(sorted(required)))
    return errors


def create_spec(slug, title, scopes):
    if not re.fullmatch(r'[a-z][a-z0-9]*(?:-[a-z0-9]+)*', slug):
        raise ValueError('名称必须为小写英文、数字和连字符，例如 workout-history')
    if not title.strip() or len(title.splitlines()) != 1:
        raise ValueError('请输入单行功能标题')
    if not scopes or set(scopes) - SCOPES.keys():
        raise ValueError('可用范围为 ' + ', '.join(SCOPES))
    text = Path('docs/specs/TEMPLATE.md').read_text(encoding='utf-8')
    text = text.replace('涉及范围 `repo`', '涉及范围 ' + '、'.join(f'`{s}`' for s in scopes), 1)
    target = Path(f'docs/specs/{slug}.md')
    with target.open('x', encoding='utf-8') as out:
        out.write(text.replace('# 功能名称', '# ' + title.strip(), 1))
    return target
