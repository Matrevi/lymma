"""离线检查仓库规则。只输出文件位置与错误类型。"""

import posixpath
import re
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

from .changes import files, spec_errors

PRIVATE_SUFFIX = ('.p12', '.p8', '.pem', '.key', '.cer', '.ipa', '.mobileprovision',
                  '.provisionprofile', '.db', '.mtrace.jsonl', '.sqlite', '.sqlite-wal',
                  '.sqlite-shm', '.xcuserstate')
SYNTHETIC_TRACE_PREFIXES = ('tests/fixtures/', 'packages/training-core/tests/fixtures/')
KEY = re.compile(rb'-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----')
LOGO = re.compile(r'assets/[a-z0-9]+(?:-[a-z0-9]+)*-logo-[a-z0-9]+(?:-[a-z0-9]+)*\.[a-z0-9]+')
LINK = re.compile(r'(!?)\[([^\]\n]*)\]\(\s*(<[^>\n]+>|(?:[^\s()]+|\([^()\n]*\))+)(?:\s+["\'][^"\']*["\'])?\s*\)')
PR = '.gitee/PULL_REQUEST_TEMPLATE.zh-CN.md'
ISSUES = {
    '.gitee/ISSUE_TEMPLATE/bug.md': ('复现步骤', '预期结果', '实际结果'),
    '.gitee/ISSUE_TEMPLATE/feature.md': ('用户场景', '异常与隐私', '验收条件'),
    '.gitee/ISSUE_TEMPLATE/task.md': ('目标与影响范围', '完成条件', '验证与回退'),
}
HOMEPAGES = {'README.md', *(f'docs/i18n/README.{lang}.md' for lang in ('zh-CN', 'ja', 'ko', 'es'))}
BADGE_INDEX = 'assets/badges/README.md'
REQUIRED = {*HOMEPAGES, 'assets/README.md', BADGE_INDEX, 'AGENTS.md', 'CLAUDE.md',
            'DESIGN.md', 'docs/README.md', 'CONTRIBUTING.md', PR, *ISSUES,
            'docs/specs/TEMPLATE.md', 'docs/verification.md', 'ci/README.md', 'Jenkinsfile', 'Makefile'}


def private(path):
    lower = path.lower()
    if lower.endswith('.mtrace.jsonl') and lower.startswith(SYNTHETIC_TRACE_PREFIXES):
        return False
    name = posixpath.basename(lower)
    return (lower.endswith(PRIVATE_SUFFIX) or name == 'local.xcconfig'
            or (name != '.env.example' and (name == '.env' or name.startswith('.env.')))
            or any(p in ('private-data', 'xcuserdata') or p.endswith(('.xcresult', '.xcarchive'))
                   for p in lower.split('/')))


class Links(HTMLParser):
    """处理首页内嵌的 HTML 链接和图片。"""

    def __init__(self):
        super().__init__()
        self.items = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag in ('a', 'img'):
            key = 'src' if tag == 'img' else 'href'
            if key in attrs:
                alt = (attrs.get('alt') or '') if tag == 'img' else None
                self.items.append((self.getpos()[0], attrs[key] or '', alt))


def references(body):
    # 代码块、行内代码和注释中的示例不作为依赖。
    clean = re.sub(r'^```[^\n]*\n.*?^```[ \t]*$|^~~~[^\n]*\n.*?^~~~[ \t]*$|<!--.*?-->',
                   lambda m: '\n' * m[0].count('\n'), body, flags=re.S | re.M)
    clean = re.sub(r'`[^`\n]+`', '', clean)
    parser = Links()
    parser.feed(clean)
    yield from parser.items
    for number, line in enumerate(clean.splitlines(), 1):
        for image, text, target in LINK.findall(line):
            yield number, target.strip('<>'), text if image else None
        definition = re.match(r'^\s*\[[^\]]+\]:\s*(\S+)', line)
        if definition:
            yield number, definition[1].strip('<>'), None


def markdown(path, body, names):
    links, images = set(), set()
    for line, target, alt in references(body):
        location = f'{path}:{line}'
        if alt is not None and not alt.strip():
            yield f'{location} 图片缺少替代文本'
        parts = urlsplit(target)
        if parts.scheme in ('http', 'https', 'mailto'):
            continue
        if parts.scheme or parts.netloc or not target:
            yield f'{location} 链接格式错误'
            continue
        if not parts.path:
            continue
        dest = posixpath.normpath(posixpath.join(posixpath.dirname(path), unquote(parts.path)))
        if dest not in names and dest.rstrip('/') + '/README.md' not in names:
            yield f'{location} 本地引用不存在或大小写不符 {dest}'
        if alt is None:
            links.add(dest)
        else:
            images.add(dest)
            if dest.startswith('assets/badges/') and path != BADGE_INDEX and path not in HOMEPAGES:
                yield f'{location} 徽章仅在仓库首页与 {BADGE_INDEX} 展示，请改为链接'
    if path in HOMEPAGES and BADGE_INDEX not in links:
        yield f'{path} 缺少指向 {BADGE_INDEX} 的链接'
    if path == BADGE_INDEX:
        for name in sorted(names - images):
            if name.startswith('assets/badges/') and name.lower().endswith('.svg'):
                yield f'{name} 未收录到 {BADGE_INDEX}'


