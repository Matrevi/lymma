"""只使用项目内审核过的合成资料。首次 provision，后续 apply / verify。"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

from . import deploy
from .core_release import questions
from .deploy import WORKSPACE, cli, require
from .native_stage import HOME

APP = 'lymmashowcase'
TARGET = ('-w', WORKSPACE, '-a', APP)
NAME = 'Lymma Showcase'
TABLES = {'stories': (['edition', 'story', 'payload'], ['edition', 'story']),
          'events': (['room', 'seq', 'payload'], ['room', 'seq'])}


def stories():
    """旧版 Swift 样本是唯一来源。不能解析时停止，禁止生成残缺的发布包。"""
    swift = (deploy.ROOT / 'apps/ios/Features/Community/CommunityPost.swift').read_text()
    authors = dict(re.findall(r'let (\w+) = PostAuthor\("([^"]+)",', swift))
    parts = swift.split('static var samples: [CommunityPost] {')[1].split('CommunityPost(id: ')[1:]
    output = []
    for part in parts:
        key, author, title, body, cover = re.match(
            r'"(\w+)", author: (\w+), title: "([^"]+)",\s+text: ("[^"]+"),\s+cover: \.(\w+)', part).groups()
        circle = re.search(r'(?:alsoIn: \.|feed: \.circle\(\.)(\w+)', part)
        comments = [dict(name=authors[who], text=json.loads(text))
                    for who, text in re.findall(r'PostComment\((\w+), ("[^"]+")\)', part)]
        require(part.count('PostComment(') == len(comments), '样例评论结构变化')
        output.append(dict(id=key, author=author, name=authors[author], title=title,
                           text=json.loads(body), cover=cover, circle=circle[1] if circle else '',
                           feed='circle' if 'feed: .circle' in part else
                           'following' if 'feed: .following' in part else 'recommended',
                           likes=int(re.search(r'likes: (\d+)', part)[1]), comments=comments))
    require(len(output) == len({p['id'] for p in output}) == 33, '故事数量或标识变化')
    return output


def dump(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(',', ':'))


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()[:20]


def build():
    posts = stories()
    edition = digest(dump(posts))
    records = [dict(edition=edition, story=p['id'], payload=dump(p)) for p in posts]
    template = Path(__file__).with_suffix('.js').read_text()
    source = (template.replace('__EDITION__', edition).replace('__STORIES__', dump([p['id'] for p in posts]))
              .replace('__KNOWLEDGE__', dump(deploy.build()[0])).replace('__QUIZ__', dump(questions())))
    require(len(source.encode()) < 256 * 1024, '函数超出限制')
    version = digest(source)
    return records, version, source.replace('__VERSION__', version)


def close_requests():
    response = cli('app', 'update', *TARGET, '--requests-open', 'false')
    require(response.get('requests_open') is False, '未确认访问申请关闭')


def check_schema(target, tables):
    require({x['name'] for x in cli('table', 'list', *target)['tables']} == set(tables), '表集合变化')
    for table, (columns, keys) in tables.items():
        d = cli('table', 'describe', table, *target)
        require(d['primary_key'] == keys and [v['name'] for v in d['columns']] == columns and
                all(not v['nullable'] and v['type_name'] == ('INTEGER' if v['name'] == 'seq' else 'VARCHAR')
                    for v in d['columns']), '字段或主键不匹配')


def target(provision):
    deploy.check_target(owner_only=provision)
    info = cli('workspace', 'info', *TARGET[:2], '--no-upgrade')
    app = next((a for a in info['apps'] if a['app'] == APP), None)
    if not app:
        require(provision, '需要显式执行 provision')
        path = HOME / 'showcase.token'
        require(HOME.is_dir() and not HOME.is_symlink() and not HOME.stat().st_mode & 0o077
                and not path.exists() and not path.is_symlink(), '核对运行目录')
        tables = [dict(name=name, primary_key=keys, columns=[
            dict(name=c, type='INTEGER' if c == 'seq' else 'VARCHAR', nullable=False) for c in columns])
                  for name, (columns, keys) in TABLES.items()]
        config = dict(machine_credential=dict(name='lymma-showcase', role='member'), tables=tables)
        result = cli('app', 'create', NAME, '--slug', APP, *TARGET[:2], '--description',
                     'Lymma 私有合成演示，仅允许网关访问', '--json', dump(config))
        secret = result['machine_credential']['secret']
        require(secret.startswith('atomhouse_app_'), '服务凭据不可用')
        with path.open('x') as file:
            os.fchmod(file.fileno(), 0o600)
            file.write(secret)
        close_requests()
        return target(False)
    require(app['name'] == NAME and app['workspace'] == WORKSPACE and not app.get('requests_open'),
            '专用应用不符')
    require(not cli('site', 'status', *TARGET)['sites'], '不得提供公开站点')
    check_schema(TARGET, TABLES)
    role = next(r for r in cli('app', 'role', 'list', *TARGET)['roles'] if r['name'] == 'member')
    require(not role['covers_every_table'] and sorted(t['table_name'] for t in role['tables']
            if t['can_read'] and t['can_write']) == sorted(TABLES), '服务角色不符')
    print('私有应用、角色与表结构核对通过', flush=True)


def release(mode):
    records, version, source = build()
    target(mode == 'provision')
    if mode == 'provision':
        return
    edition = records[0]['edition']

    def current():
        data = cli('table', 'read', 'stories', *TARGET, '--limit', '40', '--count', '--filters',
                   dump([dict(column='edition', op='eq', value=edition)]))
        require(not data['truncated'] and data['total'] == len(data['rows']), '内容截断')
        return sorted(data['rows'])

    fns = cli('fn', 'list', *TARGET)['functions']
    require(all(f['name'] == 'social' and f['method'] == 'post' and not f['ai_tool']
                and (f['ai_tool_description'] or '').startswith('Lymma showcase ') for f in fns), '函数清单不符')

    existing = current()
    if not existing and mode == 'check':
        subprocess.run(['node', '--check', '-'], input=source.encode(), check=True, timeout=10)
        print('新内容待写入，写后必须校验并模拟通过才能切换函数')
        return
    if mode == 'apply':
        close_requests()
    if not existing and mode == 'apply':
        cli('table', 'insert', 'stories', *TARGET, '--json', dump(records))
        existing = current()
    require(existing == sorted([r['edition'], r['story'], r['payload']] for r in records),
            '故事回读不符，禁止切换版本')
    def health(path=None):
        args = ('test', 'social', '--file', str(path)) if path else ('call', 'social')
        response = cli('fn', *args, *TARGET, '--method', 'POST', '--body', dump(dict(action='health')))
        require(response['status'] == 200 and (not path or response['dry_run'] and
                not response['suppressed_writes']), '健康检查异常')
        return response['body']

    expected = dict(environment='showcase', version=version, count=33, cards=12, questions=24)
    if mode != 'verify':
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'social.js'
            path.write_text(source)
            require(health(path) == expected, '模拟未通过')
            if mode == 'check':
                return
            if not fns or health() != expected:
                cli('fn', 'deploy', 'social', *TARGET, '--file', str(path), '--method', 'post',
                    '--no-ai-tool', '--description', 'Lymma showcase ' + version)
    require(health() == expected, '已部署函数与本地不符')
    url = f'https://atomhouse.cn/api/v1/workspaces/{WORKSPACE}/apps/{APP}/fn/social'
    status = subprocess.check_output(['curl','-q','-sS','--max-time','10','-o',os.devnull,
                                      '-w','%{http_code}',url],timeout=12)
    require(status in (b'401', b'403'), '未确认匿名访问被拒')
    print('云端故事 33 篇，知识 12 张，问题 24 道，版本', version)


if __name__ == '__main__':
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['provision','check','apply','verify'])
    release(parser.parse_args().mode)
