"""从可信 main 检出开始。在一次性 CI 工作区合并同仓库 PR，不推送。"""

import json
import os
import re
import subprocess
import sys


def git(*args):
    return subprocess.check_output(['git', *args], text=True).strip()


def commit(ref):
    return git('rev-parse', '--verify', '--end-of-options', ref + '^{commit}')


def prepare(env):
    head = commit('HEAD')
    if head != commit('refs/remotes/origin/main') or git('status', '--porcelain'):
        raise ValueError('请从干净的 origin/main 检出开始')
    event = env.get('giteeActionType', '').upper()
    pr = env.get('giteePullRequestIid') or env.get('giteePullRequestId')
    tag = env.get('CANDIDATE', '').strip()
    if pr or 'PULL' in event or 'MERGE' in event:
        branch = env.get('giteeSourceBranch', '')
        if tag or not branch or env.get('giteeTargetBranch') != 'main':
            raise ValueError('仅处理目标为 main 的合并请求')
        for part in ('Namespace', 'RepoName'):
            if env.get('giteeSource' + part) != env.get('giteeTarget' + part):
                raise ValueError('外部仓库合并请求须另行隔离评审')
        ref = 'refs/remotes/origin/' + branch
        git('check-ref-format', ref)
        source = commit(ref)
        if source != env.get('giteePullRequestLastCommit'):
            raise ValueError('源分支已更新或事件缺少源提交，请重建')
        git('-c', 'user.name=CI', '-c', 'user.email=ci@localhost',
            'merge', '--no-ff', '--no-commit', source)
        return dict(mode='pr', base=head, source=source, main=head, tree=git('write-tree'))
    if tag:
        if event or not re.fullmatch(r'v\d+\.\d+\.\d+(?:-rc\.\d+)?', tag):
            raise ValueError('候选仅接受手动构建的版本标签')
        if commit('refs/tags/' + tag) != head:
            raise ValueError('标签没有指向已检出的 main 提交')
    after = env.get('giteeAfterCommitSha') or env.get('giteeAfter')
    before = env.get('giteeBeforeCommitSha') or env.get('giteeBefore')
    if event or after:
        if after != head or env.get('giteeRef') != 'refs/heads/main':
            raise ValueError('只允许当前 main 推送触发交付')
    if tag:
        base = 'all'
    elif before and not re.fullmatch('0+', before):
        if not re.fullmatch('[0-9a-f]{40,64}', before):
            raise ValueError('无效的基线提交')
        base = commit(before)
    elif not event and not after and len(git('rev-list', '--parents', '-n1', head).split()) > 1:
        base = commit('HEAD^1')
    else:
        base = 'all'
    return dict(mode='candidate' if tag else 'main', base=base, source=head, main=head,
                tree=git('write-tree'), tag=tag)


if __name__ == '__main__':
    try:
        print(json.dumps(prepare(os.environ)))
    except (ValueError, subprocess.CalledProcessError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(1)
