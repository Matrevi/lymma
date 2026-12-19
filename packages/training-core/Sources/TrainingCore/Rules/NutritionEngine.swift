import Foundation

/// 7 项标准过敏原枚举（对齐 `docs/specs/recipes-seed-v1.md`）。
public enum FoodAllergen: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case dairy
    case nuts
    case shellfish
    case gluten
    case soy
    case egg
    case porkBeef = "pork_beef"
}

/// 食材生熟口径：采购单严禁将 `raw` 与 `cooked` 混并。
public enum IngredientState: String, Codable, Sendable, Equatable, Hashable {
    case raw
    case cooked
}

/// 5 个本地餐次时段（左闭右开，对齐 `docs/modules/nutrition.md`）。
public enum MealSlot: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case breakfast = "breakfast"
    case lunch = "lunch"
    case afternoonRefuel = "afternoon_refuel"
    case dinner = "dinner"
    case lateLightSnack = "late_light_snack"

    public static func forLocalTime(hour: Int, minute: Int) -> MealSlot {
        let totalMinutes = hour * 60 + minute
        switch totalMinutes {
        case 360..<630:   return .breakfast        // [06:00, 10:30)
        case 630..<870:   return .lunch            // [10:30, 14:30)
        case 870..<1050:  return .afternoonRefuel  // [14:30, 17:30)
        case 1050..<1260: return .dinner           // [17:30, 21:00)
        default:          return .lateLightSnack   // [21:00, 次日 06:00)
        }
    }
}

public struct RecipeIngredient: Sendable, Codable, Equatable {
    public let name: String
    public let grams: Double
    public let unit: String
    public let state: IngredientState

    public init(name: String, grams: Double, unit: String = "g", state: IngredientState) {
        self.name = name
        self.grams = grams
        self.unit = unit
        self.state = state
    }
}

public struct NutritionMacros: Sendable, Codable, Equatable {
    public let proteinGrams: Double
    public let carbsGrams: Double
    public let fatGrams: Double
    public let kcal: Double

    public init(proteinGrams: Double, carbsGrams: Double, fatGrams: Double, kcal: Double) {
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.kcal = kcal
    }

    /// Atwater 能量估算 `4P + 4C + 9F`。
    public var atwaterKcal: Double {
        4.0 * proteinGrams + 4.0 * carbsGrams + 9.0 * fatGrams
    }

    /// 相对 Atwater 基准的能量偏差比例（规格要求 `<= 1%`）。
    public var atwaterDeviationRatio: Double {
        let base = atwaterKcal
        guard base > 0 else { return 0 }
        return abs(kcal - base) / base
    }

    /// 基于基础份量等比缩放，避免反复调倍产生累积误差。
    public func scaled(by factor: Double) -> NutritionMacros {
        NutritionMacros(
            proteinGrams: proteinGrams * factor,
            carbsGrams: carbsGrams * factor,
            fatGrams: fatGrams * factor,
            kcal: kcal * factor
        )
    }
}

public struct RecipeDefinition: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let version: Int
    public let slot: MealSlot
    public let nameZH: String
    public let nameEN: String
    public let prepMinutes: Int
    public let allergens: Set<FoodAllergen>
    public let isVegan: Bool
    public let goalTags: Set<FitnessGoal>
    public let macros: NutritionMacros
    public let ingredients: [RecipeIngredient]

    public init(
        id: String,
        version: Int = 1,
        slot: MealSlot,
        nameZH: String,
        nameEN: String,
        prepMinutes: Int,
        allergens: Set<FoodAllergen>,
        isVegan: Bool,
        goalTags: Set<FitnessGoal>,
        macros: NutritionMacros,
        ingredients: [RecipeIngredient]
    ) {
        self.id = id
        self.version = version
        self.slot = slot
        self.nameZH = nameZH
        self.nameEN = nameEN
        self.prepMinutes = prepMinutes
        self.allergens = allergens
        self.isVegan = isVegan
        self.goalTags = goalTags
        self.macros = macros
        self.ingredients = ingredients
    }
}

/// 用户饮食排除偏好（过敏原、纯素开关与自定义排除词分开存储）。
public struct DietaryPreferences: Sendable, Codable, Equatable {
    public var excludedAllergens: Set<FoodAllergen>
    public var isVeganOnly: Bool
    public var customExcludedIngredients: Set<String>

