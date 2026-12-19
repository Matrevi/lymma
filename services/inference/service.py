"""P3 云端 AI 识图与训练计划顾问纯标准库业务内核。

安全与边界保证：
- 不使用 SQLite，满足 services/runtime/test_http.py 无数据库文件约束；
- 递归拒绝心率/体重/体脂/私有日记/原始视频等敏感隐私键；
- 按客户端标识执行单日请求配额限流，控制调用费用；
- 所有 AI 输出经二次结构校验（动作 ID 白名单防幻觉、4P+4C+9F 能量复核、过敏原候选集约束）；
- 上游未配置、超时或异常时平滑回退至确定性兜底结果（source="deterministic_fallback"）。
"""

from __future__ import annotations

import base64
import binascii
import json
import os
import threading
from datetime import datetime, timezone
from typing import Any

from .provider import OpenAICompatibleProvider, ProviderError

VISION_TIMEOUT_SECONDS = 10.0
TEXT_TIMEOUT_SECONDS = 4.5
MAX_IMAGE_BYTES = 512 * 1024

ALLOWED_EQUIPMENT_ENUMS: frozenset[str] = frozenset(
    {'dumbbell', 'barbell', 'kettlebell', 'cable', 'machine', 'bench', 'bodyweight', 'pullup_bar', 'band', 'unknown'}
)
ALLOWED_WEIGHT_UNITS: frozenset[str] = frozenset({'kg', 'lb', 'unknown'})
ALLOWED_LOAD_SCOPES: frozenset[str] = frozenset({'per_hand', 'total', 'unknown'})
ALLOWED_PLAN_OPS: frozenset[str] = frozenset({'add', 'remove', 'reorder', 'update_target', 'set_rest_day'})
ALLOWED_FRAMING_STATUS: frozenset[str] = frozenset({'good', 'adjust_distance', 'adjust_angle', 'lighting_low'})
ALLOWED_MEAL_SLOTS: frozenset[str] = frozenset({'breakfast', 'lunch', 'afternoon_refuel', 'dinner', 'late_light_snack'})
MEAL_SLOT_ALIASES: dict[str, str] = {
    'breakfast': 'breakfast',
    'bf': 'breakfast',
    'lunch': 'lunch',
    'lu': 'lunch',
    'afternoon_refuel': 'afternoon_refuel',
    'ar': 'afternoon_refuel',
    'snack': 'afternoon_refuel',
    'dinner': 'dinner',
    'dn': 'dinner',
    'late_light_snack': 'late_light_snack',
    'ls': 'late_light_snack',
    'late': 'late_light_snack',
}

# 24 道标准种子菜谱目录（与 packages/training-core RecipeSeedCatalog 及 apps/ios/Resources/recipes_v1.json 一一对应）
CURATED_RECIPE_CATALOG: dict[str, dict[str, Any]] = {
    'bf_01_oats_whey_banana': {'slot': 'breakfast', 'name': '香蕉燕麦碗', 'kcal': 427, 'protein': 33.5},
    'bf_02_egg_corn_soymilk': {'slot': 'breakfast', 'name': '鸡蛋玉米豆浆', 'kcal': 445, 'protein': 28.3},
    'bf_03_chicken_pumpkin_millet': {'slot': 'breakfast', 'name': '鸡胸小米粥', 'kcal': 421, 'protein': 40.5},
    'bf_04_wholewheat_egg_avocado': {'slot': 'breakfast', 'name': '牛油果滑蛋吐司', 'kcal': 468, 'protein': 34.0},
    'bf_05_vegan_pea_berry_oats': {'slot': 'breakfast', 'name': '蓝莓燕麦杯', 'kcal': 507, 'protein': 37.8},
    'lu_01_chicken_rice_broccoli': {'slot': 'lunch', 'name': '黑椒鸡胸饭', 'kcal': 499, 'protein': 43.6},
    'lu_02_braised_beef_sweetpotato': {'slot': 'lunch', 'name': '卤牛腱红薯', 'kcal': 483, 'protein': 45.0},
    'lu_03_shrimp_soba_cucumber': {'slot': 'lunch', 'name': '鲜虾荞麦面', 'kcal': 428, 'protein': 47.9},
    'lu_04_tofu_edamame_quinoa': {'slot': 'lunch', 'name': '毛豆豆腐碗', 'kcal': 565, 'protein': 43.8},
    'lu_05_vegan_chickpea_lentil_bowl': {'slot': 'lunch', 'name': '鹰嘴豆南瓜碗', 'kcal': 602, 'protein': 31.7},
    'ar_01_greek_yogurt_berry_almond': {'slot': 'afternoon_refuel', 'name': '蓝莓酸奶杯', 'kcal': 389, 'protein': 32.5},
    'ar_02_convenience_chicken_sweetpotato': {'slot': 'afternoon_refuel', 'name': '鸡胸配红薯', 'kcal': 313, 'protein': 34.7},
    'ar_03_tuna_riceball_seaweed': {'slot': 'afternoon_refuel', 'name': '金枪鱼饭团', 'kcal': 294, 'protein': 27.4},
    'ar_04_vegan_pea_banana_shake': {'slot': 'afternoon_refuel', 'name': '香蕉奶昔', 'kcal': 324, 'protein': 32.0},
    'dn_01_salmon_quinoa_asparagus': {'slot': 'dinner', 'name': '香煎三文鱼', 'kcal': 521, 'protein': 40.5},
    'dn_02_stirfry_beef_broccoli_rice': {'slot': 'dinner', 'name': '西兰花牛柳饭', 'kcal': 530, 'protein': 42.2},
    'dn_03_steamed_chicken_yam_bokchoy': {'slot': 'dinner', 'name': '蒸鸡胸山药', 'kcal': 399, 'protein': 41.9},
    'dn_04_tomato_egg_tofu_soup': {'slot': 'dinner', 'name': '番茄蛋花豆腐锅', 'kcal': 496, 'protein': 47.9},
    'dn_05_vegan_lentil_mushroom_quinoa': {'slot': 'dinner', 'name': '菌菇藜麦饭', 'kcal': 540, 'protein': 32.7},
    'ls_01_cottage_cheese_cucumber': {'slot': 'late_light_snack', 'name': '芝士黄瓜盅', 'kcal': 171, 'protein': 26.0},
    'ls_02_warm_soymilk_tofu_cup': {'slot': 'late_light_snack', 'name': '温豆浆豆腐羹', 'kcal': 202, 'protein': 20.4},
    'ls_03_steamed_eggwhite_custard': {'slot': 'late_light_snack', 'name': '滑嫩蒸蛋', 'kcal': 166, 'protein': 28.1},
    'ls_04_chicken_strips_tomato': {'slot': 'late_light_snack', 'name': '鸡丝小番茄', 'kcal': 161, 'protein': 26.3},
    'ls_05_warm_pea_protein_cinnamon': {'slot': 'late_light_snack', 'name': '肉桂香蕉饮', 'kcal': 176, 'protein': 24.7},
}

