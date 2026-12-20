"""P2 社区、认证与私聊纯标准库 SQLite WAL 业务内核单元测试。"""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from services.community.seeds import CIRCLES, KNOWLEDGE_CARDS, QUIZ_BANK, SAMPLE_POSTS
from services.community.service import CommunityService, ServiceError
from services.community.store import ready


class CommunityServiceP2Tests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.db_path = self.root / 'community.sqlite'
        self.events: list[dict] = []
        self.service = CommunityService(self.db_path, on_event=self.events.append)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _register_user(self, email: str, password: str = 'secret123', name: str | None = None) -> dict:
        return self.service.register(email=email, password=password, confirmation=password, display_name=name)

    def test_store_ready_remains_compatible_after_schema_migration(self) -> None:
        self.assertTrue(ready(self.db_path))
        self.assertEqual(len(CIRCLES), 6)
        self.assertEqual(len(KNOWLEDGE_CARDS), 12)
        self.assertEqual(len(QUIZ_BANK), 24)
        self.assertEqual(len(SAMPLE_POSTS), 8)
        self.assertTrue(all(post['isSample'] is True for post in SAMPLE_POSTS))

    def test_auth_lifecycle_refresh_rotation_and_delete(self) -> None:
        # 校验异常
        with self.assertRaises(ServiceError) as err_email:
            self.service.register('not-an-email', 'secret123', 'secret123')
        self.assertEqual(err_email.exception.code, 'email')

        with self.assertRaises(ServiceError) as err_short:
            self.service.register('a@lymma.app', '1234567', '1234567')
        self.assertEqual(err_short.exception.code, 'shortPassword')

        with self.assertRaises(ServiceError) as err_confirm:
            self.service.register('a@lymma.app', 'secret123', 'mismatch1')
        self.assertEqual(err_confirm.exception.code, 'confirmation')

        # 正常注册（邮箱去除空白并小写化）
        reg = self.service.register('  Alice@Lymma.App ', 'secret123', 'secret123', 'Alice')
        self.assertEqual(reg['user']['email'], 'alice@lymma.app')
        access1 = reg['tokens']['accessToken']
        refresh1 = reg['tokens']['refreshToken']

        # 重复注册冲突
        with self.assertRaises(ServiceError) as err_dup:
            self.service.register('alice@lymma.app', 'secret123', 'secret123')
        self.assertEqual(err_dup.exception.status_code, 409)
        self.assertEqual(err_dup.exception.code, 'existing')

        # 错误密码
        with self.assertRaises(ServiceError) as err_cred:
            self.service.login('alice@lymma.app', 'wrongpass')
        self.assertEqual(err_cred.exception.code, 'credentials')

        # 访问鉴权
        me = self.service.authenticate(access1)
        self.assertEqual(me['id'], reg['user']['id'])

        # 刷新轮换：旧刷新令牌与旧访问令牌立即失效
        refreshed = self.service.refresh(refresh1)
        access2 = refreshed['tokens']['accessToken']
        self.assertNotEqual(access1, access2)
        with self.assertRaises(ServiceError):
            self.service.refresh(refresh1)
        with self.assertRaises(ServiceError):
            self.service.authenticate(access1)

        # 登出后访问令牌失效
        self.service.logout(access2)
        with self.assertRaises(ServiceError):
            self.service.authenticate(access2)

        # 重新登录并注销账号
        login_res = self.service.login('alice@lymma.app', 'secret123')
        access3 = login_res['tokens']['accessToken']
        deleted = self.service.delete_account(login_res['user']['id'])
        self.assertTrue(deleted['deleted'])
        with self.assertRaises(ServiceError):
            self.service.authenticate(access3)

    def test_post_privacy_guard_media_limit_idempotency_and_visibility(self) -> None:
        alice = self._register_user('alice@lymma.app', name='Alice')['user']
        bob = self._register_user('bob@lymma.app', name='Bob')['user']
        charlie = self._register_user('charlie@lymma.app', name='Charlie')['user']

        # 隐私黑名单拦截（含嵌套）
        with self.assertRaises(ServiceError) as err_priv:
            self.service.create_post(
                alice['id'],
                {'title': '打卡', 'text': '今天练背', 'extra': {'heartRate': 142}},
            )
        self.assertEqual(err_priv.exception.status_code, 422)
        self.assertEqual(err_priv.exception.code, 'privacy_forbidden')

        # 示例动态禁止上传
        with self.assertRaises(ServiceError) as err_sample:
            self.service.create_post(alice['id'], {'title': '示例', 'text': 'x', 'isSample': True})
        self.assertEqual(err_sample.exception.code, 'sample_forbidden')

        # 超过 9 张照片拦截
        with self.assertRaises(ServiceError) as err_media:
            self.service.create_post(
                alice['id'],
                {'title': '多图', 'text': '太多了', 'mediaIds': [f'm{i}' for i in range(10)]},
            )
        self.assertEqual(err_media.exception.code, 'too_many_media')

        # 幂等发帖（operationId 相同不重复建帖）
        p_public = self.service.create_post(
            alice['id'],
            {
                'operationId': 'op-001',
                'title': '哑铃划船 4×12',
                'text': '沉肩手肘向髋部拉起',
                'visibility': 'everyone',
                'circleId': 'strength',
                'topics': ['划船', '力量'],
                'mediaIds': ['m1', 'm2'],
            },
        )
        p_public_retry = self.service.create_post(
            alice['id'],
            {'operationId': 'op-001', 'title': '哑铃划船 4×12', 'text': '沉肩手肘向髋部拉起',
             'visibility': 'everyone', 'circleId': 'strength', 'topics': ['划船', '力量'], 'mediaIds': ['m1', 'm2']},
        )
        self.assertEqual(p_public['id'], p_public_retry['id'])

        # 仅好友可见与仅自己可见
        p_friends = self.service.create_post(
            alice['id'],
            {'title': '好友可见复盘', 'text': '组间歇 90 秒', 'visibility': 'friends'},
        )
        p_private = self.service.create_post(
            alice['id'],
            {'title': '仅自己可见笔记', 'text': '下周加 2.5kg', 'visibility': 'privateOnly'},
        )

        # 建立 Alice 与 Bob 好友关系；Charlie 非好友
        req = self.service.send_friend_request(bob['id'], alice['id'], '一起练力量')
        self.service.respond_friend_request(alice['id'], req['id'], 'accept')

        # Charlie 只能看 everyone
        charlie_feed = self.service.list_posts(scope='recommended', viewer_id=charlie['id'])
        self.assertEqual([item['id'] for item in charlie_feed['items']], [p_public['id']])
        with self.assertRaises(ServiceError) as err_friends:
            self.service.get_post(p_friends['id'], viewer_id=charlie['id'])
        self.assertEqual(err_friends.exception.status_code, 404)

        # Bob（好友）可以看到 everyone + friends，但看不到 privateOnly
        bob_feed = self.service.list_posts(scope='recommended', viewer_id=bob['id'])
        self.assertEqual({item['id'] for item in bob_feed['items']}, {p_public['id'], p_friends['id']})
        with self.assertRaises(ServiceError) as err_priv_view:
            self.service.get_post(p_private['id'], viewer_id=bob['id'])
        self.assertEqual(err_priv_view.exception.status_code, 404)

        # Alice 在 scope=mine 可以看到全部 3 条，但在 recommended 不出现 privateOnly
        alice_mine = self.service.list_posts(scope='mine', viewer_id=alice['id'])
        self.assertEqual(len(alice_mine['items']), 3)
        alice_rec = self.service.list_posts(scope='recommended', viewer_id=alice['id'])
        self.assertNotIn(p_private['id'], [item['id'] for item in alice_rec['items']])

        # 长按修改可见度：将 public 改为 privateOnly 后他人立即不可见
        updated = self.service.update_post_visibility(p_public['id'], alice['id'], 'privateOnly')
        self.assertEqual(updated['visibility'], 'privateOnly')
        self.assertEqual(updated['version'], 2)
        with self.assertRaises(ServiceError):
            self.service.get_post(p_public['id'], viewer_id=bob['id'])

        # 删帖墓碑防复活 & 禁止后续点赞/评论
        self.service.delete_post(p_public['id'], alice['id'])
        with self.assertRaises(ServiceError) as err_resurrect:
            self.service.create_post(alice['id'], {'operationId': 'op-001', 'title': '复活', 'text': '不应成功'})
        self.assertEqual(err_resurrect.exception.status_code, 410)
        with self.assertRaises(ServiceError):
            self.service.set_like(p_public['id'], alice['id'], True)

    def test_interactions_circles_blocks_quiz_leaderboard_and_media(self) -> None:
        alice = self._register_user('alice2@lymma.app', name='Alice2')['user']
        bob = self._register_user('bob2@lymma.app', name='Bob2')['user']

        # 圈子加入与计数
        joined = self.service.set_circle_membership(bob['id'], 'strength', True)
        self.assertTrue(joined['joined'])
        self.assertEqual(joined['memberCount'], 1)
        circles = self.service.list_circles(viewer_id=bob['id'])
        strength_circle = next(c for c in circles if c['id'] == 'strength')
        self.assertTrue(strength_circle['joined'])

        # 关注流 + 点赞 + 收藏 + 评论
        self.service.set_follow(bob['id'], alice['id'], True)
        post = self.service.create_post(
            alice['id'],
            {'title': '卧推心得', 'text': '沉肩锁背 45 度', 'circleId': 'strength'},
        )
        following_feed = self.service.list_posts(scope='following', viewer_id=bob['id'])
        self.assertEqual([item['id'] for item in following_feed['items']], [post['id']])

        like_res = self.service.set_like(post['id'], bob['id'], True)
        self.assertEqual(like_res['likesCount'], 1)
        bm_res = self.service.set_bookmark(post['id'], bob['id'], True)
        self.assertEqual(bm_res['bookmarksCount'], 1)
        cmt = self.service.add_comment(post['id'], bob['id'], '非常实用！')
        self.assertEqual(cmt['text'], '非常实用！')
        self.assertEqual(len(self.service.list_comments(post['id'], viewer_id=bob['id'])), 1)

        # 举报 + 屏蔽后立即不可见
        rpt = self.service.create_report(bob['id'], 'post', post['id'], '测试举报')
        self.assertTrue(rpt['accepted'])
        self.service.set_block(bob['id'], alice['id'], True)
        self.assertEqual(self.service.list_blocks(bob['id']), [alice['id']])
        self.assertEqual(self.service.list_posts(scope='recommended', viewer_id=bob['id'])['items'], [])

        # 空广场支持示例兜底
        fallback = self.service.list_posts(
            scope='recommended', viewer_id=bob['id'], include_samples_when_empty=True
        )
        self.assertTrue(fallback['usedSampleFallback'])
        self.assertEqual(len(fallback['items']), 8)
        self.assertTrue(all(item['isSample'] for item in fallback['items']))

        # 每日 3 题去重发 XP
        today = self.service.get_today_quiz('2026-12-19', viewer_id=alice['id'])
        self.assertEqual(len(today['questions']), 3)
        q0 = today['questions'][0]
        first_submit = self.service.submit_quiz_answer(alice['id'], q0['quizId'], '2026-12-19', q0['correctIndex'])
        self.assertTrue(first_submit['isCorrect'])
        self.assertEqual(first_submit['xpAwarded'], 15)
        dup_submit = self.service.submit_quiz_answer(alice['id'], q0['quizId'], '2026-12-19', q0['correctIndex'])
        self.assertTrue(dup_submit['alreadySubmitted'])
        self.assertEqual(dup_submit['xpAwarded'], 0)

        # 打卡榜按日去重
        c1 = self.service.checkin_leaderboard(alice['id'], 'global', '2026-12-19', score=10)
        c2 = self.service.checkin_leaderboard(alice['id'], 'global', '2026-12-19', score=10)
        self.assertTrue(c1['accepted'])
        self.assertTrue(c2['duplicate'])
        board = self.service.get_leaderboard('global')
        self.assertEqual(board[0]['userId'], alice['id'])
        self.assertEqual(board[0]['totalScore'], 10)

        # 媒体上传与读取
        uploaded = self.service.store_media(alice['id'], 'image/jpeg', b'\xff\xd8\xff\xe0test-jpeg')
        mime, raw = self.service.load_media(uploaded['mediaId'])
        self.assertEqual(mime, 'image/jpeg')
        self.assertEqual(raw, b'\xff\xd8\xff\xe0test-jpeg')

    def test_friend_requests_and_five_kind_rich_chat(self) -> None:
        alice = self._register_user('chat_a@lymma.app', name='AliceChat')['user']
        bob = self._register_user('chat_b@lymma.app', name='BobChat')['user']
        charlie = self._register_user('chat_c@lymma.app', name='CharlieChat')['user']

        # Bob 发好友申请，幂等重发不重复建记录
        r1 = self.service.send_friend_request(bob['id'], alice['id'], 'Hi 一起打卡')
        r1_dup = self.service.send_friend_request(bob['id'], alice['id'], '重复')
        self.assertEqual(r1['id'], r1_dup['id'])

        # Alice 查看未读红点 -> 标记已读清红点
        inbox = self.service.list_friend_requests(alice['id'])
        self.assertEqual(inbox['unseenCount'], 1)
        self.service.mark_friend_requests_seen(alice['id'])
        self.assertEqual(self.service.list_friend_requests(alice['id'])['unseenCount'], 0)

        # Charlie 的申请被拒绝
        r2 = self.service.send_friend_request(charlie['id'], alice['id'], '加个好友')
        declined = self.service.respond_friend_request(alice['id'], r2['id'], 'decline')
        self.assertEqual(declined['status'], 'declined')
        self.assertIsNone(declined['conversationId'])

        # 同意 Bob 申请，自动创建会话并带入验证消息
        accepted = self.service.respond_friend_request(alice['id'], r1['id'], 'accept')
        self.assertEqual(accepted['status'], 'accepted')
        conv_id = accepted['conversationId']
        self.assertIsNotNone(conv_id)

        # 非会话成员 Charlie 访问返回 403
        with self.assertRaises(ServiceError) as err_forbidden:
            self.service.list_messages(conv_id, charlie['id'])
        self.assertEqual(err_forbidden.exception.status_code, 403)
        with self.assertRaises(ServiceError) as err_send_forbidden:
            self.service.send_message(conv_id, charlie['id'], 'text', {'text': '偷发'})
        self.assertEqual(err_send_forbidden.exception.status_code, 403)

        # 5 类富媒体消息：text / image / video / voice / location
        self.service.send_message(conv_id, bob['id'], 'text', {'text': '晚上练胸吗？'})
        self.service.send_message(conv_id, bob['id'], 'image', {'mediaId': 'med_img1', 'caption': '哑铃区'})
        self.service.send_message(
            conv_id, bob['id'], 'video', {'mediaId': 'med_vid1', 'thumbnailMediaId': 'med_th1', 'durationSeconds': 12}
        )
        self.service.send_message(conv_id, bob['id'], 'voice', {'seconds': 8, 'mediaId': 'med_aud1'})
        self.service.send_message(
            conv_id,
            bob['id'],
            'location',
            {'name': '星辰力量馆', 'address': '静安区南京西路 88 号', 'latitude': 31.23, 'longitude': 121.47},
        )

        # Alice 未读数应包含验证消息 + 5 条富媒体消息 = 6
        alice_convs = self.service.list_conversations(alice['id'])
        self.assertEqual(len(alice_convs), 1)
        self.assertEqual(alice_convs[0]['unreadCount'], 6)

        # 拉取全部消息类型齐全
        msgs = self.service.list_messages(conv_id, alice['id'])
        self.assertEqual(len(msgs), 6)
        self.assertEqual({m['kind'] for m in msgs}, {'text', 'image', 'video', 'voice', 'location'})

        # 标记已读后未读清零
        self.service.mark_conversation_read(conv_id, alice['id'])
        alice_convs_after = self.service.list_conversations(alice['id'])
        self.assertEqual(alice_convs_after[0]['unreadCount'], 0)


if __name__ == '__main__':
    unittest.main()