    public init(
        excludedAllergens: Set<FoodAllergen> = [],
        isVeganOnly: Bool = false,
        customExcludedIngredients: Set<String> = []
    ) {
        self.excludedAllergens = excludedAllergens
        self.isVeganOnly = isVeganOnly
        self.customExcludedIngredients = customExcludedIngredients
    }
}

/// 合并后的采购清单条目（同食材 + 同单位 + 同生熟口径才合并）。
public struct ShoppingListItem: Sendable, Codable, Equatable {
    public let name: String
    public let unit: String
    public let state: IngredientState
    public let totalAmount: Double

    public init(name: String, unit: String, state: IngredientState, totalAmount: Double) {
        self.name = name
        self.unit = unit
        self.state = state
        self.totalAmount = totalAmount
    }
}

/// 24 道经 Atwater 核验的离线分时防过敏菜谱种子库（100% 对齐 `docs/specs/recipes-seed-v1.md`）。
public enum RecipeSeedCatalog {
    private static let allGoals: Set<FitnessGoal> = [.muscleGain, .fatLoss, .toning, .maintain]
    private static let bulkToneMaintain: Set<FitnessGoal> = [.muscleGain, .toning, .maintain]
    private static let cutToneMaintain: Set<FitnessGoal> = [.fatLoss, .toning, .maintain]

