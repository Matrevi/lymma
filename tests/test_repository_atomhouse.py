"""知识卡发布仅用本地夹具。仓库检查不借用真实会话。"""

import contextlib
import io
import json
import shutil
import subprocess
import unittest
from unittest.mock import patch

from tools.atomhouse import deploy as d


class KnowledgeTests(unittest.TestCase):
    def test_source_boundaries(self):
        cards, version, js = d.build()
        self.assertEqual(len(cards), 12)
        self.assertIn(version, js)
        self.assertEqual(set(cards[0]), {'id', 'category', 'muscles', 'title', 'credit', 'url', 'summary'})
        self.assertNotIn('quiz_', js)
        self.assertNotIn('post_', js)
        seed = d.SEED.read_text(encoding='utf-8')
        for invalid in (seed.replace('know_01', 'know_02'), seed.replace('https://', 'http://'),
                        seed.replace('www.bilibili.com', 'example.org'), seed + '\n| `know_x` |'):
            with self.assertRaises(ValueError):
                d.parse_cards(invalid)

    @unittest.skipUnless(shutil.which('node'), '仅发布机需要 Node')
    def test_runtime(self):
        cards, version, js = d.build()
        cases = list(d.cases(cards)) + [
            ({'category': ' 训练技术 '}, {'items': cards[:5]}),
            ({'q': 'issn'}, {'items': [cards[8]]}),
            ({'muscle': '臂'}, {'items': [c for c in cards if '臂' in c['muscles']]}),
            ({'q': ['a']}, {'error': 'invalid_query'}),
        ]
        queries = json.dumps([q for q, _ in cases])
        code = js + '\nconsole.log(JSON.stringify(' + queries + '.map(query => handler({query}))))'
        output = subprocess.check_output(['node', '-'], input=code.encode())
        self.assertEqual(json.loads(output), [dict(revision=version, **body) for _, body in cases])

    def test_owner_and_target_required(self):
        for workspace in ('wrong', d.WORKSPACE):
            info = dict(workspace=dict(slug=workspace, role='member', read_only=False), apps=[])
            with patch.object(d, 'cli', side_effect=[dict(base_url='https://atomhouse.cn'), info]):
                with self.assertRaises(ValueError):
                    d.check_target()

    def test_anonymous_access_fails_closed(self):
        for status in (b'200', b'302', b'404', b'500'):
            with patch.object(d.subprocess, 'run') as run:
                run.return_value.stdout, run.return_value.returncode = status, 0
                with self.assertRaises(ValueError):
                    d.check_private()

    def test_non_managed_function_is_preserved(self):
        for method, ai, desc in [('post', False, 'Lymma knowledge ' + 'a' * 20),
                                 ('get', True, 'Lymma knowledge ' + 'a' * 20),
                                 ('get', False, 'unrelated')]:
            fn = dict(name=d.NAME, method=method, ai_tool=ai, ai_tool_description=desc)
            with patch.object(d, 'cli', return_value=dict(functions=[fn])):
                with self.assertRaises(ValueError):
                    d.live_version()

    def test_deployment_order(self):
        cards, revision, _ = d.build()
        expected = {json.dumps(q): dict(revision=revision, **body) for q, body in d.cases(cards)}
        for action, initial, fail, writes in [
            ('check', None, '', 0), ('verify', revision, '', 0),
            ('apply', None, 'test', 0), ('apply', revision, '', 0),
            ('apply', None, '', 1), ('apply', 'a' * 20, 'call', 1),
        ]:
            with self.subTest(action=action, initial=initial, fail=fail):
                state = {'revision': initial, 'writes': 0, 'calls': []}

                def fake(*args):
                    op = args[1]
                    state['calls'].append(op)
                    if op == 'list':
                        fn = dict(name=d.NAME, method='get', ai_tool=False,
                                  ai_tool_description='Lymma knowledge ' + (state['revision'] or ''))
                        return dict(functions=[fn] if state['revision'] else [])
                    if op == 'deploy':
                        state['writes'] += 1
                        state['revision'] = args[-1].split()[-1]
                        return {}
                    if args[-1] == '{"q":"lymma-absent"}':
                        return dict(status=200, body=dict(revision=state['revision'], items=[]))
                    query = json.loads(args[-1])
                    return dict(status=500 if op == fail else 200, dry_run=op == 'test',
                                suppressed_writes=[], body=expected[json.dumps(query)])

                with patch.object(d, 'check_target'), patch.object(d, 'check_private'), \
                        patch.object(d, 'cli', side_effect=fake), contextlib.redirect_stdout(io.StringIO()):
                    if fail:
                        with self.assertRaises(ValueError):
                            d.run(action)
                    else:
                        d.run(action)
                self.assertEqual(state['writes'], writes)
                if writes:
                    self.assertLess(state['calls'].index('test'), state['calls'].index('deploy'))
                    self.assertLess(state['calls'].index('deploy'), len(state['calls']) - 1 - state['calls'][::-1].index('call'))