# 精选 18 动作默认白名单（与 packages/training-core ExerciseCatalog 保持一致）
CURATED_EXERCISE_IDS: frozenset[str] = frozenset(
    {
        'bodyweight-squat',
        'dumbbell_bicep_curl',
        'dumbbell_lateral_raise',
        'dumbbell_bench_press',
        'single_arm_dumbbell_row',
        'dumbbell_romanian_deadlift',
        'dumbbell_bulgarian_split_squat',
        'dumbbell_shoulder_press',
        'dumbbell_incline_press',
        'dumbbell_goblet_squat',
        'dead_bug',
        'plank',
        'glute_bridge',
        'jumping_jack',
        'jump_rope',
        'crunch',
        'push_up',
        'standing_calf_raise',
        'high_knees',
    }
)

EQUIPMENT_TO_EXERCISES: dict[str, list[str]] = {
    'dumbbell': ['dumbbell_bicep_curl', 'dumbbell_lateral_raise', 'dumbbell_bench_press', 'single_arm_dumbbell_row'],
    'bench': ['dumbbell_bench_press', 'dumbbell_incline_press', 'dumbbell_bulgarian_split_squat'],
    'bodyweight': ['bodyweight-squat', 'push_up', 'plank', 'dead_bug', 'crunch'],
    'barbell': ['bodyweight-squat', 'dumbbell_romanian_deadlift'],
    'kettlebell': ['dumbbell_goblet_squat', 'dumbbell_romanian_deadlift'],
    'cable': ['dumbbell_bicep_curl', 'single_arm_dumbbell_row'],
    'machine': ['dumbbell_bench_press', 'single_arm_dumbbell_row'],
    'pullup_bar': ['single_arm_dumbbell_row', 'plank'],
    'band': ['dumbbell_lateral_raise', 'glute_bridge'],
    'unknown': ['bodyweight-squat', 'push_up', 'plank'],
}

FORBIDDEN_PRIVACY_KEYS: frozenset[str] = frozenset(
    {
        'heartrate',
        'heart_rate',
        'bpm',
        'weightkg',
        'weight_kg',
        'bodyfat',
        'body_fat',
        'bodyfatpercent',
        'hkworkoutuuid',
        'hk_workout_uuid',
        'healthkituuid',
        'privatejournal',
        'private_journal',
        'medicaldiagnosis',
        'medical_diagnosis',
        'rawvideo',
        'raw_video',
        'gps',
        'exif',
    }
)


class InferenceError(Exception):
    """结构化推理业务异常。"""

    def __init__(self, status_code: int, code: str, message: str) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.code = code
        self.message = message


