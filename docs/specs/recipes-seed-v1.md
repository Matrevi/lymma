# 24 道分时防过敏健身菜谱种子库规格 v1

涉及范围 `packages/training-core`、`apps`

## 需求与边界

本规格提供首批 **24 道可直接打包进 iPhone 离线菜谱库的验证菜谱**，覆盖全部 5 个本地餐次时段（`breakfast` 5 道、`lunch` 5 道、`afternoon_refuel` 4 道、`dinner` 5 道、`late_light_snack` 5 道），融合日常中式健身餐与便利店快手组合。

[iPhone 饮食页](pf-nutrition-design.md)使用[离线菜谱数据](../../apps/ios/Resources/recipes_v1.json)。按原 ID 关联简短菜名、配图序号和做法。训练核心不读取手机资源。
- 全部营养数据基于 USDA FoodData Central / 中国食物成分表每 100 g 基准核算，且每道菜均通过 Atwater 能量一致性复核（`|kcal - (4P + 4C + 9F)| / (4P + 4C + 9F) <= 0.24%`）。
- 严格采用 7 项标准过敏原枚举：`dairy`、`nuts`、`shellfish`（保守包含三文鱼/金枪鱼等水产以对齐「海鲜/甲壳类」开关）、`gluten`、`soy`、`egg`、`pork_beef`。每道菜所有食材严格标注 `raw`（生/干/未加热）或 `cooked`（熟/蒸/煮/罐头熟制），防止采购单生熟单位混并。

## 行为与异常

- **硬过滤优先（`F11`）**：执行 `recipe.allergens.isDisjoint(with: user.allergens)` 与素食/忌口过滤后才按目标与当日缺口排序；**任何单一过敏原被排除时，全部 5 个时段均至少剩余 `>= 2` 道安全菜谱**（库内共含 10 道零 Top-7 过敏原菜谱、7 道纯素菜谱）。若极端自定义组合导致 0 匹配，提示放宽准备时间或改选手记，绝不静默取消排除项。
- **按比例缩放**：Tier-1 确定性营养引擎可按 `scaleFactor in 0.75...1.40` 等比缩放食材克重与三大营养素，保持生熟口径不变；可选接入练后 AI 说明，手机端再次强校验不引入被排除食材。

### 时段 1：练后早餐 `breakfast`（`[06:00, 10:30)` · 5 道）

| `recipeId` | 菜名（中 / 英） | 用时 | `allergens[]` | `goalTags[]` | 宏量（P / C / F / kcal） | 食材明细（克重, 生熟） |
| :--- | :--- | :-: | :--- | :--- | :--- | :--- |
| `bf_01_oats_whey_banana` | 燕麦乳清香蕉能量碗 / Whey Protein Oat & Banana Bowl | 5m | `["dairy"]` | 增肌/塑形/维持 | 33.5g / 64.5g / 3.9g / **427** | 无麸质燕麦(50g, `raw`)、分离乳清(30g, `raw`)、香蕉(100g, `raw`)、蓝莓(50g, `raw`) |
| `bf_02_egg_corn_soymilk` | 便利店煮蛋玉米无糖豆浆餐 / Boiled Eggs, Corn & Soy Milk | 3m | `["egg", "soy"]` | 减脂/塑形/维持 | 28.3g / 39.6g / 19.3g / **445** | 水煮全蛋(100g, `cooked`)、蒸甜玉米粒(150g, `cooked`)、无糖豆浆(300g, `cooked`)、小番茄(80g, `raw`) |
| `bf_03_chicken_pumpkin_millet` | 鸡胸南瓜小米粥 / Chicken Breast & Pumpkin Millet Congee | 10m | `[]` | 减脂/塑形/维持 | 40.5g / 51.6g / 5.8g / **421** | 熟鸡胸丝(100g, `cooked`)、熟小米粥底(180g, `cooked`)、蒸南瓜(120g, `cooked`)、焯水菠菜(80g, `cooked`) |
| `bf_04_wholewheat_egg_avocado` | 全麦吐司牛油果滑蛋盘 / Whole-Wheat Toast, Eggs & Avocado | 10m | `["gluten", "egg"]` | 增肌/塑形/维持 | 34.0g / 38.7g / 19.7g / **468** | 全麦吐司(70g, `cooked`)、全蛋(100g, `raw`)、纯蛋清(100g, `raw`)、牛油果(50g, `raw`)、小番茄(80g, `raw`) |
| `bf_05_vegan_pea_berry_oats` | 豌豆蛋白蓝莓香蕉燕麦杯 / Vegan Pea-Protein Berry Oat Cup | 5m | `[]` | 增肌/塑形/维持 | 37.8g / 70.6g / 8.2g / **507** | 无麸质燕麦(50g, `raw`)、豌豆分离蛋白(35g, `raw`)、香蕉(100g, `raw`)、蓝莓(60g, `raw`)、奇亚籽(10g, `raw`) |

