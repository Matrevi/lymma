"""核对或追加内置手机账号的合成资料。只读仓库固定文件，不接收手机或外部数据。"""

import argparse
import json
import os
import re

from . import showcase
from .deploy import ROOT, cli, require

SOURCE = ROOT / 'apps/ios/PreviewSupport/BuiltInCatalogue.swift'


def records():
    raw = SOURCE.read_text().split('#"""')
    require(len(raw) == 2 and raw[1].count('"""#') == 1, '手机资料格式变化')
    data = json.loads(raw[1].split('"""#')[0])
    require(set(data) == {'badges', 'weeks', 'following', 'joined', 'chats', 'requests', 'stories'},
            '意外的资料字段')
    authors = {post['name']: post['author'] for post in showcase.stories()}
    circles = {'running', 'cycling', 'racket', 'strength'}
    require(set(data['following']) <= authors.keys() and set(data['joined']) <= circles, '关系引用不符')
    require(set(data['badges']) <= set(range(1, 13)) and
            all(re.fullmatch('[0-4]{7}', week) for week in data['weeks']), '主页字段不符')

    edition = 'phone-' + showcase.digest(showcase.dump(data))
    rows = {}
    people = set()
    for kind in ('chats', 'requests'):
        for item in data.pop(kind):
            name = item['name']
            require(name in authors and name not in people, '请核对好友及申请人')
            people.add(name)
            if kind == 'chats':
                require(set(item) == {'name', 'unread', 'messages'} and
                        0 <= item['unread'] <= len(item['messages']) and
                        all(set(line) in ({'minutes', 'text'}, {'minutes', 'text', 'mine'})
                            for line in item['messages']), '会话字段不符')
            else:
                require(set(item) == {'name', 'minutes', 'text'}, '申请字段不符')
            rows[kind + '-' + authors[name]] = item
    for story in data.pop('stories'):
        key = 'circle-' + story['id']
        require(set(story) == {'id', 'circle', 'author', 'text', 'likes', 'replyBy', 'reply'}
                and story['circle'] in circles and story['author'] in authors
                and story['replyBy'] in authors and key not in rows, '圈内动态字段或引用不符')
        rows[key] = story
    rows['profile'] = data
    return [dict(edition=edition, story=key, payload=showcase.dump(value)) for key, value in rows.items()]


def run(mode):
    batch = records()
    showcase.target(False)
    edition = batch[0]['edition']

    def current():
        result = cli('table', 'read', 'stories', *showcase.TARGET, '--limit', '100', '--count', '--filters',
                     showcase.dump([dict(column='edition', op='eq', value=edition)]))
        require(not result['truncated'] and result['total'] == len(result['rows']), '回读被截断')
        return sorted(result['rows'])

    existing = current()
    if not existing and mode == 'check':
        print(edition, '待追加', len(batch), '条，未写入')
        return
    if not existing and mode == 'apply':
        cli('table', 'insert', 'stories', *showcase.TARGET, '--json', showcase.dump(batch))
        existing = current()
    require(existing == sorted([r['edition'], r['story'], r['payload']] for r in batch),
            '回读与预期不符，不覆盖现有资料')
    print(edition, '逐条回读一致', len(existing))


if __name__ == '__main__':
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['check', 'apply', 'verify'], nargs='?', default='check')
    run(parser.parse_args().mode)