    public static let all: [RecipeDefinition] = [
        // MARK: 时段 1：练后早餐 breakfast (5)
        RecipeDefinition(
            id: "bf_01_oats_whey_banana", slot: .breakfast,
            nameZH: "燕麦乳清香蕉能量碗", nameEN: "Whey Protein Oat & Banana Bowl", prepMinutes: 5,
            allergens: [.dairy], isVegan: false, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 33.5, carbsGrams: 64.5, fatGrams: 3.9, kcal: 427),
            ingredients: [
                RecipeIngredient(name: "无麸质燕麦", grams: 50, state: .raw),
                RecipeIngredient(name: "分离乳清", grams: 30, state: .raw),
                RecipeIngredient(name: "香蕉", grams: 100, state: .raw),
                RecipeIngredient(name: "蓝莓", grams: 50, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "bf_02_egg_corn_soymilk", slot: .breakfast,
            nameZH: "便利店煮蛋玉米无糖豆浆餐", nameEN: "Boiled Eggs, Corn & Soy Milk", prepMinutes: 3,
            allergens: [.egg, .soy], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 28.3, carbsGrams: 39.6, fatGrams: 19.3, kcal: 445),
            ingredients: [
                RecipeIngredient(name: "水煮全蛋", grams: 100, state: .cooked),
                RecipeIngredient(name: "蒸甜玉米粒", grams: 150, state: .cooked),
                RecipeIngredient(name: "无糖豆浆", grams: 300, state: .cooked),
                RecipeIngredient(name: "小番茄", grams: 80, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "bf_03_chicken_pumpkin_millet", slot: .breakfast,
            nameZH: "鸡胸南瓜小米粥", nameEN: "Chicken Breast & Pumpkin Millet Congee", prepMinutes: 10,
            allergens: [], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 40.5, carbsGrams: 51.6, fatGrams: 5.8, kcal: 421),
            ingredients: [
                RecipeIngredient(name: "熟鸡胸丝", grams: 100, state: .cooked),
                RecipeIngredient(name: "熟小米粥底", grams: 180, state: .cooked),
                RecipeIngredient(name: "蒸南瓜", grams: 120, state: .cooked),
                RecipeIngredient(name: "焯水菠菜", grams: 80, state: .cooked)
            ]
        ),
        RecipeDefinition(
            id: "bf_04_wholewheat_egg_avocado", slot: .breakfast,
            nameZH: "全麦吐司牛油果滑蛋盘", nameEN: "Whole-Wheat Toast, Eggs & Avocado", prepMinutes: 10,
            allergens: [.gluten, .egg], isVegan: false, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 34.0, carbsGrams: 38.7, fatGrams: 19.7, kcal: 468),
            ingredients: [
                RecipeIngredient(name: "全麦吐司", grams: 70, state: .cooked),
                RecipeIngredient(name: "全蛋", grams: 100, state: .raw),
                RecipeIngredient(name: "纯蛋清", grams: 100, state: .raw),
                RecipeIngredient(name: "牛油果", grams: 50, state: .raw),
                RecipeIngredient(name: "小番茄", grams: 80, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "bf_05_vegan_pea_berry_oats", slot: .breakfast,
            nameZH: "豌豆蛋白蓝莓香蕉燕麦杯", nameEN: "Vegan Pea-Protein Berry Oat Cup", prepMinutes: 5,
            allergens: [], isVegan: true, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 37.8, carbsGrams: 70.6, fatGrams: 8.2, kcal: 507),
            ingredients: [
                RecipeIngredient(name: "无麸质燕麦", grams: 50, state: .raw),
                RecipeIngredient(name: "豌豆分离蛋白", grams: 35, state: .raw),
                RecipeIngredient(name: "香蕉", grams: 100, state: .raw),
                RecipeIngredient(name: "蓝莓", grams: 60, state: .raw),
                RecipeIngredient(name: "奇亚籽", grams: 10, state: .raw)
            ]
        ),

        // MARK: 时段 2：恢复午餐 lunch (5)
        RecipeDefinition(
            id: "lu_01_chicken_rice_broccoli", slot: .lunch,
            nameZH: "黑椒鸡胸西兰花糙米碗", nameEN: "Black Pepper Chicken & Brown Rice", prepMinutes: 15,
            allergens: [], isVegan: false, goalTags: allGoals,
            macros: NutritionMacros(proteinGrams: 43.6, carbsGrams: 56.0, fatGrams: 11.2, kcal: 499),
            ingredients: [
                RecipeIngredient(name: "去皮鸡胸肉", grams: 150, state: .raw),
                RecipeIngredient(name: "熟糙米饭", grams: 180, state: .cooked),
                RecipeIngredient(name: "西兰花", grams: 150, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 5, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "lu_02_braised_beef_sweetpotato", slot: .lunch,
            nameZH: "卤牛腱红薯油麦菜便当", nameEN: "Spiced Beef Shank & Sweet Potato", prepMinutes: 8,
            allergens: [.porkBeef, .soy, .gluten], isVegan: false, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 45.0, carbsGrams: 48.4, fatGrams: 12.2, kcal: 483),
            ingredients: [
                RecipeIngredient(name: "卤瘦牛腱", grams: 140, state: .cooked),
                RecipeIngredient(name: "蒸红薯", grams: 200, state: .cooked),
                RecipeIngredient(name: "油麦菜", grams: 150, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 5, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "lu_03_shrimp_soba_cucumber", slot: .lunch,
            nameZH: "鲜虾仁荞麦面清爽碗", nameEN: "Garlic Shrimp & Soba Noodle Bowl", prepMinutes: 12,
            allergens: [.shellfish, .gluten, .soy], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 47.9, carbsGrams: 44.8, fatGrams: 6.4, kcal: 428),
            ingredients: [
                RecipeIngredient(name: "去壳鲜虾仁", grams: 180, state: .raw),
                RecipeIngredient(name: "熟荞麦面", grams: 180, state: .cooked),
                RecipeIngredient(name: "黄瓜", grams: 100, state: .raw),
                RecipeIngredient(name: "小油菜", grams: 120, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 5, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "lu_04_tofu_edamame_quinoa", slot: .lunch,
            nameZH: "煎老豆腐毛豆藜麦能量碗", nameEN: "Seared Tofu, Edamame & Quinoa", prepMinutes: 15,
            allergens: [.soy], isVegan: true, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 43.8, carbsGrams: 46.0, fatGrams: 22.9, kcal: 565),
            ingredients: [
                RecipeIngredient(name: "老豆腐", grams: 150, state: .raw),
                RecipeIngredient(name: "熟毛豆仁", grams: 70, state: .cooked),
                RecipeIngredient(name: "熟藜麦", grams: 150, state: .cooked),
                RecipeIngredient(name: "菠菜", grams: 100, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 3, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "lu_05_vegan_chickpea_lentil_bowl", slot: .lunch,
            nameZH: "鹰嘴豆红扁豆烤南瓜藜麦碗", nameEN: "Chickpea, Lentil & Quinoa Bowl", prepMinutes: 15,
            allergens: [], isVegan: true, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 31.7, carbsGrams: 94.5, fatGrams: 10.8, kcal: 602),
            ingredients: [
                RecipeIngredient(name: "熟鹰嘴豆", grams: 120, state: .cooked),
                RecipeIngredient(name: "熟红扁豆", grams: 150, state: .cooked),
                RecipeIngredient(name: "熟藜麦", grams: 80, state: .cooked),
                RecipeIngredient(name: "南瓜块", grams: 120, state: .raw),
                RecipeIngredient(name: "西兰花", grams: 100, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 5, state: .raw)
            ]
        ),

        // MARK: 时段 3：下午加餐 afternoon_refuel (4)
        RecipeDefinition(
            id: "ar_01_greek_yogurt_berry_almond", slot: .afternoonRefuel,
            nameZH: "无糖希腊酸奶蓝莓杏仁杯", nameEN: "0% Greek Yogurt & Almond Cup", prepMinutes: 3,
            allergens: [.dairy, .nuts], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 32.5, carbsGrams: 40.7, fatGrams: 10.7, kcal: 389),
            ingredients: [
                RecipeIngredient(name: "脱脂希腊酸奶", grams: 250, state: .raw),
                RecipeIngredient(name: "蓝莓", grams: 80, state: .raw),
                RecipeIngredient(name: "烤杏仁", grams: 15, state: .cooked),
                RecipeIngredient(name: "无麸质燕麦", grams: 25, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "ar_02_convenience_chicken_sweetpotato", slot: .afternoonRefuel,
            nameZH: "便利店即食鸡胸烤红薯组合", nameEN: "Convenience Chicken & Sweet Potato", prepMinutes: 2,
            allergens: [], isVegan: false, goalTags: allGoals,
            macros: NutritionMacros(proteinGrams: 34.7, carbsGrams: 34.6, fatGrams: 4.0, kcal: 313),
            ingredients: [
                RecipeIngredient(name: "原味即食鸡胸", grams: 100, state: .cooked),
                RecipeIngredient(name: "烤红薯", grams: 150, state: .cooked),
                RecipeIngredient(name: "黄瓜", grams: 100, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "ar_03_tuna_riceball_seaweed", slot: .afternoonRefuel,
            nameZH: "水浸金枪鱼紫菜手卷饭团", nameEN: "Spring-Water Tuna Onigiri", prepMinutes: 5,
            allergens: [.shellfish], isVegan: false, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 27.4, carbsGrams: 43.0, fatGrams: 1.4, kcal: 294),
            ingredients: [
                RecipeIngredient(name: "水浸金枪鱼沥干", grams: 100, state: .cooked),
                RecipeIngredient(name: "熟米饭", grams: 140, state: .cooked),
                RecipeIngredient(name: "黄瓜", grams: 60, state: .raw),
                RecipeIngredient(name: "烤海苔", grams: 3, state: .cooked)
            ]
        ),
        RecipeDefinition(
            id: "ar_04_vegan_pea_banana_shake", slot: .afternoonRefuel,
            nameZH: "豌豆蛋白香蕉快速能量奶昔", nameEN: "Vegan Pea-Protein Banana Shake", prepMinutes: 2,
            allergens: [], isVegan: true, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 32.0, carbsGrams: 41.9, fatGrams: 3.1, kcal: 324),
            ingredients: [
                RecipeIngredient(name: "豌豆分离蛋白", grams: 35, state: .raw),
                RecipeIngredient(name: "香蕉", grams: 120, state: .raw),
                RecipeIngredient(name: "无麸质燕麦", grams: 20, state: .raw)
            ]
        ),

        // MARK: 时段 4：恢复晚餐 dinner (5)
        RecipeDefinition(
            id: "dn_01_salmon_quinoa_asparagus", slot: .dinner,
            nameZH: "香煎三文鱼藜麦芦笋盘", nameEN: "Pan-Seared Salmon & Quinoa", prepMinutes: 15,
            allergens: [.shellfish], isVegan: false, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 40.5, carbsGrams: 37.8, fatGrams: 23.1, kcal: 521),
            ingredients: [
                RecipeIngredient(name: "三文鱼柳", grams: 150, state: .raw),
                RecipeIngredient(name: "熟藜麦", grams: 150, state: .cooked),
                RecipeIngredient(name: "芦笋", grams: 150, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "dn_02_stirfry_beef_broccoli_rice", slot: .dinner,
            nameZH: "西兰花炒嫩牛柳杂粮饭", nameEN: "Stir-Fried Lean Beef & Broccoli", prepMinutes: 15,
            allergens: [.porkBeef], isVegan: false, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 42.2, carbsGrams: 54.2, fatGrams: 16.0, kcal: 530),
            ingredients: [
                RecipeIngredient(name: "瘦牛柳", grams: 150, state: .raw),
                RecipeIngredient(name: "熟米饭", grams: 150, state: .cooked),
                RecipeIngredient(name: "西兰花", grams: 180, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 6, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "dn_03_steamed_chicken_yam_bokchoy", slot: .dinner,
            nameZH: "姜葱蒸鸡胸山药青菜盘", nameEN: "Steamed Chicken, Yam & Bok Choy", prepMinutes: 18,
            allergens: [], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 41.9, carbsGrams: 36.0, fatGrams: 9.7, kcal: 399),
            ingredients: [
                RecipeIngredient(name: "去皮鸡胸肉", grams: 160, state: .raw),
                RecipeIngredient(name: "蒸铁棍山药", grams: 160, state: .cooked),
                RecipeIngredient(name: "上海青", grams: 180, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 5, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "dn_04_tomato_egg_tofu_soup", slot: .dinner,
            nameZH: "番茄嫩豆腐滑蛋蔬菜锅", nameEN: "Tomato, Tofu & Egg-White Soup", prepMinutes: 12,
            allergens: [.soy, .egg], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 47.9, carbsGrams: 38.2, fatGrams: 16.9, kcal: 496),
            ingredients: [
                RecipeIngredient(name: "豆腐", grams: 120, state: .raw),
                RecipeIngredient(name: "全蛋", grams: 50, state: .raw),
                RecipeIngredient(name: "纯蛋清", grams: 150, state: .raw),
                RecipeIngredient(name: "番茄", grams: 200, state: .raw),
                RecipeIngredient(name: "熟糙米饭", grams: 100, state: .cooked)
            ]
        ),
        RecipeDefinition(
            id: "dn_05_vegan_lentil_mushroom_quinoa", slot: .dinner,
            nameZH: "菌菇红扁豆藜麦暖心烩饭", nameEN: "Vegan Mushroom & Lentil Skillet", prepMinutes: 18,
            allergens: [], isVegan: true, goalTags: bulkToneMaintain,
            macros: NutritionMacros(proteinGrams: 32.7, carbsGrams: 71.6, fatGrams: 13.7, kcal: 540),
            ingredients: [
                RecipeIngredient(name: "熟红扁豆", grams: 180, state: .cooked),
                RecipeIngredient(name: "熟藜麦", grams: 120, state: .cooked),
                RecipeIngredient(name: "香菇/口蘑", grams: 150, state: .raw),
                RecipeIngredient(name: "菠菜", grams: 100, state: .raw),
                RecipeIngredient(name: "南瓜籽", grams: 12, state: .raw),
                RecipeIngredient(name: "橄榄油", grams: 4, state: .raw)
            ]
        ),

        // MARK: 时段 5：夜间简餐 late_light_snack (5)
        RecipeDefinition(
            id: "ls_01_cottage_cheese_cucumber", slot: .lateLightSnack,
            nameZH: "低脂茅屋芝士黄瓜小食", nameEN: "1% Cottage Cheese & Cucumber", prepMinutes: 2,
            allergens: [.dairy], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 26.0, carbsGrams: 11.7, fatGrams: 2.2, kcal: 171),
            ingredients: [
                RecipeIngredient(name: "1%低脂茅屋芝士", grams: 200, state: .raw),
                RecipeIngredient(name: "黄瓜", grams: 100, state: .raw),
                RecipeIngredient(name: "小番茄", grams: 60, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "ls_02_warm_soymilk_tofu_cup", slot: .lateLightSnack,
            nameZH: "温热无糖豆浆豆腐羹", nameEN: "Warm Soy Milk & Tofu Cup", prepMinutes: 5,
            allergens: [.soy], isVegan: true, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 20.4, carbsGrams: 4.8, fatGrams: 11.2, kcal: 202),
            ingredients: [
                RecipeIngredient(name: "无糖豆浆", grams: 200, state: .cooked),
                RecipeIngredient(name: "老豆腐", grams: 80, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "ls_03_steamed_eggwhite_custard", slot: .lateLightSnack,
            nameZH: "嫩滑蛋清水蒸羹", nameEN: "Warm Steamed Egg-White Custard", prepMinutes: 8,
            allergens: [.egg], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 28.1, carbsGrams: 1.8, fatGrams: 5.2, kcal: 166),
            ingredients: [
                RecipeIngredient(name: "纯蛋清", grams: 200, state: .raw),
                RecipeIngredient(name: "全蛋", grams: 50, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "ls_04_chicken_strips_tomato", slot: .lateLightSnack,
            nameZH: "轻食白灼鸡胸小番茄盘", nameEN: "Poached Chicken & Cherry Tomatoes", prepMinutes: 3,
            allergens: [], isVegan: false, goalTags: cutToneMaintain,
            macros: NutritionMacros(proteinGrams: 26.3, carbsGrams: 6.8, fatGrams: 3.2, kcal: 161),
            ingredients: [
                RecipeIngredient(name: "白灼鸡胸肉", grams: 80, state: .cooked),
                RecipeIngredient(name: "小番茄", grams: 100, state: .raw),
                RecipeIngredient(name: "黄瓜", grams: 80, state: .raw)
            ]
        ),
        RecipeDefinition(
            id: "ls_05_warm_pea_protein_cinnamon", slot: .lateLightSnack,
            nameZH: "温热肉桂豌豆蛋白晚安饮", nameEN: "Warm Cinnamon Pea-Protein Nightcap", prepMinutes: 2,
            allergens: [], isVegan: true, goalTags: allGoals,
            macros: NutritionMacros(proteinGrams: 24.7, carbsGrams: 16.2, fatGrams: 1.4, kcal: 176),
            ingredients: [
                RecipeIngredient(name: "豌豆分离蛋白", grams: 30, state: .raw),
                RecipeIngredient(name: "香蕉", grams: 60, state: .raw),
                RecipeIngredient(name: "肉桂粉", grams: 2, state: .raw)
            ]
        )
    ]

    private static let byID: [String: RecipeDefinition] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    public static func recipe(for id: String) -> RecipeDefinition? {
        byID[id]
    }
}

/// 分时防过敏推荐、份量缩放与采购单合并引擎。
public enum NutritionEngine {
    /// 硬过滤永远先于排序；无匹配返回空数组，绝不静默放宽排除条件。
    public static func recommendRecipes(
        slot: MealSlot,
        preferences: DietaryPreferences,
        goal: FitnessGoal? = nil,
        maxPrepMinutes: Int? = nil
    ) -> [RecipeDefinition] {
        let excludedWords = preferences.customExcludedIngredients
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        let safe = RecipeSeedCatalog.all.filter { recipe in
            guard recipe.slot == slot else { return false }
            guard recipe.allergens.isDisjoint(with: preferences.excludedAllergens) else { return false }
            if preferences.isVeganOnly && !recipe.isVegan { return false }
            if let maxPrepMinutes, recipe.prepMinutes > maxPrepMinutes { return false }
            if !excludedWords.isEmpty {
                for ingredient in recipe.ingredients {
                    let lower = ingredient.name.lowercased()
                    if excludedWords.contains(where: { lower.contains($0) }) {
                        return false
                    }
                }
            }
            return true
        }

        guard let goal else { return safe }
        return safe.sorted { lhs, rhs in
            let lMatch = lhs.goalTags.contains(goal) ? 0 : 1
            let rMatch = rhs.goalTags.contains(goal) ? 0 : 1
            if lMatch != rMatch { return lMatch < rMatch }
            return lhs.prepMinutes < rhs.prepMinutes
        }
    }

    /// 按比例缩放食材（仅换算材料，不线性倍增烹饪时间）。
    public static func scaledIngredients(
        for recipe: RecipeDefinition,
        servingsMultiplier: Double
    ) throws(TrainingFailure) -> [RecipeIngredient] {
        guard servingsMultiplier.isFinite, servingsMultiplier >= 0.5, servingsMultiplier <= 2.0 else {
            throw .invalidInput
        }
        return recipe.ingredients.map { item in
            RecipeIngredient(
                name: item.name,
                grams: (item.grams * servingsMultiplier * 10.0).rounded() / 10.0,
                unit: item.unit,
                state: item.state
            )
        }
    }

    /// 合并采购清单：仅同食材、同单位、同生熟口径（`raw` vs `cooked` 严禁混并）才累加。
    public static func mergeShoppingList(
        plannedMeals: [(recipe: RecipeDefinition, servings: Double)]
    ) -> [ShoppingListItem] {
        struct Key: Hashable {
            let name: String
            let unit: String
            let state: IngredientState
        }
        var order: [Key] = []
        var totals: [Key: Double] = [:]

        for entry in plannedMeals {
            guard entry.servings.isFinite, entry.servings > 0 else { continue }
            for ingredient in entry.recipe.ingredients {
                let key = Key(name: ingredient.name, unit: ingredient.unit, state: ingredient.state)
                if totals[key] == nil {
                    order.append(key)
                }
                totals[key, default: 0] += ingredient.grams * entry.servings
            }
        }

        return order.map { key in
            let rounded = ((totals[key] ?? 0) * 10.0).rounded() / 10.0
            return ShoppingListItem(
                name: key.name,
                unit: key.unit,
                state: key.state,
                totalAmount: rounded
            )
        }
    }
}
