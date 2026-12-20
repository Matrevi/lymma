import Foundation
import TrainingCore

/// 已确认的实际餐食摄入（与计划排餐严格分开，支持可空宏量、按克重缩放及最多 4 张本机受保护照片）。
struct FoodEntryRecord: Identifiable, Sendable, Codable, Equatable {
    static let maxPhotoCount = 4

    let id: UUID
    let localDate: String // YYYY-MM-DD
    let slot: TrainingCore.MealSlot
    let title: String
    let recipeID: String?
    let optionalBaseMacros: OptionalNutritionMacros
    let servingsMultiplier: Double
    let grams: Int?
    let baseWeightGrams: Int?
    let photoFileNames: [String]
    let revision: Int

    enum CodingKeys: String, CodingKey {
        case id, localDate, slot, title, recipeID
        case baseMacros, optionalBaseMacros
        case servingsMultiplier, grams, baseWeightGrams, photoFileNames, revision
    }

    init(
        id: UUID,
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String?,
        baseMacros: NutritionMacros,
        servingsMultiplier: Double,
        grams: Int? = nil,
        baseWeightGrams: Int? = nil,
        photoFileNames: [String] = [],
        revision: Int
    ) {
        self.id = id
        self.localDate = localDate
        self.slot = slot
        self.title = title
        self.recipeID = recipeID
        self.optionalBaseMacros = OptionalNutritionMacros(baseMacros)
        self.servingsMultiplier = servingsMultiplier
        self.grams = grams
        self.baseWeightGrams = baseWeightGrams
        self.photoFileNames = photoFileNames
        self.revision = revision
    }

    init(
        id: UUID,
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String?,
        optionalBaseMacros: OptionalNutritionMacros,
        servingsMultiplier: Double,
        grams: Int?,
        baseWeightGrams: Int?,
        photoFileNames: [String],
        revision: Int
    ) {
        self.id = id
        self.localDate = localDate
        self.slot = slot
        self.title = title
        self.recipeID = recipeID
        self.optionalBaseMacros = optionalBaseMacros
        self.servingsMultiplier = servingsMultiplier
        self.grams = grams
        self.baseWeightGrams = baseWeightGrams
        self.photoFileNames = photoFileNames
        self.revision = revision
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        localDate = try container.decode(String.self, forKey: .localDate)
        slot = try container.decode(TrainingCore.MealSlot.self, forKey: .slot)
        title = try container.decode(String.self, forKey: .title)
        recipeID = try container.decodeIfPresent(String.self, forKey: .recipeID)
        if let opt = try container.decodeIfPresent(OptionalNutritionMacros.self, forKey: .optionalBaseMacros) {
            optionalBaseMacros = opt
        } else if let legacy = try container.decodeIfPresent(NutritionMacros.self, forKey: .baseMacros) {
            optionalBaseMacros = OptionalNutritionMacros(legacy)
        } else {
            optionalBaseMacros = OptionalNutritionMacros()
        }
        servingsMultiplier = try container.decodeIfPresent(Double.self, forKey: .servingsMultiplier) ?? 1.0
        grams = try container.decodeIfPresent(Int.self, forKey: .grams)
        baseWeightGrams = try container.decodeIfPresent(Int.self, forKey: .baseWeightGrams)
        photoFileNames = try container.decodeIfPresent([String].self, forKey: .photoFileNames) ?? []
        revision = try container.decode(Int.self, forKey: .revision)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(localDate, forKey: .localDate)
        try container.encode(slot, forKey: .slot)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(recipeID, forKey: .recipeID)
        try container.encode(optionalBaseMacros, forKey: .optionalBaseMacros)
        try container.encode(servingsMultiplier, forKey: .servingsMultiplier)
        try container.encodeIfPresent(grams, forKey: .grams)
        try container.encodeIfPresent(baseWeightGrams, forKey: .baseWeightGrams)
        try container.encode(photoFileNames, forKey: .photoFileNames)
        try container.encode(revision, forKey: .revision)
    }

