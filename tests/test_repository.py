"""在临时目录验证仓库规则，不触碰真实应用或配对设备。"""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from ci.prepare import prepare
from tools import changes, checks, delivery, jobs
from tools.overlap import assignment, report
from tools.repo import main

ROOT = Path(__file__).resolve().parents[1]


def put(name, body):
    path = Path(name)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding='utf-8')
    return path


class Sandbox(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix='lymma tests ')
        self.addCleanup(folder.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(folder.name)
        # 隔离 Jenkins 与本机 Git 设置，所有提交只在临时目录生成。
        env = patch.dict(os.environ, {'GIT_CONFIG_GLOBAL': os.devnull, 'GIT_CONFIG_NOSYSTEM': '1'})
        env.start()
        self.addCleanup(env.stop)
        for key in ('GIT_DIR', 'GIT_INDEX_FILE', 'GIT_WORK_TREE', 'GIT_COMMON_DIR'):
            os.environ.pop(key, None)
        self.git('init', '-q', '-b', 'main')
        self.git('config', 'user.name', 'Test')
        self.git('config', 'user.email', 'test@localhost')
        self.git('config', 'commit.gpgsign', 'false')
        put('.gitignore', 'build/\n')
        put('README.md', '# Test\n')
        put('docs/specs/TEMPLATE.md', (ROOT / 'docs/specs/TEMPLATE.md').read_text(encoding='utf-8'))
        self.base = self.commit()

    @staticmethod
    def git(*args):
        return changes.git(*args).decode().strip()

    def commit(self):
        self.git('add', '-A')
        self.git('commit', '-qm', 'fixture', '-m', 'Co-authored-by: Codex <noreply@openai.com>')
        return self.git('rev-parse', 'HEAD')


class ScopeTests(Sandbox):
    def test_docs_and_assets(self):
        docs = {'apps/ios/README.md', 'assets/badges/badge-ios.svg',
                'assets/previews/training-preview.svg', 'assets/media/lymma-pitch.pptx',
                'LICENSE', 'assets/LICENSE', 'cover.jpg', 'deck.pdf', 'THIRD_PARTY_NOTICES.md'}
        self.assertEqual(changes.plan(docs), ('A', set()))
        for name in ['avatars/avatar.png', 'content/muscles-front.svg', 'lymma-logo-icon.png']:
            with self.subTest(name=name):
                self.assertEqual(changes.plan(docs | {'assets/' + name})[0], 'ABCEF')

    def test_live_link_swift_package_uses_apple_node(self):
        self.assertEqual(changes.plan({'tests/integration/live-link/Package.swift'}), ('ABCEF', {'apps'}))
        self.assertEqual(changes.plan({'tests/integration/live-link/README.md'}), ('A', set()))
        self.assertEqual(changes.plan({'tests/integration/test_events.py'}), ('AF', {'apps'}))

    @patch('tools.jobs.configure_xcode')
    @patch('tools.jobs.executable')
    @patch('tools.jobs.run_tests')
    def test_swift_checks_both_protocol_implementations(self, tests, _tool, _configure):
        paths = ['packages/training-core', 'apps/watchos/Packages/MotionKit', 'tests/integration/live-link']
        for path in paths:
            put(Path(path) / 'Package.swift', '')
        jobs.swift()
        self.assertEqual([case.args[0] for case in tests.call_args_list],
                         [['swift', 'test', '--package-path', path] for path in paths])

    def test_removed_prototype_paths_follow_apps_without_masking_new_products(self):
        old = {'Watch/Example.swift', 'Mobile/Config/Info.plist'}
        self.assertEqual(changes.plan(old), ('ABCEF', {'apps'}))
        self.assertEqual(changes.plan(old | {'services/sync/Makefile'}), ('ABCDEF', {'apps', 'services/sync'}))
        put('Watch/Example.swift', '')
        self.assertEqual(changes.plan(old)[0], 'ABCDEF')

    def test_move_document_assets(self):
        old = put('assets/badge-ios.svg', '<svg/>')
        preview = put('assets/training-preview.svg', '<svg/>')
        base = self.commit()
        for path, folder in [(old, 'badges'), (preview, 'previews')]:
            target = path.parent / folder
            target.mkdir()
            path.rename(target / path.name)
        self.assertEqual(changes.plan(changes.changed(base)), ('A', set()))

    def test_asset_layout(self):
        put('assets/README.md', '# 素材')
        put('assets/LICENSE', 'MIT License')
        put('assets/badges/README.md', '![iOS](badge-ios.svg)')
        put('assets/badges/badge-ios.svg', '<svg/>')
        put('assets/previews/training-preview.svg', '<svg/>')
        put('assets/lymma-logo-icon.svg', '<svg/>')
        self.assertFalse([e for e in checks.check(set()) if e.startswith('assets/')])
        put('assets/LICENSE.bak', 'old license')
        put('assets/badge-ios.svg', '<svg/>')
        put('assets/avatars/lymma-logo-icon.svg', '<svg/>')
        errors = checks.check(set())
        self.assertTrue(any(e.startswith('assets/LICENSE.bak ') for e in errors))
        self.assertTrue(any(e.startswith('assets/badge-ios.svg ') for e in errors))
        self.assertTrue(any('assets/avatars/lymma-logo-icon.svg Logo' in e for e in errors))

    def test_rename_and_untracked(self):
        put('services/sync/old name', 'test')
        self.commit()
        Path('apps/ios').mkdir(parents=True)
        Path('services/sync/old name').rename('apps/ios/new name')
        update = changes.changed('HEAD')
        self.assertEqual(update, {'services/sync/old name', 'apps/ios/new name'})
        self.assertEqual(changes.plan(update), ('ABCDEF', {'services/sync', 'apps'}))
        self.git('add', '-A')
        self.assertEqual(changes.changed('HEAD'), update)

    def test_specific_services(self):
        self.assertEqual(changes.plan({'services/inference/config.yaml'})[0], 'AF')
        self.assertEqual(changes.plan({'services/sync/a', 'services/community/b'})[0], 'ADF')
        self.assertEqual(changes.plan({'unknown.bin'})[0], 'ABCDEF')

    def test_spec_creation_and_guard(self):
        put('tools/example.py', '')
        with self.assertRaises(ValueError):
            changes.create_spec('../escape', '测试', ['repo'])
        with self.assertRaises(ValueError):
            changes.create_spec('example', '测试', ['other'])
        spec = changes.create_spec('example', '测试', ['repo'])
        with self.assertRaises(FileExistsError):
            changes.create_spec('example', '覆盖', ['repo'])
        self.assertTrue(changes.spec_errors(changes.changed('HEAD'), changes.files()))
        text = spec.read_text('utf-8')
        for section in changes.SECTIONS:
            text = text.replace('## ' + section, '## ' + section + '\n已核对')
        put(spec, text)
        # 同模块另有尚未开发的草稿时，已完成规格仍可作为本次验证依据。
        changes.create_spec('draft', '后续工具', ['repo'])
        self.assertEqual(changes.spec_errors(changes.changed('HEAD'), changes.files()), [])
        put('apps/ios/new', 'test')
        self.assertTrue(changes.spec_errors(changes.changed('HEAD'), changes.files()))

    def test_draft_is_allowed_without_code(self):
        changes.create_spec('draft', '待开发', ['apps', 'services/sync'])
        self.assertEqual(changes.spec_errors(changes.changed('HEAD'), changes.files()), [])

    def test_key_marker_and_bad_logo(self):
        put('assets/Logo.svg', '<svg/>')
        put('marker.txt', '-----BEGIN ' + 'PRIVATE KEY-----')
        errors = checks.check(set())
        self.assertTrue(any('Logo 路径' in e for e in errors))
        self.assertTrue(any('私钥标记' in e for e in errors))

    def test_agent_sync_and_drift(self):
        put('AGENTS.md', '规则')
        put('CLAUDE.md', '旧版')
        self.assertTrue(any('不一致' in e for e in checks.check(set())))
        with patch('sys.argv', ['repo', 'sync-agents']):
            main()
        self.assertEqual(Path('CLAUDE.md').read_bytes(), Path('AGENTS.md').read_bytes())

    def test_blocked_without_targets(self):
        for job in 'BCDEF':
            with self.subTest(job=job), self.assertRaises(changes.Blocked):
                jobs.run(job, set())

    @patch('tools.jobs.sys.platform', 'darwin')
    @patch('tools.jobs.configure_xcode')
    @patch('tools.jobs.executable')
    @patch('tools.jobs.run_tests')
    @patch('subprocess.run')
    def test_apple_defaults_and_overrides(self, build, tests, _tool, _configure):
        def build_app(cmd, check):
            derived = Path(cmd[cmd.index('-derivedDataPath') + 1])
            put(derived / 'Build/Products/Debug-iphoneos/App.app/Watch/Watch.app/Info.plist', '')

        build.side_effect = build_app
        devices = {'IOS_SIMULATOR_ID': 'phone', 'WATCH_SIMULATOR_ID': 'watch'}
        custom = {'XCODE_PROJECT': 'custom.xcodeproj', 'IOS_SCHEME': 'Phone', 'WATCH_SCHEME': 'Wrist'}
        for env, project, schemes in [({}, 'apps/lymma.xcodeproj', ['lymma', 'lymma-watch']),
                                      (custom, 'custom.xcodeproj', ['Phone', 'Wrist'])]:
            with self.subTest(project=project), patch.dict(os.environ, {**devices, **env}, clear=True):
                put(Path(project) / 'project.pbxproj', '')
                tests.reset_mock()
                build.reset_mock()
                jobs.apple()
                commands = [call.args[0] for call in tests.call_args_list]
                self.assertEqual([cmd[cmd.index('-project') + 1] for cmd in commands], [project] * 2)
                self.assertEqual([cmd[cmd.index('-scheme') + 1] for cmd in commands], schemes)
                builds = [call.args[0] for call in build.call_args_list]
                self.assertEqual(len(builds), 2)
                for option in ('CODE_SIGNING_ALLOWED=NO', 'CODE_SIGNING_REQUIRED=NO'):
                    for cmd in commands:
                        self.assertNotIn(option, cmd)
                    for cmd in builds:
                        self.assertIn(option, cmd)

    @patch('builtins.print')
    def test_swift_zero_tests(self, _print):
        with patch('subprocess.run', return_value=subprocess.CompletedProcess([], 0, 'Executed 0 tests')):
            with self.assertRaises(ValueError):
                jobs.run_tests(['swift', 'test'])
        with patch('subprocess.run', return_value=subprocess.CompletedProcess([], 0, 'Test run with 2 tests passed')):
            jobs.run_tests(['swift', 'test'])

    def test_junit_must_have_executed_tests(self):
        put('services/sync/Makefile', '')
        for body, valid in [('', False), ('<testcase><skipped/></testcase>', False),
                            ('<testcase><failure/></testcase>', False), ('<testcase/>', True)]:
            def runner(cmd, check):
                put(cmd[-1].split('=', 1)[1], '<testsuite>' + body + '</testsuite>')

            with self.subTest(body=body), patch('subprocess.run', side_effect=runner):
                if valid:
                    jobs.run('D', set())
                else:
                    with self.assertRaises(ValueError):
                        jobs.run('D', set())


class OverlapTests(Sandbox):
    def test_maintainers(self):
        for path, pair in {
            'apps/ios/App/Root.swift': 'PF → PB',
            'apps/ios/Tests/Adapters/Store.swift': 'PB → PF',
            'apps/watchos/UITests/Workout.swift': 'WF → WB',
            'apps/watchos/Contracts/Session.swift': 'WB → WF',
            'apps/watchos/Info.plist': 'PF → WB',
            'apps/lymma.xcodeproj/project.pbxproj': 'PF → WB',
            'packages/training-core/Package.swift': 'PB → WB',
            'packages/training-core/Tests/Fixtures/Sync/ack.json': 'WB → PB',
            'packages/training-core/Sources/TrainingCore/Sync/Event.swift': 'WB → PB',
            'docs/specs/training-interfaces-v1.md': 'WB → PB',
            'tests/integration/Makefile': 'WF → PF',
            'docs/specs/wf-wrist.md': 'WF → WB',
            'apps/watchos/README.md': 'Issue 分配',
            'apps/ios/FeaturesOld/Test.swift': 'Issue 分配',
        }.items():
            with self.subTest(path=path):
                self.assertEqual(assignment(path), pair)

    def test_overlap_default_and_worktree(self):
        self.git('switch', '-qc', 'peer')
        for name in ['README.md', 'local file', 'Count.swift', 'peer only']:
            put(name, 'peer')
        self.git('update-ref', 'refs/remotes/origin/main', self.commit())
        self.git('switch', '-q', 'main')
        put('mine', 'committed')
        head = self.commit()
        put('local file', 'staged')
        self.git('add', 'local file')
        put('README.md', 'unstaged')
        put('count.swift', 'untracked')
        index = self.git('write-tree')
        before = self.git('status', '--porcelain')
        with patch.dict(os.environ, {'BASE': ''}), patch('sys.argv', ['repo', 'overlap']):
            with patch('builtins.print') as output:
                main()
        output.assert_called_once_with(report('origin/main'))
        result = report('peer')
        self.assertIn('重叠 3', result)
        for name in ['README.md', 'local file', 'count.swift', 'Count.swift', 'mine']:
            self.assertIn(name, result)
        self.assertNotIn('peer only', result)
        self.assertEqual(head, self.git('rev-parse', 'HEAD'))
        self.assertEqual(index, self.git('write-tree'))
        self.assertEqual(before, self.git('status', '--porcelain'))

    def test_move_delete_and_independent_changes(self):
        self.git('switch', '-qc', 'peer')
        Path('README.md').unlink()
        self.commit()
        self.git('switch', '-q', 'main')
        put('docs/specs/pf-flow.md', 'independent')
        self.assertIn('重叠 0', report('peer'))
        self.git('mv', 'README.md', 'moved.md')
        result = report('peer')
        self.assertIn('重叠 1', result)
        self.assertIn('README.md', result)
        self.assertIn('moved.md', result)
        self.assertIn('PF → PB', result)

    def test_unknown_ref_or_unrelated_history(self):
        with self.assertRaisesRegex(ValueError, '引用'):
            report('missing-branch')
        self.git('switch', '-q', '--orphan', 'independent')
        put('new', 'unrelated')
        self.commit()
        with self.assertRaisesRegex(ValueError, '共同祖先'):
            report('main')


class RuleTests(unittest.TestCase):
    def test_links(self):
        body = ('[有效](../a%20b.md#标题)\n[失效](../A%20b.md)\n'
                '<img alt="预览" src="../absent.svg">\n![](../image.svg)\n'
                '`[代码](noop)`\n```text\n[示例](none)\n```\n')
        errors = list(checks.markdown('docs/a.md', body, {'a b.md', 'image.svg'}))
        self.assertEqual(len(errors), 3)
        self.assertIn('A b.md', errors[0] + errors[1] + errors[2])
        self.assertTrue(any('替代文本' in e for e in errors))

    def test_svg_and_logo(self):
        self.assertFalse(list(checks.svg('a', b'<svg><g id="ok"/><use href="#ok"/></svg>')))
        self.assertTrue(list(checks.svg('a', b'<svg><image href="remote.svg"/></svg>')))
        self.assertTrue(list(checks.svg('a', b'<svg fill="url(#missing)"/>')))
        self.assertTrue(checks.LOGO.fullmatch('assets/lymma-logo-icon.png'))
        self.assertFalse(checks.LOGO.fullmatch('assets/Logo.png'))

    def test_badge_catalog(self):
        index = 'assets/badges/README.md'
        image = 'assets/badges/badge-ios.svg'
        names = {index, image}
        self.assertEqual(list(checks.markdown(index, '![iOS](badge-ios.svg)', names)), [])
        self.assertTrue(list(checks.markdown(index, '[iOS](badge-ios.svg)', names)))
        link = '[徽章](../../assets/badges/README.md)'
        home = 'docs/i18n/README.zh-CN.md'
        self.assertEqual(list(checks.markdown(home, link, names)), [])
        self.assertTrue(list(checks.markdown(home, '', names)))

    def test_badges_on_homepages(self):
        names = {'assets/badges/README.md', 'assets/badges/badge-ios.svg'}
        for home in checks.HOMEPAGES:
            prefix = '' if home == 'README.md' else '../../'
            link = f'[徽章]({prefix}assets/badges/README.md)'
            image = f'<img src="{prefix}assets/badges/badge-ios.svg" alt="iOS">'
            with self.subTest(home=home):
                self.assertEqual(list(checks.markdown(home, link + '\n' + image, names)), [])
                self.assertTrue(list(checks.markdown(home, image, names)))
        errors = list(checks.markdown('docs/guide.md', '![iOS](../assets/badges/badge-ios.svg)', names))
        self.assertEqual(len(errors), 1)
        self.assertIn('徽章', errors[0])

    def test_forbidden_files(self):
        for name in ['.env.local', 'secret.p12', 'private-data/data.md', 'a.xcresult/info.json',
                     'www/Local.xcconfig', 'secrets.pem', 'logs/workout.mtrace.jsonl']:
            self.assertTrue(checks.private(name))
            self.assertFalse(delivery.include(name))
        self.assertFalse(checks.private('.env.example'))
        self.assertFalse(checks.private('tests/fixtures/squat_clean.mtrace.jsonl'))
        self.assertFalse(checks.private('packages/training-core/Tests/Fixtures/curl_clean.mtrace.jsonl'))

    def test_missing_skill(self):
        self.assertTrue(list(checks.skill('skill', 'example', {})))

    def test_issue_and_pr_templates(self):
        docs = {p: (ROOT / p).read_text('utf-8') for p in [*checks.ISSUES, checks.PR]}
        self.assertEqual(list(checks.templates(docs)), [])
        key = next(iter(checks.ISSUES))
        docs[key] = docs[key].replace('about:', 'other:')
        docs[checks.PR] = docs[checks.PR].replace('## 风险与回退', '')
        self.assertEqual(len(list(checks.templates(docs))), 2)


class DeliveryTests(Sandbox):
    def test_jenkins_delivery_settings(self):
        pipeline = (ROOT / 'Jenkinsfile').read_text(encoding='utf-8')
        self.assertEqual(delivery.ARCHIVE, 'lymma-repo.zip')
        self.assertIn(f'build/dist/{delivery.ARCHIVE}', pipeline)
        self.assertIn("submitter: 'lymma-reviewers'", pipeline)

    def test_reproducible_and_tamper(self):
        put('apps/ios/source', 'not distributed')
        self.commit()
        target = Path('build')
        digest = delivery.build(target)
        self.assertEqual(digest, delivery.build(target))
        self.assertNotIn('apps/ios/source', (target / delivery.MANIFEST).read_text())
        self.assertEqual(digest, delivery.verify(target))
        (target / delivery.ARCHIVE).write_bytes(b'invalid')
        with self.assertRaises(ValueError):
            delivery.verify(target)

    def test_reject_dirty(self):
        put('draft.md', 'pending')
        with self.assertRaises(ValueError):
            delivery.build(Path('build'))


class EventTests(Sandbox):
    def setUp(self):
        super().setUp()
        self.git('update-ref', 'refs/remotes/origin/main', self.base)

    def test_pr_merge(self):
        put('new.md', 'source')
        source = self.commit()
        self.git('update-ref', 'refs/remotes/origin/topic', source)
        self.git('checkout', '-q', '--detach', self.base)
        event = prepare({'giteePullRequestIid': '7', 'giteeTargetBranch': 'main',
                         'giteeSourceBranch': 'topic', 'giteePullRequestLastCommit': source})
        self.assertEqual(event['mode'], 'pr')
        self.assertEqual(changes.changed(event['base']), {'new.md'})
        self.assertEqual(changes.revision('HEAD'), self.base)

    def test_stale_events(self):
        with self.assertRaises(ValueError):
            prepare({'giteeActionType': 'PUSH', 'giteeAfter': '0' * 40, 'giteeRef': 'refs/heads/main'})
        with self.assertRaises(ValueError):
            prepare({'giteePullRequestId': '8', 'giteeTargetBranch': 'main',
                     'giteeSourceBranch': 'main', 'giteePullRequestLastCommit': '0' * 40})

    def test_conflict_stops_build(self):
        put('README.md', 'source')
        source = self.commit()
        self.git('update-ref', 'refs/remotes/origin/topic', source)
        self.git('checkout', '-q', '--detach', self.base)
        put('README.md', 'target')
        target = self.commit()
        self.git('update-ref', 'refs/remotes/origin/main', target)
        with self.assertRaises(subprocess.CalledProcessError):
            prepare({'giteePullRequestIid': '9', 'giteeTargetBranch': 'main',
                     'giteeSourceBranch': 'topic', 'giteePullRequestLastCommit': source})
        self.assertEqual(changes.revision('HEAD'), target)

    def test_tag_and_push(self):
        self.git('tag', 'v1.0.0')
        self.assertEqual(prepare({'CANDIDATE': 'v1.0.0'})['mode'], 'candidate')
        self.assertEqual(prepare({'giteeRef': 'refs/heads/main', 'giteeAfter': self.base,
                                  'giteeBefore': '0' * 40})['base'], 'all')
        with self.assertRaises(ValueError):
            prepare({'CANDIDATE': 'latest'})