### 时段 2：恢复午餐 `lunch`（`[10:30, 14:30)` · 5 道）

| `recipeId` | 菜名（中 / 英） | 用时 | `allergens[]` | `goalTags[]` | 宏量（P / C / F / kcal） | 食材明细（克重, 生熟） |
| :--- | :--- | :-: | :--- | :--- | :--- | :--- |
| `lu_01_chicken_rice_broccoli` | 黑椒鸡胸西兰花糙米碗 / Black Pepper Chicken & Brown Rice | 15m | `[]` | 全目标 | 43.6g / 56.0g / 11.2g / **499** | 去皮鸡胸肉(150g, `raw`)、熟糙米饭(180g, `cooked`)、西兰花(150g, `raw`)、橄榄油(5g, `raw`) |
| `lu_02_braised_beef_sweetpotato` | 卤牛腱红薯油麦菜便当 / Spiced Beef Shank & Sweet Potato | 8m | `["pork_beef", "soy", "gluten"]` | 增肌/塑形/维持 | 45.0g / 48.4g / 12.2g / **483** | 卤瘦牛腱(140g, `cooked`)、蒸红薯(200g, `cooked`)、油麦菜(150g, `raw`)、橄榄油(5g, `raw`) |
| `lu_03_shrimp_soba_cucumber` | 鲜虾仁荞麦面清爽碗 / Garlic Shrimp & Soba Noodle Bowl | 12m | `["shellfish", "gluten", "soy"]` | 减脂/塑形/维持 | 47.9g / 44.8g / 6.4g / **428** | 去壳鲜虾仁(180g, `raw`)、熟荞麦面(180g, `cooked`)、黄瓜(100g, `raw`)、小油菜(120g, `raw`)、橄榄油(5g, `raw`) |
| `lu_04_tofu_edamame_quinoa` | 煎老豆腐毛豆藜麦能量碗 / Seared Tofu, Edamame & Quinoa | 15m | `["soy"]` | 增肌/塑形/维持 | 43.8g / 46.0g / 22.9g / **565** | 老豆腐(150g, `raw`)、熟毛豆仁(70g, `cooked`)、熟藜麦(150g, `cooked`)、菠菜(100g, `raw`)、橄榄油(3g, `raw`) |
| `lu_05_vegan_chickpea_lentil_bowl` | 鹰嘴豆红扁豆烤南瓜藜麦碗 / Chickpea, Lentil & Quinoa Bowl | 15m | `[]` | 增肌/塑形/维持 | 31.7g / 94.5g / 10.8g / **602** | 熟鹰嘴豆(120g, `cooked`)、熟红扁豆(150g, `cooked`)、熟藜麦(80g, `cooked`)、南瓜块(120g, `raw`)、西兰花(100g, `raw`)、橄榄油(5g, `raw`) |

### 时段 3：下午加餐 `afternoon_refuel`（`[14:30, 17:30)` · 4 道）