    var effectiveScaleFactor: Double {
        if let grams, let baseWeightGrams, baseWeightGrams > 0 {
            return Double(grams) / Double(baseWeightGrams)
        }
        return servingsMultiplier
    }

    var effectiveOptionalMacros: OptionalNutritionMacros {
        optionalBaseMacros.scaled(by: effectiveScaleFactor)
    }

    var effectiveMacros: NutritionMacros {
        let scaled = effectiveOptionalMacros
        return NutritionMacros(
            proteinGrams: scaled.proteinGrams ?? 0,
            carbsGrams: scaled.carbsGrams ?? 0,
            fatGrams: scaled.fatGrams ?? 0,
            kcal: scaled.kcal ?? 0
        )
    }
}

/// 饮水记录（单列 mL）。
struct WaterEntryRecord: Identifiable, Sendable, Codable, Equatable {
    let id: UUID
    let localDate: String
    let milliliters: Int
    let recordedAt: Date
}

/// 计划排餐条目（仅用于排餐与采购单合并，确认吃过前绝不计入实际摄入）。
struct PlannedMealSlot: Identifiable, Sendable, Codable, Equatable {
    let id: UUID
    let localDate: String
    let slot: TrainingCore.MealSlot
    let recipeID: String
    let servings: Double
}

struct DailyNutritionSummary: Sendable, Equatable {
    let localDate: String
    let totalKcal: Double
    let totalProteinGrams: Double
    let totalCarbsGrams: Double
    let totalFatGrams: Double
    let totalWaterMilliliters: Int
    let confirmedMealCount: Int
}

/// v3 严格缺测语义的当日营养汇总（缺热量不填零，区分「今日摄入」与「已统计摄入」）。
struct OptionalDailyNutritionSummary: Sendable, Equatable {
    let localDate: String
    let totalKcal: Double?
    let totalProteinGrams: Double?
    let totalCarbsGrams: Double?
    let totalFatGrams: Double?
    let hasIncompleteMacros: Bool
    let totalWaterMilliliters: Int
    let confirmedMealCount: Int
    let dailyCalorieGoal: Int?
}

