"""只读核对仓库的离线合成资料。"""
import hashlib
import json
import re

from .contract_audit import ROOT, require


def stories():
    """旧版 Swift 样本是唯一来源。不能解析时停止，禁止生成残缺的发布包。"""
    swift = (ROOT / 'apps/ios/Features/Community/CommunityPost.swift').read_text()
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


SOURCE = ROOT / 'apps/ios/PreviewSupport/BuiltInCatalogue.swift'


def records():
    raw = SOURCE.read_text().split('#"""')
    require(len(raw) == 2 and raw[1].count('"""#') == 1, '手机资料格式变化')
    data = json.loads(raw[1].split('"""#')[0])
    require(set(data) == {'badges', 'weeks', 'following', 'joined', 'chats', 'requests', 'stories'},
            '意外的资料字段')
    authors = {post['name']: post['author'] for post in stories()}
    circles = {'running', 'cycling', 'racket', 'strength'}
    require(set(data['following']) <= authors.keys() and set(data['joined']) <= circles, '关系引用不符')
    require(set(data['badges']) <= set(range(1, 13)) and
            all(re.fullmatch('[0-4]{7}', week) for week in data['weeks']), '主页字段不符')

    edition = 'phone-' + digest(dump(data))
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
    return [dict(edition=edition, story=key, payload=dump(value)) for key, value in rows.items()]