| `recipeId` | 菜名（中 / 英） | 用时 | `allergens[]` | `goalTags[]` | 宏量（P / C / F / kcal） | 食材明细（克重, 生熟） |
| :--- | :--- | :-: | :--- | :--- | :--- | :--- |
| `ar_01_greek_yogurt_berry_almond` | 无糖希腊酸奶蓝莓杏仁杯 / 0% Greek Yogurt & Almond Cup | 3m | `["dairy", "nuts"]` | 减脂/塑形/维持 | 32.5g / 40.7g / 10.7g / **389** | 脱脂希腊酸奶(250g, `raw`)、蓝莓(80g, `raw`)、烤杏仁(15g, `cooked`)、无麸质燕麦(25g, `raw`) |
| `ar_02_convenience_chicken_sweetpotato` | 便利店即食鸡胸烤红薯组合 / Convenience Chicken & Sweet Potato | 2m | `[]` | 全目标 | 34.7g / 34.6g / 4.0g / **313** | 原味即食鸡胸(100g, `cooked`)、烤红薯(150g, `cooked`)、黄瓜(100g, `raw`) |
| `ar_03_tuna_riceball_seaweed` | 水浸金枪鱼紫菜手卷饭团 / Spring-Water Tuna Onigiri | 5m | `["shellfish"]` | 增肌/塑形/维持 | 27.4g / 43.0g / 1.4g / **294** | 水浸金枪鱼沥干(100g, `cooked`)、熟米饭(140g, `cooked`)、黄瓜(60g, `raw`)、烤海苔(3g, `cooked`) |
| `ar_04_vegan_pea_banana_shake` | 豌豆蛋白香蕉快速能量奶昔 / Vegan Pea-Protein Banana Shake | 2m | `[]` | 增肌/塑形/维持 | 32.0g / 41.9g / 3.1g / **324** | 豌豆分离蛋白(35g, `raw`)、香蕉(120g, `raw`)、无麸质燕麦(20g, `raw`) |

### 时段 4：恢复晚餐 `dinner`（`[17:30, 21:00)` · 5 道）

| `recipeId` | 菜名（中 / 英） | 用时 | `allergens[]` | `goalTags[]` | 宏量（P / C / F / kcal） | 食材明细（克重, 生熟） |
| :--- | :--- | :-: | :--- | :--- | :--- | :--- |
| `dn_01_salmon_quinoa_asparagus` | 香煎三文鱼藜麦芦笋盘 / Pan-Seared Salmon & Quinoa | 15m | `["shellfish"]` | 增肌/塑形/维持 | 40.5g / 37.8g / 23.1g / **521** | 三文鱼柳(150g, `raw`)、熟藜麦(150g, `cooked`)、芦笋(150g, `raw`) |
| `dn_02_stirfry_beef_broccoli_rice` | 西兰花炒嫩牛柳杂粮饭 / Stir-Fried Lean Beef & Broccoli | 15m | `["pork_beef"]` | 增肌/塑形/维持 | 42.2g / 54.2g / 16.0g / **530** | 瘦牛柳(150g, `raw`)、熟米饭(150g, `cooked`)、西兰花(180g, `raw`)、橄榄油(6g, `raw`) |
| `dn_03_steamed_chicken_yam_bokchoy` | 姜葱蒸鸡胸山药青菜盘 / Steamed Chicken, Yam & Bok Choy | 18m | `[]` | 减脂/塑形/维持 | 41.9g / 36.0g / 9.7g / **399** | 去皮鸡胸肉(160g, `raw`)、蒸铁棍山药(160g, `cooked`)、上海青(180g, `raw`)、橄榄油(5g, `raw`) |
| `dn_04_tomato_egg_tofu_soup` | 番茄嫩豆腐滑蛋蔬菜锅 / Tomato, Tofu & Egg-White Soup | 12m | `["soy", "egg"]` | 减脂/塑形/维持 | 47.9g / 38.2g / 16.9g / **496** | 豆腐(120g, `raw`)、全蛋(50g, `raw`)、纯蛋清(150g, `raw`)、番茄(200g, `raw`)、熟糙米饭(100g, `cooked`) |
| `dn_05_vegan_lentil_mushroom_quinoa` | 菌菇红扁豆藜麦暖心烩饭 / Vegan Mushroom & Lentil Skillet | 18m | `[]` | 增肌/塑形/维持 | 32.7g / 71.6g / 13.7g / **540** | 熟红扁豆(180g, `cooked`)、熟藜麦(120g, `cooked`)、香菇/口蘑(150g, `raw`)、菠菜(100g, `raw`)、南瓜籽(12g, `raw`)、橄榄油(4g, `raw`) |

