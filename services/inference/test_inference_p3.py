"""P3 云端 AI 推理网关与 OpenAI 兼容降级适配器单元测试。"""

from __future__ import annotations

import base64
import json
import unittest
from typing import Any

from services.inference.provider import OpenAICompatibleProvider, ProviderError
from services.inference.service import (
    MAX_IMAGE_BYTES,
    TEXT_TIMEOUT_SECONDS,
    VISION_TIMEOUT_SECONDS,
    InferenceError,
    InferenceService,
)

TINY_JPEG_B64 = base64.b64encode(b'\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xff\xd9').decode(
    'ascii'
)


def _chat_completion_bytes(content_obj: dict[str, Any]) -> bytes:
    return json.dumps(
        {'choices': [{'message': {'content': json.dumps(content_obj, ensure_ascii=False)}}]},
        ensure_ascii=False,
    ).encode('utf-8')


class InferenceServiceP3Tests(unittest.TestCase):
    def test_provider_json_schema_400_falls_back_once_to_json_object(self) -> None:
        calls: list[dict[str, Any]] = []

        def fake_http(url: str, headers: dict[str, str], body: bytes, timeout: float) -> tuple[int, bytes]:
            parsed = json.loads(body.decode('utf-8'))
            calls.append({'url': url, 'format': parsed['response_format']['type'], 'timeout': timeout})
            if len(calls) == 1:
                return 400, b'{"error":{"message":"json_schema not supported"}}'
            return 200, _chat_completion_bytes(
                {
                    'equipment_name': '固定哑铃',
                    'equipment_enum': 'dumbbell',
                    'candidate_exercise_ids': ['dumbbell_bicep_curl', 'hallucinated_move'],
                    'confidence': 0.91,
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key='sk-secret-do-not-leak',
            http_executor=fake_http,
        )
        service = InferenceService(provider=provider, daily_cap=20)
        res = service.recognize_equipment({'imageBase64': TINY_JPEG_B64}, client_key='u1')

        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0]['format'], 'json_schema')
        self.assertEqual(calls[1]['format'], 'json_object')
        self.assertEqual(calls[0]['timeout'], VISION_TIMEOUT_SECONDS)
        self.assertEqual(res['source'], 'provider_fallback_format')
        self.assertEqual(res['equipment_enum'], 'dumbbell')
        # 过滤掉上游编造的幻觉动作 ID
        self.assertEqual(res['candidate_exercise_ids'], ['dumbbell_bicep_curl'])

    def test_provider_error_never_leaks_api_key(self) -> None:
        def failing_http(_url: str, _headers: dict[str, str], _body: bytes, _timeout: float) -> tuple[int, bytes]:
            return 500, b'internal error'

        secret = 'sk-super-secret-999'
        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key=secret,
            http_executor=failing_http,
        )
        with self.assertRaises(ProviderError) as ctx:
            provider.complete_structured(
                schema_name='test',
                json_schema={'type': 'object'},
                messages=[{'role': 'user', 'content': 'hi'}],
                is_vision=False,
                timeout=TEXT_TIMEOUT_SECONDS,
            )
        self.assertNotIn(secret, str(ctx.exception))

    def test_privacy_blacklist_image_guards_and_quota(self) -> None:
        service = InferenceService(provider=OpenAICompatibleProvider(base_url='', api_key=''), daily_cap=2)
        self.assertEqual(service.provider_status, 'fallback')

        # 隐私黑名单拦截（含嵌套），不消耗配额
        with self.assertRaises(InferenceError) as err_priv:
            service.plan_coach({'goal': 'hypertrophy', 'nested': {'heartRate': 138}}, client_key='u2')
        self.assertEqual(err_priv.exception.status_code, 422)
        self.assertEqual(err_priv.exception.code, 'privacy_forbidden')

        # prep-check 拒绝非主动静态图
        with self.assertRaises(InferenceError) as err_frame:
            service.prep_check({'userInitiated': False, 'imageBase64': TINY_JPEG_B64}, client_key='u2')
        self.assertEqual(err_frame.exception.code, 'user_action_required')

        # 非 JPEG/PNG 拦截
        with self.assertRaises(InferenceError) as err_fmt:
            service.recognize_weight(
                {'imageBase64': base64.b64encode(b'not-an-image').decode('ascii')}, client_key='u2'
            )
        self.assertEqual(err_fmt.exception.status_code, 415)

        # 超 512 KB 拦截（重置配额到新客户端）
        huge = base64.b64encode(b'\xff\xd8\xff' + b'0' * MAX_IMAGE_BYTES).decode('ascii')
        with self.assertRaises(InferenceError) as err_big:
            service.recognize_weight({'imageBase64': huge}, client_key='u3')
        self.assertEqual(err_big.exception.status_code, 413)

        # 配额超限 429
        self.assertEqual(service.recognize_equipment({'imageBase64': TINY_JPEG_B64}, client_key='u4')['quotaRemaining'], 1)
        self.assertEqual(service.recognize_weight({'imageBase64': TINY_JPEG_B64}, client_key='u4')['quotaRemaining'], 0)
        with self.assertRaises(InferenceError) as err_quota:
            service.prep_check({'userInitiated': True, 'imageBase64': TINY_JPEG_B64}, client_key='u4')
        self.assertEqual(err_quota.exception.status_code, 429)

    def test_meal_energy_consistency_and_deterministic_fallback(self) -> None:
        # 1) 无密钥确定性兜底
        fallback_service = InferenceService(provider=OpenAICompatibleProvider(base_url='', api_key=''))
        fb = fallback_service.estimate_meal({'mealText': '烤鸡胸肉配杂粮米饭'}, client_key='m1')
        self.assertEqual(fb['source'], 'deterministic_fallback')
        self.assertEqual(len(fb['items']), 2)
        self.assertTrue(fb['macro_consistency_ok'])

        # 2) 上游给出与 4P+4C+9F 明显矛盾的热量，macro_consistency_ok 标为 False
        def bogus_meal_http(_u: str, _h: dict[str, str], _b: bytes, _t: float) -> tuple[int, bytes]:
            return 200, _chat_completion_bytes(
                {
                    'items': [
                        {
                            'name': '鸡胸沙拉',
                            'grams': 200,
                            'calories': 1200,  # 实际 4*30+4*10+9*5 = 205
                            'protein_g': 30,
                            'carbs_g': 10,
                            'fat_g': 5,
                            'confidence': 0.8,
                        }
                    ]
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key='sk-test',
            http_executor=bogus_meal_http,
        )
        service = InferenceService(provider=provider)
        res = service.estimate_meal({'mealText': '鸡胸沙拉'}, client_key='m2')
        self.assertFalse(res['macro_consistency_ok'])

    def test_post_workout_allergen_guard_and_plan_coach_hallucination_filter(self) -> None:
        captured_timeouts: list[float] = []

        def fake_text_http(_u: str, _h: dict[str, str], body: bytes, timeout: float) -> tuple[int, bytes]:
            captured_timeouts.append(timeout)
            req = json.loads(body.decode('utf-8'))
            schema_name = req['response_format']['json_schema']['name']
            if schema_name == 'post_workout_advice':
                # 上游企图推荐含牛奶过敏原的 rec_milk，必须被拦回安全候选 rec_safe
                return 200, _chat_completion_bytes(
                    {
                        'coaching_summary': '完成度很高',
                        'focus_tips': ['下放再慢一点'],
                        'recommended_recipe_id': 'rec_milk',
                        'recipe_reason': '高蛋白',
                    }
                )
            return 200, _chat_completion_bytes(
                {
                    'explanation': '建议补强背部与下肢',
                    'mutations': [
                        {
                            'op': 'add',
                            'exercise_id': 'single_arm_dumbbell_row',
                            'target_sets': 4,
                            'target_reps': 10,
                            'weekday': 2,
                            'reason': '平衡推拉',
                        },
                        {
                            'op': 'add',
                            'exercise_id': 'alien_hover_press',
                            'target_sets': 3,
                            'target_reps': 12,
                            'weekday': 2,
                            'reason': '幻觉动作',
                        },
                    ],
                }
            )

        provider = OpenAICompatibleProvider(
            base_url='https://llm.example.invalid/v1',
            api_key='sk-test',
            http_executor=fake_text_http,
        )
        service = InferenceService(provider=provider)

        pw = service.post_workout_advice(
            {
                'completionRate': 0.9,
                'cueTags': ['耸肩代偿'],
                'goal': 'hypertrophy',
                'mealSlot': 'dinner',
                'allergens': ['dairy'],
                'candidateRecipes': [
                    {'id': 'rec_milk', 'title': '奶昔', 'allergens': ['dairy']},
                    {'id': 'rec_safe', 'title': '黑椒鸡胸杂粮碗', 'allergens': []},
                ],
            },
            client_key='p1',
        )
        self.assertEqual(pw['recommended_recipe_id'], 'rec_safe')
        self.assertTrue(pw['allergen_safe'])

        pc = service.plan_coach(
            {
                'goal': 'hypertrophy',
                'weeklyFrequency': 4,
                'equipmentProfile': 'dumbbell',
                'cartExerciseIds': ['dumbbell_bench_press'],
                'userPrompt': '帮我补个练背动作',
            },
            client_key='p1',
        )
        self.assertTrue(pc['requires_user_confirmation'])
        self.assertEqual(len(pc['mutations']), 1)
        self.assertEqual(pc['mutations'][0]['exercise_id'], 'single_arm_dumbbell_row')
        self.assertEqual(pc['rejected_hallucinations'], ['alien_hover_press'])
        self.assertEqual(captured_timeouts, [TEXT_TIMEOUT_SECONDS, TEXT_TIMEOUT_SECONDS])


if __name__ == '__main__':
    unittest.main()
