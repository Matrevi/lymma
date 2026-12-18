"""仓库级调度和生产镜像校验，不要求本机有容器引擎。"""

import unittest
from unittest.mock import patch

from tools import changes, jobs


class ContainerChecks(unittest.TestCase):
    def test_scope(self):
        self.assertEqual(changes.plan({'docker/README.md'}), ('A', set()))
        self.assertEqual(changes.plan({'docker/compose.yaml'}), ('AG', {'repo'}))
        self.assertEqual(changes.plan({'services/community/Dockerfile'}),
                         ('AFG', {'services/community'}))
        self.assertEqual(changes.plan({'services/runtime/requirements.lock'}),
                         ('AFG', {'services/community', 'services/inference'}))
        self.assertEqual(changes.plan({'docker/compose.yaml', 'apps/ios/X.swift'})[0], 'ABCEFG')

    @patch('tools.jobs.suite')
    def test_service_and_repo_only(self, suite):
        jobs.run('F', {'repo', 'services/inference'})
        suite.assert_called_once_with('services/inference')
        suite.reset_mock()
        jobs.run('F', {'apps', 'services/inference'})
        self.assertEqual({c.args[0] for c in suite.call_args_list},
                         {'tests/integration', 'services/inference'})

    def test_missing_engine_blocks(self):
        with patch('tools.jobs.shutil.which', return_value=None):
            with self.assertRaises(changes.Blocked):
                jobs.run('G', {'repo'})

    def test_image_code(self):
        self.assertEqual(changes.plan({'services/inference/app.py'}),
                         ('AFG', {'services/inference'}))

    @patch('tools.containers.subprocess.run')
    def test_failed_build_only_cleans_up_random_project(self, run):
        from tools.containers import verify
        from subprocess import CalledProcessError
        with patch('tools.containers.engine'), patch('tools.containers.configuration'):
            run.side_effect = [CalledProcessError(1, 'up'), None]
            with self.assertRaises(CalledProcessError):
                verify()
        start, cleanup = [item.args[0] for item in run.call_args_list]
        project = start[start.index('-p') + 1]
        self.assertRegex(project, r'^lymma-ci-[a-f0-9]{32}$')
        self.assertEqual(cleanup[cleanup.index('-p') + 1], project)
        self.assertIn('down', cleanup)
        self.assertIn('--volumes', cleanup)

    @patch('tools.containers.shutil.which', return_value='/mock/docker')
    @patch('tools.containers.subprocess.run')
    def test_daemon_down_blocks(self, run, _):
        from tools.containers import verify
        run.return_value.returncode = 1
        with self.assertRaises(changes.Blocked):
            verify()

    def test_volume_isolation(self):
        from tools.containers import check_storage
        volume = {'name': 'lymma-ci-123_community-data'}
        mount = {'source': 'community-data', 'type': 'volume', 'target': '/data'}
        config = {'name': 'lymma-ci-123', 'volumes': {'community-data': volume},
                  'services': {'community': {'volumes': [mount]}}}
        check_storage(config)
        for invalid in ({'name': 'lymma-dev_community-data'}, {'external': True}):
            with patch.dict(volume, invalid):
                with self.assertRaises(ValueError):
                    check_storage(config)
        with patch.dict(mount, {'target': '/other'}):
            with self.assertRaises(ValueError):
                check_storage(config)

    def test_production_pinning(self):
        from tools.containers import pinned
        self.assertTrue(pinned('registry.example:5000/lymma/community@sha256:' + 'c'*64))
        for invalid in ('', 'example:latest', 'a@sha256:ff', 'a@sha256:' + 'g'*64,
                        'a@sha256:' + 'a'*64 + ' '):
            self.assertFalse(pinned(invalid))