def _scan_forbidden_keys(payload: Any) -> None:
    if isinstance(payload, dict):
        for key, value in payload.items():
            if str(key).strip().lower() in FORBIDDEN_PRIVACY_KEYS:
                raise InferenceError(422, 'privacy_forbidden', f'推理请求禁止携带敏感隐私字段: {key}')
            _scan_forbidden_keys(value)
    elif isinstance(payload, list):
        for item in payload:
            _scan_forbidden_keys(item)


def _decode_validated_image(image_b64: str) -> bytes:
    clean = image_b64.strip()
    if ',' in clean and clean.lower().startswith('data:image/'):
        clean = clean.split(',', 1)[1]
    if not clean:
        raise InferenceError(422, 'missing_image', '缺少已压缩脱敏的图像数据')
    try:
        raw = base64.b64decode(clean, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise InferenceError(422, 'invalid_image', '图像 base64 编码无效') from exc
    if not raw or len(raw) > MAX_IMAGE_BYTES:
        raise InferenceError(413, 'image_too_large', '单张推理图片不得超过 512 KB')
    is_jpeg = raw.startswith(b'\xff\xd8\xff')
    is_png = raw.startswith(b'\x89PNG\r\n\x1a\n')
    if not (is_jpeg or is_png):
        raise InferenceError(415, 'unsupported_image_format', '仅支持剥离 EXIF 后的 JPEG 或 PNG 静态图片')
    return raw


def _macro_energy_consistent(calories: float, protein_g: float, carbs_g: float, fat_g: float) -> bool:
    expected = 4.0 * protein_g + 4.0 * carbs_g + 9.0 * fat_g
    if calories <= 0 and expected <= 0:
        return True
    tolerance = max(40.0, calories * 0.22)
    return abs(calories - expected) <= tolerance


class DailyQuotaLimiter:
    """无数据库依赖的内存日配额限流器（按 UTC 日期自动归零）。"""

    def __init__(self, daily_cap: int = 100) -> None:
        self.daily_cap = max(1, int(daily_cap))
        self._lock = threading.Lock()
        self._day_key = ''
        self._counts: dict[str, int] = {}

    def consume(self, client_key: str) -> int:
        today = datetime.now(timezone.utc).strftime('%Y-%m-%d')
        with self._lock:
            if self._day_key != today:
                self._day_key = today
                self._counts.clear()
            used = self._counts.get(client_key, 0)
            if used >= self.daily_cap:
                raise InferenceError(429, 'quota_exceeded', '今日 AI 推理调用次数已达配额上限，已切换本机引擎')
            self._counts[client_key] = used + 1
            return self.daily_cap - (used + 1)


class InferenceService:
    """Lymma P3 推理网关业务核心（6 类识图与辅导端点）。"""

    def __init__(
        self,
        provider: OpenAICompatibleProvider | None = None,
        daily_cap: int | None = None,
    ) -> None:
        self.provider = provider or OpenAICompatibleProvider()
        resolved_cap = daily_cap if daily_cap is not None else int(os.environ.get('LYMMA_INFERENCE_DAILY_CAP', '100'))
        self.quota = DailyQuotaLimiter(daily_cap=resolved_cap)

    @property
    def provider_status(self) -> str:
        return 'configured' if self.provider.is_configured else 'fallback'

    def _preflight(self, payload: dict[str, Any], client_key: str) -> int:
        _scan_forbidden_keys(payload)
        return self.quota.consume(client_key)

    # ------------------------------------------------------------------
    # 1. 器械识别 /v1/inference/equipment
    # ------------------------------------------------------------------

    def recognize_equipment(self, payload: dict[str, Any], client_key: str = 'default') -> dict[str, Any]:
        remaining = self._preflight(payload, client_key)
        image_b64 = str(payload.get('imageBase64', ''))
        _decode_validated_image(image_b64)
        allowed_ids = self._resolve_allowed_ids(payload.get('allowedExerciseIds'))

        schema = {
            'type': 'object',
            'properties': {
                'equipment_name': {'type': 'string'},
                'equipment_enum': {'type': 'string'},
                'candidate_exercise_ids': {'type': 'array', 'items': {'type': 'string'}},
                'confidence': {'type': 'number'},
            },
            'required': ['equipment_name', 'equipment_enum', 'candidate_exercise_ids', 'confidence'],
            'additionalProperties': False,
        }

        if self.provider.is_configured:
            try:
                resp = self.provider.complete_structured(
                    schema_name='equipment_recognition',
                    json_schema=schema,
                    messages=[
                        {
                            'role': 'system',
                            'content': '仅识别图片中的健身器械与候选动作 ID，不输出动作教学口诀或医学建议，严格返回 JSON。',
                        },
                        {
                            'role': 'user',
                            'content': [
                                {'type': 'text', 'text': '请识别图片中的器械类别并映射候选动作 ID。'},
                                {'type': 'image_url', 'image_url': {'url': f'data:image/jpeg;base64,{image_b64}'}},
                            ],
                        },
                    ],
                    is_vision=True,
                    timeout=VISION_TIMEOUT_SECONDS,
                )
                data = resp.parsed
                eq_enum = str(data.get('equipment_enum', 'unknown')).strip().lower()
                if eq_enum not in ALLOWED_EQUIPMENT_ENUMS:
                    eq_enum = 'unknown'
                raw_ids = data.get('candidate_exercise_ids') or []
                clean_ids = [str(eid) for eid in raw_ids if str(eid) in allowed_ids]
                if not clean_ids:
                    clean_ids = [eid for eid in EQUIPMENT_TO_EXERCISES.get(eq_enum, []) if eid in allowed_ids]
                return {
                    'equipment_name': str(data.get('equipment_name', '健身器械')).strip() or '健身器械',
                    'equipment_enum': eq_enum,
                    'candidate_exercise_ids': clean_ids[:6],
                    'confidence': _clamp_confidence(data.get('confidence', 0.6)),
                    'source': 'provider_fallback_format' if resp.used_fallback_format else 'provider',
                    'quotaRemaining': remaining,
                }
            except ProviderError:
                pass

        return {
            'equipment_name': '哑铃',
            'equipment_enum': 'dumbbell',
            'candidate_exercise_ids': [eid for eid in EQUIPMENT_TO_EXERCISES['dumbbell'] if eid in allowed_ids],
            'confidence': 0.0,
            'source': 'deterministic_fallback',
            'quotaRemaining': remaining,
        }

    # ------------------------------------------------------------------
    # 2. 重量识别 /v1/inference/weight
    # ------------------------------------------------------------------

    def recognize_weight(self, payload: dict[str, Any], client_key: str = 'default') -> dict[str, Any]:
        remaining = self._preflight(payload, client_key)
        image_b64 = str(payload.get('imageBase64', ''))
        _decode_validated_image(image_b64)

        schema = {
            'type': 'object',
            'properties': {
                'value': {'type': ['number', 'null']},
                'unit': {'type': 'string'},
                'load_scope': {'type': 'string'},
                'confidence': {'type': 'number'},
            },
            'required': ['value', 'unit', 'load_scope', 'confidence'],
            'additionalProperties': False,
        }

        if self.provider.is_configured:
            try:
                resp = self.provider.complete_structured(
                    schema_name='weight_recognition',
                    json_schema=schema,
                    messages=[
                        {
                            'role': 'system',
                            'content': '读取哑铃或配重片刻度数字、单位(kg/lb/unknown)与单双只口径(per_hand/total/unknown)，严格返回 JSON。',
                        },
                        {
                            'role': 'user',
                            'content': [
                                {'type': 'text', 'text': '请读取器械上的重量数字。'},
                                {'type': 'image_url', 'image_url': {'url': f'data:image/jpeg;base64,{image_b64}'}},
                            ],
                        },
                    ],
                    is_vision=True,
                    timeout=VISION_TIMEOUT_SECONDS,
                )
                data = resp.parsed
                raw_value = data.get('value')
                value = float(raw_value) if isinstance(raw_value, (int, float)) and raw_value > 0 else None
                unit = str(data.get('unit', 'unknown')).strip().lower()
                if unit not in ALLOWED_WEIGHT_UNITS:
                    unit = 'unknown'
                scope = str(data.get('load_scope', 'unknown')).strip().lower()
                if scope not in ALLOWED_LOAD_SCOPES:
                    scope = 'unknown'
                return {
                    'value': round(value, 2) if value is not None else None,
                    'unit': unit,
                    'load_scope': scope,
                    'confidence': _clamp_confidence(data.get('confidence', 0.5)),
                    'source': 'provider_fallback_format' if resp.used_fallback_format else 'provider',
                    'quotaRemaining': remaining,
                }
            except ProviderError:
                pass

        return {
            'value': None,
            'unit': 'unknown',
            'load_scope': 'unknown',
            'confidence': 0.0,
            'source': 'deterministic_fallback',
            'quotaRemaining': remaining,
        }

    # ------------------------------------------------------------------
    # 3. 拍餐与文字记餐 /v1/inference/meal
    # ------------------------------------------------------------------

    def estimate_meal(self, payload: dict[str, Any], client_key: str = 'default') -> dict[str, Any]:
        remaining = self._preflight(payload, client_key)
        image_b64 = str(payload.get('imageBase64', '') or '').strip()
        meal_text = str(payload.get('mealText', '') or '').strip()
        if not image_b64 and not meal_text:
            raise InferenceError(422, 'empty_meal_input', '拍餐图片与餐食文字描述不能同时为空')
        if image_b64:
            _decode_validated_image(image_b64)

        schema = {
            'type': 'object',
            'properties': {
                'items': {
                    'type': 'array',
                    'items': {
                        'type': 'object',
                        'properties': {
                            'name': {'type': 'string'},
                            'grams': {'type': 'number'},
                            'calories': {'type': 'number'},
                            'protein_g': {'type': 'number'},
                            'carbs_g': {'type': 'number'},
                            'fat_g': {'type': 'number'},
                            'confidence': {'type': 'number'},
                        },
                        'required': ['name', 'grams', 'calories', 'protein_g', 'carbs_g', 'fat_g', 'confidence'],
                        'additionalProperties': False,
                    },
                },
            },
            'required': ['items'],
            'additionalProperties': False,
        }

        if self.provider.is_configured:
            try:
                user_content: list[dict[str, Any]] = [
                    {'type': 'text', 'text': f'请拆解这顿餐食的常见分项、克重与三大营养素估算：{meal_text or "见图片"}'}
                ]
                if image_b64:
                    user_content.append({'type': 'image_url', 'image_url': {'url': f'data:image/jpeg;base64,{image_b64}'}})
                resp = self.provider.complete_structured(
                    schema_name='meal_estimation',
                    json_schema=schema,
                    messages=[
                        {
                            'role': 'system',
                            'content': '仅输出饮食估算草稿 JSON，确保热量约等于 4*蛋白+4*碳水+9*脂肪，不做医疗营养诊断。',
                        },
                        {'role': 'user', 'content': user_content},
                    ],
                    is_vision=bool(image_b64),
                    timeout=VISION_TIMEOUT_SECONDS if image_b64 else TEXT_TIMEOUT_SECONDS,
                )
                raw_items = resp.parsed.get('items') or []
                clean_items = _sanitize_meal_items(raw_items)
                if clean_items:
                    return _build_meal_response(
                        clean_items,
                        source='provider_fallback_format' if resp.used_fallback_format else 'provider',
                        quota_remaining=remaining,
                    )
            except ProviderError:
                pass

        # 确定性规则兜底：按常见健身食材关键词估算草稿
        fallback_items = _deterministic_meal_items(meal_text)
        return _build_meal_response(
            fallback_items,
            source='deterministic_fallback',
            quota_remaining=remaining,
        )

    # ------------------------------------------------------------------
    # 4. 练后 AI 改进建议与分时食谱 /v1/inference/post-workout
    # ------------------------------------------------------------------

    def post_workout_advice(self, payload: dict[str, Any], client_key: str = 'default') -> dict[str, Any]:
        remaining = self._preflight(payload, client_key)
        completion_rate = float(payload.get('completionRate', 0.8))
        cue_tags = [str(tag).strip() for tag in (payload.get('cueTags') or []) if str(tag).strip()][:8]
        goal = str(payload.get('goal', 'hypertrophy')).strip()
        meal_slot = str(payload.get('mealSlot', 'dinner')).strip()
        allergens = {str(a).strip().lower() for a in (payload.get('allergens') or []) if str(a).strip()}
        raw_candidates = payload.get('candidateRecipes') or []

        safe_candidates: list[dict[str, Any]] = []
        for item in raw_candidates:
            if not isinstance(item, dict):
                continue
            rid = str(item.get('id', '')).strip()
            if not rid:
                continue
            item_allergens = {str(a).strip().lower() for a in (item.get('allergens') or [])}
            if allergens.intersection(item_allergens):
                continue
            safe_candidates.append(
                {
                    'id': rid,
                    'title': str(item.get('title', rid)),
                    'calories': item.get('calories'),
                    'protein_g': item.get('protein_g'),
                }
            )
        safe_candidate_ids = {c['id'] for c in safe_candidates}

        schema = {
            'type': 'object',
            'properties': {
                'coaching_summary': {'type': 'string'},
                'focus_tips': {'type': 'array', 'items': {'type': 'string'}},
                'recommended_recipe_id': {'type': ['string', 'null']},
                'recipe_reason': {'type': 'string'},
            },
            'required': ['coaching_summary', 'focus_tips', 'recommended_recipe_id', 'recipe_reason'],
            'additionalProperties': False,
        }

        if self.provider.is_configured:
            try:
                resp = self.provider.complete_structured(
                    schema_name='post_workout_advice',
                    json_schema=schema,
                    messages=[
                        {
                            'role': 'system',
                            'content': '根据脱敏训练摘要和已过滤过敏原的候选菜谱生成通俗复盘与推荐理由；recommended_recipe_id 必须选自候选列表或为 null，禁止输出医疗诊断。',
                        },
                        {
                            'role': 'user',
                            'content': json.dumps(
                                {
                                    'completionRate': completion_rate,
                                    'cueTags': cue_tags,
                                    'goal': goal,
                                    'mealSlot': meal_slot,
                                    'candidateRecipes': safe_candidates,
                                },
                                ensure_ascii=False,
                            ),
                        },
                    ],
                    is_vision=False,
                    timeout=TEXT_TIMEOUT_SECONDS,
                )
                data = resp.parsed
                rec_id = data.get('recommended_recipe_id')
                rec_id_str = str(rec_id).strip() if rec_id else None
                if rec_id_str not in safe_candidate_ids:
                    rec_id_str = safe_candidates[0]['id'] if safe_candidates else None
                tips = [str(t).strip() for t in (data.get('focus_tips') or []) if str(t).strip()][:4]
                return {
                    'coaching_summary': str(data.get('coaching_summary', '')).strip() or '本次训练完成度良好，继续保持稳定节奏。',
                    'focus_tips': tips or ['保持下放 2 秒离心控制与核心稳定。'],
                    'recommended_recipe_id': rec_id_str,
                    'recipe_reason': str(data.get('recipe_reason', '')).strip() or '已匹配当前目标与已过滤过敏原的候选食谱。',
                    'allergen_safe': True,
                    'disclaimer': '训练与饮食建议仅供参考，非医疗诊断。',
                    'source': 'provider_fallback_format' if resp.used_fallback_format else 'provider',
                    'quotaRemaining': remaining,
                }
            except ProviderError:
                pass

        default_rec_id = safe_candidates[0]['id'] if safe_candidates else None
        tips = [f'针对「{tag}」提示，下次热身组优先放慢节奏核对轨迹。' for tag in cue_tags[:2]]
        if not tips:
            tips = ['动作节奏稳定，下次训练可维持当前重量或小幅渐进负荷。']
        summary = (
            f'本次训练计划完成率约 {int(round(max(0.0, min(1.0, completion_rate)) * 100))}%，'
            f'已结合你的 {goal} 目标整理练后恢复与 {meal_slot} 餐次建议。'
        )
        return {
            'coaching_summary': summary,
            'focus_tips': tips,
            'recommended_recipe_id': default_rec_id,
            'recipe_reason': '已从本机过敏原预筛后的安全候选菜谱中择优推荐。' if default_rec_id else '当前无匹配候选菜谱，请在饮食页按个人偏好挑选。',
            'allergen_safe': True,
            'disclaimer': '训练与饮食建议仅供参考，非医疗诊断。',
            'source': 'deterministic_fallback',
            'quotaRemaining': remaining,
        }

    # ------------------------------------------------------------------
    # 5. AI 计划编排顾问 /v1/inference/plan-coach
    # ------------------------------------------------------------------

    def plan_coach(self, payload: dict[str, Any], client_key: str = 'default') -> dict[str, Any]:
        remaining = self._preflight(payload, client_key)
        goal = str(payload.get('goal', 'hypertrophy')).strip()
        weekly_frequency = max(1, min(7, int(payload.get('weeklyFrequency', 3))))
        equipment_profile = str(payload.get('equipmentProfile', 'dumbbell')).strip()
        cart_ids = [str(eid).strip() for eid in (payload.get('cartExerciseIds') or []) if str(eid).strip()]
        user_prompt = str(payload.get('userPrompt', '')).strip()[:500]
        allowed_ids = self._resolve_allowed_ids(payload.get('allowedExerciseIds'))

        schema = {
            'type': 'object',
            'properties': {
                'explanation': {'type': 'string'},
                'mutations': {
                    'type': 'array',
                    'items': {
                        'type': 'object',
                        'properties': {
                            'op': {'type': 'string'},
                            'exercise_id': {'type': ['string', 'null']},
                            'target_sets': {'type': ['integer', 'null']},
                            'target_reps': {'type': ['integer', 'null']},
                            'weekday': {'type': ['integer', 'null']},
                            'reason': {'type': 'string'},
                        },
                        'required': ['op', 'exercise_id', 'target_sets', 'target_reps', 'weekday', 'reason'],
                        'additionalProperties': False,
                    },
                },
            },
            'required': ['explanation', 'mutations'],
            'additionalProperties': False,
        }

        if self.provider.is_configured:
            try:
                resp = self.provider.complete_structured(
                    schema_name='plan_coach',
                    json_schema=schema,
                    messages=[
                        {
                            'role': 'system',
                            'content': '你是健身计划编排助手，仅输出结构化改动草案 JSON。每条 exercise_id 必须严格来自 allowedExerciseIds，禁止编造动作 ID。',
                        },
                        {
                            'role': 'user',
                            'content': json.dumps(
                                {
                                    'goal': goal,
                                    'weeklyFrequency': weekly_frequency,
                                    'equipmentProfile': equipment_profile,
                                    'recentMuscleSummary': payload.get('recentMuscleSummary', {}),
                                    'cartExerciseIds': cart_ids,
                                    'userPrompt': user_prompt,
                                    'allowedExerciseIdsSample': sorted(allowed_ids)[:40],
                                },
                                ensure_ascii=False,
                            ),
                        },
                    ],
                    is_vision=False,
                    timeout=TEXT_TIMEOUT_SECONDS,
                )
                data = resp.parsed
                clean_mutations, rejected = _validate_plan_mutations(data.get('mutations') or [], allowed_ids)
                return {
                    'explanation': str(data.get('explanation', '')).strip() or '已结合你的目标与器械生成待确认计划草案。',
                    'mutations': clean_mutations,
                    'rejected_hallucinations': rejected,
                    'requires_user_confirmation': True,
                    'source': 'provider_fallback_format' if resp.used_fallback_format else 'provider',
                    'quotaRemaining': remaining,
                }
            except ProviderError:
                pass

        # 确定性兜底：如购物车未包含基础拉类/下肢动作，给出可确认的平衡补充草案
        fallback_mutations: list[dict[str, Any]] = []
        if 'single_arm_dumbbell_row' not in cart_ids and 'single_arm_dumbbell_row' in allowed_ids:
            fallback_mutations.append(
                {
                    'op': 'add',
                    'exercise_id': 'single_arm_dumbbell_row',
                    'target_sets': 4,
                    'target_reps': 10,
                    'weekday': None,
                    'reason': '补充背部拉类刺激，平衡推拉肌群容量',
                }
            )
        if 'bodyweight-squat' not in cart_ids and 'bodyweight-squat' in allowed_ids:
            fallback_mutations.append(
                {
                    'op': 'add',
                    'exercise_id': 'bodyweight-squat',
                    'target_sets': 3,
                    'target_reps': 12,
                    'weekday': None,
                    'reason': '加入下肢基础复合动作，兼顾全身肌群覆盖',
                }
            )
        return {
            'explanation': f'已按每周 {weekly_frequency} 练与「{goal}」目标生成本机确定性编排建议，确认后才会写入日程。',
            'mutations': fallback_mutations,
            'rejected_hallucinations': [],
            'requires_user_confirmation': True,
            'source': 'deterministic_fallback',
            'quotaRemaining': remaining,
        }

    # ------------------------------------------------------------------
    # 6. 可选静态准备姿态核对 /v1/inference/prep-check
    # ------------------------------------------------------------------

    def prep_check(self, payload: dict[str, Any], client_key: str = 'default') -> dict[str, Any]:
        remaining = self._preflight(payload, client_key)
        if payload.get('userInitiated') is not True:
            raise InferenceError(422, 'user_action_required', '仅允许用户主动拍摄的静态准备照，禁止传入连续相机帧')
        image_b64 = str(payload.get('imageBase64', ''))
        _decode_validated_image(image_b64)

        schema = {
            'type': 'object',
            'properties': {
                'framing_status': {'type': 'string'},
                'tips': {'type': 'array', 'items': {'type': 'string'}},
                'confidence': {'type': 'number'},
            },
            'required': ['framing_status', 'tips', 'confidence'],
            'additionalProperties': False,
        }

        if self.provider.is_configured:
            try:
                resp = self.provider.complete_structured(
                    schema_name='prep_framing_check',
                    json_schema=schema,
                    messages=[
                        {
                            'role': 'system',
                            'content': '仅评估静态准备照的手机距离、角度与光线构图建议，不进行计次或医学评估，严格返回 JSON。',
                        },
                        {
                            'role': 'user',
                            'content': [
                                {'type': 'text', 'text': '请评估当前训练机位构图是否便于看清全身关节。'},
                                {'type': 'image_url', 'image_url': {'url': f'data:image/jpeg;base64,{image_b64}'}},
                            ],
                        },
                    ],
                    is_vision=True,
                    timeout=VISION_TIMEOUT_SECONDS,
                )
                data = resp.parsed
                status = str(data.get('framing_status', 'good')).strip().lower()
                if status not in ALLOWED_FRAMING_STATUS:
                    status = 'good'
                tips = [str(t).strip() for t in (data.get('tips') or []) if str(t).strip()][:3]
                return {
                    'framing_status': status,
                    'tips': tips or ['机位构图清晰，请保持全身主要关节位于取景框内。'],
                    'confidence': _clamp_confidence(data.get('confidence', 0.6)),
                    'affects_rep_count': False,
                    'source': 'provider_fallback_format' if resp.used_fallback_format else 'provider',
                    'quotaRemaining': remaining,
                }
            except ProviderError:
                pass

        return {
            'framing_status': 'good',
            'tips': ['建议将手机置于距身体约 2 米、与腰胸同高位置并避免强逆光。'],
            'confidence': 0.0,
            'affects_rep_count': False,
            'source': 'deterministic_fallback',
            'quotaRemaining': remaining,
        }

    @staticmethod
    def _resolve_allowed_ids(raw: Any) -> frozenset[str]:
        if isinstance(raw, list):
            provided = {str(item).strip() for item in raw if str(item).strip()}
            if provided:
                return frozenset(provided) | CURATED_EXERCISE_IDS
        return CURATED_EXERCISE_IDS


def _clamp_confidence(raw: Any) -> float:
    try:
        val = float(raw)
    except (TypeError, ValueError):
        return 0.0
    return round(max(0.0, min(1.0, val)), 3)


def _sanitize_meal_items(raw_items: Any) -> list[dict[str, Any]]:
    if not isinstance(raw_items, list):
        return []
    clean: list[dict[str, Any]] = []
    for item in raw_items[:12]:
        if not isinstance(item, dict):
            continue
        name = str(item.get('name', '')).strip()
        if not name:
            continue
        grams = max(1.0, float(item.get('grams', 100.0)))
        protein = max(0.0, float(item.get('protein_g', 0.0)))
        carbs = max(0.0, float(item.get('carbs_g', 0.0)))
        fat = max(0.0, float(item.get('fat_g', 0.0)))
        calories = max(0.0, float(item.get('calories', 4.0 * protein + 4.0 * carbs + 9.0 * fat)))
        clean.append(
            {
                'name': name[:60],
                'grams': round(grams, 1),
                'calories': round(calories, 1),
                'protein_g': round(protein, 1),
                'carbs_g': round(carbs, 1),
                'fat_g': round(fat, 1),
                'confidence': _clamp_confidence(item.get('confidence', 0.6)),
            }
        )
    return clean


def _deterministic_meal_items(meal_text: str) -> list[dict[str, Any]]:
    lowered = meal_text.lower()
    items: list[dict[str, Any]] = []
    catalog = [
        (('鸡胸', 'chicken'), ('烤鸡胸肉', 150.0, 248.0, 46.5, 0.0, 5.4)),
        (('米饭', '杂粮', 'rice'), ('杂粮米饭', 180.0, 210.0, 4.8, 46.0, 0.8)),
        (('鸡蛋', 'egg'), ('水煮鸡蛋', 100.0, 143.0, 12.6, 1.1, 9.5)),
        (('牛肉', 'beef'), ('瘦牛肉', 150.0, 250.0, 36.0, 0.0, 11.0)),
        (('蛋白粉', 'whey'), ('乳清蛋白饮', 35.0, 130.0, 26.0, 3.0, 1.5)),
    ]
    for keywords, entry in catalog:
        if any(k in lowered for k in keywords):
            items.append(
                {
                    'name': entry[0],
                    'grams': entry[1],
                    'calories': entry[2],
                    'protein_g': entry[3],
                    'carbs_g': entry[4],
                    'fat_g': entry[5],
                    'confidence': 0.5,
                }
            )
    if not items:
        items.append(
            {
                'name': meal_text[:40] if meal_text else '待确认餐食草稿',
                'grams': 250.0,
                'calories': 420.0,
                'protein_g': 30.0,
                'carbs_g': 48.0,
                'fat_g': 12.0,
                'confidence': 0.35,
            }
        )
    return items


def _build_meal_response(items: list[dict[str, Any]], source: str, quota_remaining: int) -> dict[str, Any]:
    total_cal = round(sum(i['calories'] for i in items), 1)
    total_p = round(sum(i['protein_g'] for i in items), 1)
    total_c = round(sum(i['carbs_g'] for i in items), 1)
    total_f = round(sum(i['fat_g'] for i in items), 1)
    consistent = _macro_energy_consistent(total_cal, total_p, total_c, total_f)
    return {
        'items': items,
        'total_calories': total_cal,
        'total_protein_g': total_p,
        'total_carbs_g': total_c,
        'total_fat_g': total_f,
        'macro_consistency_ok': consistent,
        'disclaimer': '热量与三大营养素为估算草稿，请通过份量滑块核对后再入账。',
        'source': source,
        'quotaRemaining': quota_remaining,
    }


def _validate_plan_mutations(
    raw_mutations: Any,
    allowed_ids: frozenset[str],
) -> tuple[list[dict[str, Any]], list[str]]:
    if not isinstance(raw_mutations, list):
        return [], []
    clean: list[dict[str, Any]] = []
    rejected: list[str] = []
    for item in raw_mutations[:12]:
        if not isinstance(item, dict):
            continue
        op = str(item.get('op', '')).strip().lower()
        if op not in ALLOWED_PLAN_OPS:
            continue
        raw_eid = item.get('exercise_id')
        eid = str(raw_eid).strip() if raw_eid else None
        if op != 'set_rest_day':
            if not eid or eid not in allowed_ids:
                if eid:
                    rejected.append(eid)
                continue
        clean.append(
            {
                'op': op,
                'exercise_id': eid,
                'target_sets': int(item['target_sets']) if isinstance(item.get('target_sets'), int) and item['target_sets'] > 0 else None,
                'target_reps': int(item['target_reps']) if isinstance(item.get('target_reps'), int) and item['target_reps'] > 0 else None,
                'weekday': int(item['weekday']) if isinstance(item.get('weekday'), int) and 1 <= item['weekday'] <= 7 else None,
                'reason': str(item.get('reason', '')).strip()[:160],
            }
        )
    return clean, rejected