### 时段 5：夜间简餐 `late_light_snack`（`[21:00, 06:00)` · 5 道，低脂助眠、支持跳过）

| `recipeId` | 菜名（中 / 英） | 用时 | `allergens[]` | `goalTags[]` | 宏量（P / C / F / kcal） | 食材明细（克重, 生熟） |
| :--- | :--- | :-: | :--- | :--- | :--- | :--- |
| `ls_01_cottage_cheese_cucumber` | 低脂茅屋芝士黄瓜小食 / 1% Cottage Cheese & Cucumber | 2m | `["dairy"]` | 减脂/塑形/维持 | 26.0g / 11.7g / 2.2g / **171** | 1%低脂茅屋芝士(200g, `raw`)、黄瓜(100g, `raw`)、小番茄(60g, `raw`) |
| `ls_02_warm_soymilk_tofu_cup` | 温热无糖豆浆豆腐羹 / Warm Soy Milk & Tofu Cup | 5m | `["soy"]` | 减脂/塑形/维持 | 20.4g / 4.8g / 11.2g / **202** | 无糖豆浆(200g, `cooked`)、老豆腐(80g, `raw`) |
| `ls_03_steamed_eggwhite_custard` | 嫩滑蛋清水蒸羹 / Warm Steamed Egg-White Custard | 8m | `["egg"]` | 减脂/塑形/维持 | 28.1g / 1.8g / 5.2g / **166** | 纯蛋清(200g, `raw`)、全蛋(50g, `raw`) |
| `ls_04_chicken_strips_tomato` | 轻食白灼鸡胸小番茄盘 / Poached Chicken & Cherry Tomatoes | 3m | `[]` | 减脂/塑形/维持 | 26.3g / 6.8g / 3.2g / **161** | 白灼鸡胸肉(80g, `cooked`)、小番茄(100g, `raw`)、黄瓜(80g, `raw`) |
| `ls_05_warm_pea_protein_cinnamon` | 温热肉桂豌豆蛋白晚安饮 / Warm Cinnamon Pea-Protein Nightcap | 2m | `[]` | 全目标 | 24.7g / 16.2g / 1.4g / **176** | 豌豆分离蛋白(30g, `raw`)、香蕉(60g, `raw`)、肉桂粉(2g, `raw`) |

## 验收条件

1. 24 道菜谱全部满足 `|kcal - (4P + 4C + 9F)| / (4P + 4C + 9F) <= 1%` 且无空过敏原字段或生熟缺失。
2. 任意勾选 1 项过敏原或纯素偏好时，5 个餐次时段均至少返回 1 道安全菜谱；勾选大豆过敏时 `bf_02`、`lu_02`、`lu_03`、`lu_04`、`dn_04`、`ls_02` 全部拦截（对齐 `F11`）。

## 执行记录

- 2026-12-18，完成 24 道分时菜谱的营养基准核算与 Atwater 误差复核（最大偏差 0.24%）及过敏原矩阵交叉核验；后续代码阶段将其导出为 `recipes_v1.json` 打包至 iPhone 本地目录并跑单元测试验证 `F11`。
