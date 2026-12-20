"""仓库检查仅做离线盘点和函数契约回归。"""
import json
import unittest

from tools.lan import catalogue, contract_audit


class LANInventoryTests(unittest.TestCase):
    def test_mobile_inventory(self):
        paths = contract_audit.inventory()
        self.assertEqual(44, len(paths))
        self.assertIn(('GET','/v1/posts'),paths)
        self.assertIn(('DELETE','/v1/agent/memory'),paths)

    def test_catalogue(self):
        posts = catalogue.stories()
        self.assertEqual(33,len(posts))
        self.assertEqual(10,sum(row['feed']=='recommended' for row in posts))
        self.assertEqual(7,sum(row['feed']=='following' for row in posts))
        self.assertEqual(len(posts), len({p['cover'] for p in posts}))
        self.assertTrue(all(p['title'] and p['text'] and p['name'] for p in posts))

    def test_offline_account_catalogue_is_separate_from_shared_posts(self):
        rows = catalogue.records()
        self.assertEqual(len({r['story'] for r in rows}), 30)
        self.assertEqual(len({r['edition'] for r in rows}), 1)
        self.assertTrue(rows[0]['edition'].startswith('phone-'))
        for name, count in [('chats-', 8), ('requests-', 5), ('circle-', 16)]:
            self.assertEqual(sum(r['story'].startswith(name) for r in rows), count)
        profile = json.loads(next(r['payload'] for r in rows if r['story'] == 'profile'))
        self.assertEqual(len(set(profile['following'])), 9)
        self.assertEqual(len(set(profile['badges'])), 7)
        self.assertEqual(sum(char != '0' for char in ''.join(profile['weeks'])), 121)

    def test_community_does_not_mount_diagnostics_from_pairing_cache(self):
        view = (catalogue.ROOT / 'apps/ios/Features/Community/CommunityView.swift').read_text()
        for marker in ['ShowcaseEntry', 'ShowcaseScreen', 'lymma-lan.json', '云端演示', '模拟数据']:
            self.assertNotIn(marker, view)

    def test_phone_has_no_automatic_network_target(self):
        source = (catalogue.ROOT / 'apps/ios/App/PhoneApp.swift').read_text()
        self.assertIn('.offline', source.split('static func resolvedCloudConfiguration')[1])
        self.assertNotIn('LYMMA_INFERENCE_URL', source)
        self.assertNotIn('LYMMA_COMMUNITY_URL', source)

    def test_runtime_bundle_uses_same_business_modules_as_images(self):
        root = catalogue.ROOT / 'services'
        allowed = (root / '.dockerignore').read_text().splitlines()
        for name in ['community', 'inference']:
            for line in (root / name / 'Dockerfile').read_text().splitlines():
                if line.startswith('COPY '):
                    for source in line.split()[1:-1]:
                        self.assertIn('!' + source, allowed)
                        self.assertTrue((root / source).is_file())