def svg(path, data):
    root = ET.fromstring(data)
    if root.tag.split('}')[-1] != 'svg':
        yield f'{path} 根元素应为 svg'
    ids = {node.get('id') for node in root.iter() if node.get('id')}
    for node in root.iter():
        for key, value in node.attrib.items():
            if key.split('}')[-1] == 'href' and not (value.startswith('#') and value[1:] in ids):
                yield f'{path} SVG 引用了外部或缺失的资源'
        for target in re.findall(r'url\(\s*([^)]*?)\s*\)', ' '.join(node.attrib.values()) + (node.text or '')):
            target = target.strip('"\'')
            if not target.startswith('#') or target[1:] not in ids:
                yield f'{path} SVG 的材质或资源引用无效'


def field(body, key):
    match = re.search(r'^ *' + re.escape(key) + r':[ \t]+([^\n]+)$', body, re.M)
    return match[1].strip().strip('"\'') if match else ''


def templates(docs):
    for path, sections in ISSUES.items():
        header = docs.get(path, '').split('---', 2)
        if (len(header) != 3 or header[0] or not field(header[1], 'name')
                or not field(header[1], 'about')):
            yield f'{path} 需要有效的 name 和 about'
        elif any(f'## {title}' not in header[2].splitlines() for title in sections):
            yield f'{path} 缺少必要的 Issue 栏目'
    pr = docs.get(PR, '')
    if any(item not in pr for item in ('Issue', 'Spec', '## 验证结果', '## 风险与回退', '- [ ]')):
        yield f'{PR} 缺少关联、验证或回退检查项'


def skill(directory, name, docs):
    spec = docs.get(directory + '/SKILL.md', '').split('---', 2)
    config = docs.get(directory + '/agents/openai.yaml', '')
    if (len(spec) != 3 or spec[0] or field(spec[1], 'name') != name
            or not field(spec[1], 'description') or not spec[2].strip()):
        yield f'{directory}/SKILL.md 技能名、说明或正文错误'
    if (not config.startswith('interface:') or not field(config, 'display_name')
            or not 25 <= len(field(config, 'short_description')) <= 64
            or '$' + name not in field(config, 'default_prompt')):
        yield f'{directory}/agents/openai.yaml 技能配置或调用示例错误'


def check(changes):
    names = files()
    errors = [f'{p} 缺少必需文件' for p in sorted(REQUIRED - names)]
    index, docs, skills, safe = {}, {}, set(), set()
    for name in sorted(names):
        path = Path(name)
        if path.is_symlink() or not path.is_file():
            errors.append(f'{name} 只允许仓库内普通文件')
            continue
        if private(name):
            errors.append(f'{name} 禁止提交个人数据、签名或本机配置')
            continue
        if name.casefold() in index:
            errors.append(f'{name} 与 {index[name.casefold()]} 大小写冲突')
        index[name.casefold()] = name
        if re.search(r'(^|[-_.])logo([-_.]|$)', path.name, re.I):
            if not LOGO.fullmatch(name):
                errors.append(f'{name} Logo 路径或命名错误')
        elif path.parent == Path('assets') and name not in {'assets/README.md', 'assets/LICENSE'}:
            errors.append(f'{name} 请按用途放入 assets/ 子目录')
        with path.open('rb') as stream:
            if KEY.search(stream.read(65536)):
                errors.append(f'{name} 检测到私钥标记')
        if name.startswith('.agents/skills/'):
            skills.add('/'.join(name.split('/')[:3]))
        try:
            if name.endswith(('.md', '/agents/openai.yaml')):
                docs[name] = path.read_text(encoding='utf-8')
            if name.endswith('.md'):
                errors.extend(markdown(name, docs[name], names))
            elif name.lower().endswith('.svg'):
                errors.extend(svg(name, path.read_bytes()))
            safe.add(name)
        except (ValueError, ET.ParseError) as exc:
            errors.append(f'{name} 内容格式错误 {type(exc).__name__}')
    for folder in sorted(skills):
        errors.extend(skill(folder, posixpath.basename(folder), docs))
    errors.extend(templates(docs))
    if {'AGENTS.md', 'CLAUDE.md'} <= safe and Path('AGENTS.md').read_bytes() != Path('CLAUDE.md').read_bytes():
        errors.append('CLAUDE.md 与 AGENTS.md 不一致，请执行 make sync-agents')
    matrix = docs.get('docs/verification.md', '')
    for prefix, minimum in [('D', 12), ('UI', 8), ('F', 16)]:
        numbers = re.findall(r'^\| ' + prefix + r'(\d+)\s', matrix, re.M)
        if len(numbers) < minimum or numbers != [f'{i:02d}' for i in range(1, len(numbers) + 1)]:
            errors.append(f'docs/verification.md {prefix} 验收编号缺失或重复')
    errors.extend(spec_errors(changes, safe))
    return errors
