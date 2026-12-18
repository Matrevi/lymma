"""从同一 Git 提交构建和校验可复现的仓库辅助包。"""

import hashlib
import json
import zipfile

from .changes import REPO_FILES, git, paths, revision
from .checks import private

ARCHIVE = 'luckystar-repo.zip'
MANIFEST = 'manifest.json'


def include(path):
    if private(path):
        return False
    return (path in REPO_FILES or path.endswith('.md')
            or path.startswith(('tools/', 'tests/test_repo', 'ci/')) and path.endswith(('.py', '.sh'))
            or path.startswith('.agents/skills/') and path.endswith('/agents/openai.yaml')
            or path.startswith('assets/') and path.endswith('.svg'))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def snapshot():
    if git('status', '--porcelain', '--untracked-files=all'):
        raise ValueError('交付要求工作区干净，请先确认并提交本次改动')
    commit = revision('HEAD')
    result = {}
    for entry in sorted(paths('ls-tree', '-rz', commit)):
        header, path = entry.split('\t', 1)
        mode, _, obj = header.split()
        if include(path):
            if mode not in ('100644', '100755'):
                raise ValueError(f'{path} 不能归档链接或子模块')
            result[path] = (int(mode, 8), git('cat-file', 'blob', obj))
    return commit, result


def manifest(commit, members, file):
    return {
        'format': 1, 'commit': commit, 'archive': ARCHIVE,
        'sha256': digest(file.read_bytes()),
        'files': {path: digest(data) for path, (_, data) in members.items()},
    }


def verify(directory):
    commit, members = snapshot()
    target = directory / ARCHIVE
    if json.loads((directory / MANIFEST).read_text('utf-8')) != manifest(commit, members, target):
        raise ValueError('提交、文件清单或归档摘要不匹配')
    with zipfile.ZipFile(target) as archive:
        if archive.namelist() != sorted(members):
            raise ValueError('归档文件列表与提交不符')
        for name, (mode, data) in members.items():
            if archive.read(name) != data or archive.getinfo(name).external_attr >> 16 != mode:
                raise ValueError(f'{name} 内容或模式不匹配')
    return digest(target.read_bytes())


def build(directory):
    commit, members = snapshot()
    directory.mkdir(exist_ok=True)
    target = directory / ARCHIVE
    # ZIP_STORED 与固定时间避免 zlib 版本、时区或本机文件时间影响结果。
    with zipfile.ZipFile(target, 'w', compression=zipfile.ZIP_STORED) as archive:
        for name in sorted(members):
            mode, data = members[name]
            item = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            item.create_system = 3
            item.external_attr = mode << 16
            archive.writestr(item, data)
    info = manifest(commit, members, target)
    (directory / MANIFEST).write_text(json.dumps(info, indent=2, sort_keys=True) + '\n', encoding='utf-8')
    return verify(directory)