/// 本机受保护原子存储：管理实际餐食、餐食照片、饮水与饮水计划、饮食排除偏好、排餐撤销与采购清单勾选。
actor LocalNutritionStore: PhoneNutritionStore {
    private static let currentSchema = 1
    static let maxPlannedServings = 6.0

    private struct Storage: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var preferences: DietaryPreferences
        var dailyCalorieGoal: Int?
        var hydrationPlan: HydrationPlanRecord?
        var foodEntries: [UUID: FoodEntryRecord]
        var deletedFoodEntries: [UUID: Int]
        var waterEntries: [UUID: WaterEntryRecord]
        var waterOrder: [UUID]
        var plannedMeals: [UUID: PlannedMealSlot]
        var appliedMealCards: Set<UUID> = []
        var previousPlannedMeals: [UUID: PlannedMealSlot]?
        var checkedShoppingKeys: Set<String>

        enum CodingKeys: String, CodingKey {
            case schema, minWriterSchema, generation, preferences
            case dailyCalorieGoal, hydrationPlan
            case foodEntries, deletedFoodEntries
            case waterEntries, waterOrder
            case plannedMeals, previousPlannedMeals, checkedShoppingKeys, appliedMealCards
        }

        init(
            schema: Int = LocalNutritionStore.currentSchema,
            minWriterSchema: Int = LocalNutritionStore.currentSchema,
            generation: Int64 = 0,
            preferences: DietaryPreferences = DietaryPreferences(),
            dailyCalorieGoal: Int? = nil,
            hydrationPlan: HydrationPlanRecord? = nil,
            foodEntries: [UUID: FoodEntryRecord] = [:],
            deletedFoodEntries: [UUID: Int] = [:],
            waterEntries: [UUID: WaterEntryRecord] = [:],
            waterOrder: [UUID] = [],
            plannedMeals: [UUID: PlannedMealSlot] = [:],
            previousPlannedMeals: [UUID: PlannedMealSlot]? = nil,
            checkedShoppingKeys: Set<String> = []
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.preferences = preferences
            self.dailyCalorieGoal = dailyCalorieGoal
            self.hydrationPlan = hydrationPlan
            self.foodEntries = foodEntries
            self.deletedFoodEntries = deletedFoodEntries
            self.waterEntries = waterEntries
            self.waterOrder = waterOrder
            self.plannedMeals = plannedMeals
            self.previousPlannedMeals = previousPlannedMeals
            self.checkedShoppingKeys = checkedShoppingKeys
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schema = try container.decode(Int.self, forKey: .schema)
            minWriterSchema = try container.decodeIfPresent(Int.self, forKey: .minWriterSchema) ?? 1
            generation = try container.decodeIfPresent(Int64.self, forKey: .generation) ?? 0
            preferences = try container.decodeIfPresent(DietaryPreferences.self, forKey: .preferences) ?? DietaryPreferences()
            dailyCalorieGoal = try container.decodeIfPresent(Int.self, forKey: .dailyCalorieGoal)
            hydrationPlan = try container.decodeIfPresent(HydrationPlanRecord.self, forKey: .hydrationPlan)
            foodEntries = try container.decodeIfPresent([UUID: FoodEntryRecord].self, forKey: .foodEntries) ?? [:]
            deletedFoodEntries = try container.decodeIfPresent([UUID: Int].self, forKey: .deletedFoodEntries) ?? [:]
            waterEntries = try container.decodeIfPresent([UUID: WaterEntryRecord].self, forKey: .waterEntries) ?? [:]
            waterOrder = try container.decodeIfPresent([UUID].self, forKey: .waterOrder)
                ?? waterEntries.values.sorted { $0.recordedAt < $1.recordedAt }.map(\.id)
            appliedMealCards = try container.decodeIfPresent(Set<UUID>.self, forKey: .appliedMealCards) ?? []
            plannedMeals = try container.decodeIfPresent([UUID: PlannedMealSlot].self, forKey: .plannedMeals) ?? [:]
            previousPlannedMeals = try container.decodeIfPresent([UUID: PlannedMealSlot].self, forKey: .previousPlannedMeals)
            checkedShoppingKeys = try container.decodeIfPresent(Set<String>.self, forKey: .checkedShoppingKeys) ?? []
        }
    }

    private let folder: URL
    private var file: URL { folder.appending(path: "nutrition.json") }
    private var photosFolder: URL { folder.appending(path: "meal_photos") }

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Nutrition")) {
        self.folder = folder
    }

    // MARK: - 饮食排除偏好与目标（修改偏好不改写历史摄入）

    func preferences() throws(TrainingFailure) -> DietaryPreferences {
        try read().preferences
    }

    func updatePreferences(_ preferences: DietaryPreferences) throws(TrainingFailure) {
        if let maxMin = preferences.maxPrepMinutes, maxMin < 0 {
            throw .invalidInput
        }
        var storage = try read()
        storage.preferences = preferences
        try write(&storage)
    }

    func dailyCalorieGoal() throws(TrainingFailure) -> Int? {
        try read().dailyCalorieGoal
    }

    func setDailyCalorieGoal(_ goal: Int?) throws(TrainingFailure) {
        if let goal, !(1...99_999).contains(goal) {
            throw .invalidInput
        }
        var storage = try read()
        storage.dailyCalorieGoal = goal
        try write(&storage)
    }

    func hydrationPlan() throws(TrainingFailure) -> HydrationPlanRecord? {
        try read().hydrationPlan
    }

    func saveHydrationPlan(_ plan: HydrationPlanRecord?) throws(TrainingFailure) {
        if let plan, !plan.isValid {
            throw .invalidInput
        }
        var storage = try read()
        storage.hydrationPlan = plan
        try write(&storage)
    }

    /// 结合已保存偏好筛选指定餐次候选菜谱。
    func recommendRecipes(for slot: TrainingCore.MealSlot, goal: FitnessGoal? = nil) throws(TrainingFailure) -> [RecipeDefinition] {
        let prefs = try read().preferences
        return NutritionEngine.recommendRecipes(slot: slot, preferences: prefs, goal: goal)
    }

    /// 供 v3 饮食页消费的确定性分时推荐（无安全匹配返回 `nil`）。
    func dailyRecommendation(for slot: TrainingCore.MealSlot, goal: FitnessGoal? = nil) throws(TrainingFailure) -> RecipeDefinition? {
        let prefs = try read().preferences
        return NutritionEngine.dailyRecommendation(slot: slot, preferences: prefs, goal: goal)
    }

    // MARK: - 实际摄入（仅确认记录进入当日汇总）

    func foodEntries(for localDate: String) throws(TrainingFailure) -> [FoodEntryRecord] {
        try read().foodEntries.values
            .filter { $0.localDate == localDate }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func foodEntries(in dates: Set<String>) async throws(TrainingFailure) -> [FoodEntryRecord] {
        try read().foodEntries.values.filter { dates.contains($0.localDate) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func confirmFoodEntry(
        id: UUID = UUID(),
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String? = nil,
        baseMacros: NutritionMacros,
        servingsMultiplier: Double = 1.0,
        expectedRevision: Int = 0
    ) throws(TrainingFailure) -> FoodEntryRecord {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              servingsMultiplier.isFinite,
              servingsMultiplier >= 0.5,
              servingsMultiplier <= 2.0,
              baseMacros.proteinGrams >= 0,
              baseMacros.carbsGrams >= 0,
              baseMacros.fatGrams >= 0,
              baseMacros.kcal >= 0,
              expectedRevision >= 0 else {
            throw .invalidInput
        }

        return try upsertFoodEntry(
            id: id,
            localDate: localDate,
            slot: slot,
            title: trimmed,
            recipeID: recipeID,
            optionalBaseMacros: OptionalNutritionMacros(baseMacros),
            servingsMultiplier: servingsMultiplier,
            grams: nil,
            baseWeightGrams: nil,
            photoDataList: nil,
            expectedRevision: expectedRevision
        )
    }

    /// v3 灵活记餐入口：支持全空/部分可空宏量、按克重缩放与最多 4 张本机受保护照片。
    func confirmFlexibleFoodEntry(
        id: UUID = UUID(),
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String? = nil,
        grams: Int = 100,
        baseWeightGrams: Int = 100,
        macros: OptionalNutritionMacros = OptionalNutritionMacros(),
        photoDataList: [Data] = [],
        expectedRevision: Int = 0
    ) throws(TrainingFailure) -> FoodEntryRecord {
        try writeFlexibleFoodEntry(id: id, localDate: localDate, slot: slot, title: title, recipeID: recipeID,
                                   grams: grams, baseWeightGrams: baseWeightGrams, macros: macros,
                                   photoDataList: photoDataList, expectedRevision: expectedRevision)
    }

    /// nil 仅用于保留原记录的附件，空数组表示用户主动清空。
    func writeFlexibleFoodEntry(
        id: UUID, localDate: String, slot: TrainingCore.MealSlot, title: String, recipeID: String?,
        grams: Int, baseWeightGrams: Int, macros: OptionalNutritionMacros,
        photoDataList: [Data]?, expectedRevision: Int
    ) throws(TrainingFailure) -> FoodEntryRecord {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CalendarDayPlan.isValidLocalDateKey(localDate),
              (1...10_000).contains(grams),
              baseWeightGrams > 0,
              (photoDataList?.count ?? 0) <= FoodEntryRecord.maxPhotoCount,
              photoDataList != nil || expectedRevision > 0,
              macros.isValid,
              expectedRevision >= 0 else {
            throw .invalidInput
        }
        if recipeID != nil, macros.kcal == nil {
            throw .invalidInput
        }
        guard recipeID != nil || photoDataList?.isEmpty == false || !trimmed.isEmpty else {
            throw .invalidInput
        }
        let resolvedTitle = trimmed.isEmpty
            ? (recipeID.flatMap { RecipeSeedCatalog.recipe(for: $0)?.nameZH } ?? "餐食照片")
            : trimmed

        return try upsertFoodEntry(
            id: id,
            localDate: localDate,
            slot: slot,
            title: resolvedTitle,
            recipeID: recipeID,
            optionalBaseMacros: macros,
            servingsMultiplier: Double(grams) / Double(baseWeightGrams),
            grams: grams,
            baseWeightGrams: baseWeightGrams,
            photoDataList: photoDataList,
            expectedRevision: expectedRevision
        )
    }

    func loadMealPhotoData(fileName: String) throws(TrainingFailure) -> Data? {
        guard !fileName.isEmpty,
              !fileName.contains("/"),
              !fileName.contains("\\"),
              !fileName.contains("..") else {
            throw .invalidInput
        }
        let url = photosFolder.appending(path: fileName)
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw .unavailable
        }
    }

    func deleteFoodEntry(id: UUID, expectedRevision: Int) throws(TrainingFailure) {
        guard expectedRevision > 0 else { throw .invalidInput }
        var storage = try read()
        if let delRev = storage.deletedFoodEntries[id] {
            if expectedRevision == delRev - 1 { return }
            throw .staleRevision
        }
        guard let existing = storage.foodEntries[id], existing.revision == expectedRevision else {
            throw .staleRevision
        }
        storage.foodEntries[id] = nil
        storage.deletedFoodEntries[id] = existing.revision + 1
        try write(&storage)
        cleanupPhotoFiles(existing.photoFileNames)
    }

    // MARK: - 饮水记录与撤回

    func waterEntries(in dates: Set<String>) throws(TrainingFailure) -> [WaterEntryRecord] {
        try read().waterEntries.values.filter { dates.contains($0.localDate) }
    }

    func waterEntries(for localDate: String) throws(TrainingFailure) -> [WaterEntryRecord] {
        let storage = try read()
        return storage.waterOrder.compactMap { id in
            guard let entry = storage.waterEntries[id], entry.localDate == localDate else { return nil }
            return entry
        }
    }

    func logWater(localDate: String, milliliters: Int, recordedAt: Date = .now) throws(TrainingFailure) -> WaterEntryRecord {
        guard milliliters > 0, milliliters <= 5_000 else { throw .invalidInput }
        var storage = try read()
        let entry = WaterEntryRecord(id: UUID(), localDate: localDate, milliliters: milliliters, recordedAt: recordedAt)
        storage.waterEntries[entry.id] = entry
        storage.waterOrder.append(entry.id)
        try write(&storage)
        return entry
    }

    /// 撤回指定本地日的最后一条饮水记录（对齐 v3 `undoDrink()`）。
    @discardableResult
    func undoLastWater(for localDate: String) throws(TrainingFailure) -> WaterEntryRecord? {
        var storage = try read()
        guard let orderIndex = storage.waterOrder.lastIndex(where: { id in
            storage.waterEntries[id]?.localDate == localDate
        }) else {
            return nil
        }
        let targetID = storage.waterOrder.remove(at: orderIndex)
        let removed = storage.waterEntries.removeValue(forKey: targetID)
        try write(&storage)
        return removed
    }

    func deleteWaterEntry(id: UUID) throws(TrainingFailure) {
        var storage = try read()
        guard storage.waterEntries.removeValue(forKey: id) != nil else { return }
        storage.waterOrder.removeAll { $0 == id }
        try write(&storage)
    }

    /// 汇总当日实际确认的饮食与饮水（计划排餐绝不计入，保持旧版兼容签名）。
    func dailySummary(for localDate: String) throws(TrainingFailure) -> DailyNutritionSummary {
        let storage = try read()
        let meals = storage.foodEntries.values.filter { $0.localDate == localDate }
        let waters = storage.waterEntries.values.filter { $0.localDate == localDate }

        var kcal = 0.0
        var protein = 0.0
        var carbs = 0.0
        var fat = 0.0
        for meal in meals where meal.optionalBaseMacros.kcal != nil {
            let eff = meal.effectiveMacros
            kcal += eff.kcal
            protein += eff.proteinGrams
            carbs += eff.carbsGrams
            fat += eff.fatGrams
        }
        let totalWater = waters.reduce(0) { $0 + $1.milliliters }

        return DailyNutritionSummary(
            localDate: localDate,
            totalKcal: kcal,
            totalProteinGrams: protein,
            totalCarbsGrams: carbs,
            totalFatGrams: fat,
            totalWaterMilliliters: totalWater,
            confirmedMealCount: meals.count
        )
    }

    /// v3 严格缺测口径汇总：有餐食但全部未填热量时返回 `nil`（显示横线），部分缺失时标记 `hasIncompleteMacros = true`。
    func optionalDailySummary(for localDate: String) throws(TrainingFailure) -> OptionalDailyNutritionSummary {
        let storage = try read()
        let meals = storage.foodEntries.values.filter { $0.localDate == localDate }
        let waters = storage.waterEntries.values.filter { $0.localDate == localDate }
        let totalWater = waters.reduce(0) { $0 + $1.milliliters }

        let incomplete = meals.contains { $0.optionalBaseMacros.kcal == nil }
        let measured = meals.filter { $0.optionalBaseMacros.kcal != nil }.map(\.effectiveOptionalMacros)

        func sumOptional(_ keyPath: KeyPath<OptionalNutritionMacros, Double?>) -> Double? {
            if meals.isEmpty { return 0 }
            if measured.isEmpty { return nil }
            let vals = measured.compactMap { $0[keyPath: keyPath] }
            guard vals.count == measured.count else { return nil }
            return (vals.reduce(0, +) * 10.0).rounded() / 10.0
        }

        return OptionalDailyNutritionSummary(
            localDate: localDate,
            totalKcal: sumOptional(\.kcal),
            totalProteinGrams: sumOptional(\.proteinGrams),
            totalCarbsGrams: sumOptional(\.carbsGrams),
            totalFatGrams: sumOptional(\.fatGrams),
            hasIncompleteMacros: incomplete,
            totalWaterMilliliters: totalWater,
            confirmedMealCount: meals.count,
            dailyCalorieGoal: storage.dailyCalorieGoal
        )
    }

    // MARK: - 计划排餐、单步撤销与采购单勾选（硬校验过敏原，与实际摄入严格隔离）

    func plannedMeals() throws(TrainingFailure) -> [PlannedMealSlot] {
        try read().plannedMeals.values.sorted { lhs, rhs in
            if lhs.localDate != rhs.localDate { return lhs.localDate < rhs.localDate }
            return lhs.slot.rawValue < rhs.slot.rawValue
        }
    }

    func schedulePlannedMeal(
        localDate: String,
        slot: TrainingCore.MealSlot,
        recipeID: String,
        servings: Double = 1.0
    ) throws(TrainingFailure) -> PlannedMealSlot {
        guard servings.isFinite, servings >= 0.5, servings <= Self.maxPlannedServings,
              let recipe = RecipeSeedCatalog.recipe(for: recipeID) else {
            throw .invalidInput
        }
        var storage = try read()
        // 加入计划前再次硬校验过敏原与纯素偏好
        guard recipe.allergens.isDisjoint(with: storage.preferences.excludedAllergens) else {
            throw .invalidInput
        }
        if storage.preferences.isVeganOnly && !recipe.isVegan {
            throw .invalidInput
        }

        storage.previousPlannedMeals = storage.plannedMeals
        let item = PlannedMealSlot(id: UUID(), localDate: localDate, slot: slot, recipeID: recipeID, servings: servings)
        storage.plannedMeals[item.id] = item
        storage.checkedShoppingKeys.removeAll()
        try write(&storage)
        return item
    }

    /// 整张排餐卡与去重标记一次写入。后续撤销不会使旧卡重新生效。
    func scheduleAgentMeals(_ drafts: [AgentMealSwapDraft], cardID: UUID) throws(TrainingFailure) -> [PlannedMealSlot] {
        guard (1...21).contains(drafts.count) else { throw .invalidInput }
        var storage = try read()
        guard storage.appliedMealCards.insert(cardID).inserted else { throw .staleRevision }
        storage.previousPlannedMeals = storage.plannedMeals
        var items = [PlannedMealSlot]()
        for draft in drafts {
            guard CalendarDayPlan.isValidLocalDateKey(draft.localDate),
                  draft.servings.isFinite, (0.5...Self.maxPlannedServings).contains(draft.servings),
                  let recipe = RecipeSeedCatalog.recipe(for: draft.recipeID),
                  recipe.allergens.isDisjoint(with: storage.preferences.excludedAllergens),
                  !storage.preferences.isVeganOnly || recipe.isVegan else { throw .invalidInput }
            let item = PlannedMealSlot(id: UUID(), localDate: draft.localDate, slot: draft.slot,
                                       recipeID: draft.recipeID, servings: draft.servings)
            storage.plannedMeals[item.id] = item
            items.append(item)
        }
        storage.checkedShoppingKeys.removeAll()
        try write(&storage)
        return items
    }

    func removePlannedMeal(id: UUID) throws(TrainingFailure) {
        var storage = try read()
        let before = storage.plannedMeals
        guard storage.plannedMeals.removeValue(forKey: id) != nil else { return }
        storage.previousPlannedMeals = before
        storage.checkedShoppingKeys.removeAll()
        try write(&storage)
    }

    func canUndoPlanChange() throws(TrainingFailure) -> Bool {
        try read().previousPlannedMeals != nil
    }

    /// 撤销上一步排餐新增或移除（对齐 v3 `undoSchedule()`）。
    @discardableResult
    func undoLastPlanChange() throws(TrainingFailure) -> Bool {
        var storage = try read()
        guard let previous = storage.previousPlannedMeals else { return false }
        storage.plannedMeals = previous
        storage.previousPlannedMeals = nil
        storage.checkedShoppingKeys.removeAll()
        try write(&storage)
        return true
    }

    /// 按日期范围合并计划排餐的采购单（同食材 + 同单位 + 同生熟口径才合并；自动略过与最新排除项冲突的排餐）。
    func shoppingList(forDates dates: Set<String>) throws(TrainingFailure) -> [ShoppingListItem] {
        let storage = try read()
        let planned = storage.plannedMeals.values.filter { dates.contains($0.localDate) }
        let pairs: [(recipe: RecipeDefinition, servings: Double)] = planned.compactMap { slot in
            guard let recipe = RecipeSeedCatalog.recipe(for: slot.recipeID) else { return nil }
            guard recipe.allergens.isDisjoint(with: storage.preferences.excludedAllergens) else { return nil }
            if storage.preferences.isVeganOnly && !recipe.isVegan { return nil }
            return (recipe, slot.servings)
        }
        return NutritionEngine.mergeShoppingList(plannedMeals: pairs)
    }

    func checkedShoppingKeys() throws(TrainingFailure) -> Set<String> {
        try read().checkedShoppingKeys
    }

    func setShoppingItemChecked(_ key: String, checked: Bool) throws(TrainingFailure) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .invalidInput }
        var storage = try read()
        if checked {
            storage.checkedShoppingKeys.insert(trimmed)
        } else {
            storage.checkedShoppingKeys.remove(trimmed)
        }
        try write(&storage)
    }

    func clearCheckedShoppingItems() throws(TrainingFailure) {
        var storage = try read()
        guard !storage.checkedShoppingKeys.isEmpty else { return }
        storage.checkedShoppingKeys.removeAll()
        try write(&storage)
    }

    // MARK: - Internal Helpers

    private func upsertFoodEntry(
        id: UUID,
        localDate: String,
        slot: TrainingCore.MealSlot,
        title: String,
        recipeID: String?,
        optionalBaseMacros: OptionalNutritionMacros,
        servingsMultiplier: Double,
        grams: Int?,
        baseWeightGrams: Int?,
        photoDataList: [Data]?,
        expectedRevision: Int
    ) throws(TrainingFailure) -> FoodEntryRecord {
        var storage = try read()
        if storage.deletedFoodEntries[id] != nil {
            throw .staleRevision
        }
        if let existing = storage.foodEntries[id] {
            let sameCore = existing.localDate == localDate &&
                existing.slot == slot &&
                existing.title == title &&
                existing.recipeID == recipeID &&
                existing.optionalBaseMacros == optionalBaseMacros &&
                existing.servingsMultiplier == servingsMultiplier &&
                existing.grams == grams &&
                existing.baseWeightGrams == baseWeightGrams &&
                photoDataList == nil
            if expectedRevision == existing.revision - 1 && sameCore {
                return existing
            }
            guard expectedRevision == existing.revision else {
                throw .staleRevision
            }
            let nextRevision = existing.revision + 1
            let savedPhotos: [String]
            if let photoDataList {
                savedPhotos = try writePhotoFiles(photoDataList, entryID: id, revision: nextRevision)
            } else {
                savedPhotos = existing.photoFileNames
            }
            let updated = FoodEntryRecord(
                id: id,
                localDate: localDate,
                slot: slot,
                title: title,
                recipeID: recipeID,
                optionalBaseMacros: optionalBaseMacros,
                servingsMultiplier: servingsMultiplier,
                grams: grams,
                baseWeightGrams: baseWeightGrams,
                photoFileNames: savedPhotos,
                revision: nextRevision
            )
            storage.foodEntries[id] = updated
            try write(&storage)
            if photoDataList != nil {
                let removed = existing.photoFileNames.filter { !savedPhotos.contains($0) }
                cleanupPhotoFiles(removed)
            }
            return updated
        }

        guard expectedRevision == 0 else { throw .staleRevision }
        let savedPhotos: [String]
        if let photoDataList, !photoDataList.isEmpty {
            savedPhotos = try writePhotoFiles(photoDataList, entryID: id, revision: 1)
        } else {
            savedPhotos = []
        }
        let created = FoodEntryRecord(
            id: id,
            localDate: localDate,
            slot: slot,
            title: title,
            recipeID: recipeID,
            optionalBaseMacros: optionalBaseMacros,
            servingsMultiplier: servingsMultiplier,
            grams: grams,
            baseWeightGrams: baseWeightGrams,
            photoFileNames: savedPhotos,
            revision: 1
        )
        storage.foodEntries[id] = created
        try write(&storage)
        return created
    }

    private func writePhotoFiles(
        _ dataList: [Data],
        entryID: UUID,
        revision: Int
    ) throws(TrainingFailure) -> [String] {
        guard !dataList.isEmpty else { return [] }
        do {
            var dir = photosFolder
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            try dir.setResourceValues(dirValues)

            var names: [String] = []
            names.reserveCapacity(dataList.count)
            for (index, bytes) in dataList.enumerated() {
                let name = "\(entryID.uuidString)-r\(revision)-\(index).jpg"
                var fileURL = photosFolder.appending(path: name)
                try bytes.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
                var fileValues = URLResourceValues()
                fileValues.isExcludedFromBackup = true
                try fileURL.setResourceValues(fileValues)
                names.append(name)
            }
            return names
        } catch {
            throw .saveFailed
        }
    }

    private func cleanupPhotoFiles(_ names: [String]) {
        for name in names {
            let url = photosFolder.appending(path: name)
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Atomic Protected Storage

    private func read() throws(TrainingFailure) -> Storage {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return Storage()
        } catch {
            throw .unavailable
        }

        guard let value = try? JSONDecoder().decode(Storage.self, from: data),
              value.schema == Self.currentSchema,
              value.minWriterSchema <= Self.currentSchema,
              value.generation >= 0,
              value.dailyCalorieGoal.map({ (1...99_999).contains($0) }) ?? true,
              value.hydrationPlan?.isValid ?? true else {
            throw .damagedStore
        }
        return value
    }

    private func write(_ storage: inout Storage) throws(TrainingFailure) {
        do {
            var directory = folder
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            try directory.setResourceValues(dirValues)

            storage.generation += 1
            let data = try JSONEncoder().encode(storage)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])

            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var target = file
            try target.setResourceValues(fileValues)
        } catch {
            throw .saveFailed
        }
    }
}
