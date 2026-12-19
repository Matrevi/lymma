import Foundation
import TrainingCore

/// 已确认的实际餐食摄入（与计划排餐严格分开，不保存识图原图）。
struct FoodEntryRecord: Identifiable, Sendable, Codable, Equatable {
    let id: UUID
    let localDate: String // YYYY-MM-DD
    let slot: MealSlot
    let title: String
    let recipeID: String?
    let baseMacros: NutritionMacros
    let servingsMultiplier: Double
    let revision: Int

    var effectiveMacros: NutritionMacros {
        baseMacros.scaled(by: servingsMultiplier)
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
    let slot: MealSlot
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

/// 本机受保护原子存储：管理实际餐食、饮水、饮食排除偏好与计划排餐/采购清单。
actor LocalNutritionStore {
    private static let currentSchema = 1

    private struct Storage: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var preferences: DietaryPreferences
        var foodEntries: [UUID: FoodEntryRecord]
        var deletedFoodEntries: [UUID: Int]
        var waterEntries: [UUID: WaterEntryRecord]
        var plannedMeals: [UUID: PlannedMealSlot]

        init(
            schema: Int = LocalNutritionStore.currentSchema,
            minWriterSchema: Int = LocalNutritionStore.currentSchema,
            generation: Int64 = 0,
            preferences: DietaryPreferences = DietaryPreferences(),
            foodEntries: [UUID: FoodEntryRecord] = [:],
            deletedFoodEntries: [UUID: Int] = [:],
            waterEntries: [UUID: WaterEntryRecord] = [:],
            plannedMeals: [UUID: PlannedMealSlot] = [:]
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.preferences = preferences
            self.foodEntries = foodEntries
            self.deletedFoodEntries = deletedFoodEntries
            self.waterEntries = waterEntries
            self.plannedMeals = plannedMeals
        }
    }

    private let folder: URL
    private var file: URL { folder.appending(path: "nutrition.json") }

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Nutrition")) {
        self.folder = folder
    }

    // MARK: - 饮食排除偏好（修改偏好不改写历史摄入）

    func preferences() throws(TrainingFailure) -> DietaryPreferences {
        try read().preferences
    }

    func updatePreferences(_ preferences: DietaryPreferences) throws(TrainingFailure) {
        var storage = try read()
        storage.preferences = preferences
        try write(&storage)
    }

    // MARK: - 实际摄入（仅确认记录进入当日汇总）

    func confirmFoodEntry(
        id: UUID = UUID(),
        localDate: String,
        slot: MealSlot,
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

        var storage = try read()
        if storage.deletedFoodEntries[id] != nil {
            throw .staleRevision
        }
        if let existing = storage.foodEntries[id] {
            let same = existing.localDate == localDate &&
                existing.slot == slot &&
                existing.title == trimmed &&
                existing.recipeID == recipeID &&
                existing.baseMacros == baseMacros &&
                existing.servingsMultiplier == servingsMultiplier
            if expectedRevision == existing.revision - 1 && same {
                return existing
            }
            guard expectedRevision == existing.revision else {
                throw .staleRevision
            }
            let updated = FoodEntryRecord(
                id: id,
                localDate: localDate,
                slot: slot,
                title: trimmed,
                recipeID: recipeID,
                baseMacros: baseMacros,
                servingsMultiplier: servingsMultiplier,
                revision: existing.revision + 1
            )
            storage.foodEntries[id] = updated
            try write(&storage)
            return updated
        }

        guard expectedRevision == 0 else { throw .staleRevision }
        let created = FoodEntryRecord(
            id: id,
            localDate: localDate,
            slot: slot,
            title: trimmed,
            recipeID: recipeID,
            baseMacros: baseMacros,
            servingsMultiplier: servingsMultiplier,
            revision: 1
        )
        storage.foodEntries[id] = created
        try write(&storage)
        return created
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
    }

    func logWater(localDate: String, milliliters: Int, recordedAt: Date = .now) throws(TrainingFailure) -> WaterEntryRecord {
        guard milliliters > 0, milliliters <= 5_000 else { throw .invalidInput }
        var storage = try read()
        let entry = WaterEntryRecord(id: UUID(), localDate: localDate, milliliters: milliliters, recordedAt: recordedAt)
        storage.waterEntries[entry.id] = entry
        try write(&storage)
        return entry
    }

    /// 汇总当日实际确认的饮食与饮水（计划排餐绝不计入）。
    func dailySummary(for localDate: String) throws(TrainingFailure) -> DailyNutritionSummary {
        let storage = try read()
        let meals = storage.foodEntries.values.filter { $0.localDate == localDate }
        let waters = storage.waterEntries.values.filter { $0.localDate == localDate }

        var kcal = 0.0
        var protein = 0.0
        var carbs = 0.0
        var fat = 0.0
        for meal in meals {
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

    // MARK: - 计划排餐与采购单（硬校验过敏原，且与实际摄入严格隔离）

    func schedulePlannedMeal(
        localDate: String,
        slot: MealSlot,
        recipeID: String,
        servings: Double = 1.0
    ) throws(TrainingFailure) -> PlannedMealSlot {
        guard servings.isFinite, servings >= 0.5, servings <= 4.0,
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

        let item = PlannedMealSlot(id: UUID(), localDate: localDate, slot: slot, recipeID: recipeID, servings: servings)
        storage.plannedMeals[item.id] = item
        try write(&storage)
        return item
    }

    func removePlannedMeal(id: UUID) throws(TrainingFailure) {
        var storage = try read()
        guard storage.plannedMeals.removeValue(forKey: id) != nil else { return }
        try write(&storage)
    }

    /// 按日期范围合并计划排餐的采购单（同食材 + 同单位 + 同生熟口径才合并）。
    func shoppingList(forDates dates: Set<String>) throws(TrainingFailure) -> [ShoppingListItem] {
        let storage = try read()
        let planned = storage.plannedMeals.values.filter { dates.contains($0.localDate) }
        let pairs: [(recipe: RecipeDefinition, servings: Double)] = planned.compactMap { slot in
            guard let recipe = RecipeSeedCatalog.recipe(for: slot.recipeID) else { return nil }
            return (recipe, slot.servings)
        }
        return NutritionEngine.mergeShoppingList(plannedMeals: pairs)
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
              value.generation >= 0 else {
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
