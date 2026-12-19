import Foundation
import TrainingCore

enum MealSlot: String, Codable, CaseIterable {
    case breakfast = "bf", lunch = "lu", snack = "ar", dinner = "dn", late = "ls"

    var label: String {
        switch self {
        case .breakfast: "早餐"
        case .lunch: "午餐"
        case .snack: "加餐"
        case .dinner: "晚餐"
        case .late: "夜宵"
        }
    }

    var coreSlot: TrainingCore.MealSlot {
        switch self {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .snack: .afternoonRefuel
        case .dinner: .dinner
        case .late: .lateLightSnack
        }
    }

    init(coreSlot: TrainingCore.MealSlot) {
        switch coreSlot {
        case .breakfast: self = .breakfast
        case .lunch: self = .lunch
        case .afternoonRefuel: self = .snack
        case .dinner: self = .dinner
        case .lateLightSnack: self = .late
        }
    }

    static func at(minutes: Int) -> Self {
        switch minutes {
        case 360..<630: .breakfast
        case 630..<870: .lunch
        case 870..<1050: .snack
        case 1050..<1260: .dinner
        default: .late
        }
    }

    static var current: Self {
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return at(minutes: (now.hour ?? 0) * 60 + (now.minute ?? 0))
    }
}

enum FoodLimit: String, Decodable, CaseIterable {
    case soy, dairy, nuts, seafood = "shellfish", gluten, egg, meat = "pork_beef"

    var label: String {
        switch self {
        case .soy: "大豆"
        case .dairy: "乳制品"
        case .nuts: "坚果"
        case .seafood: "海鲜"
        case .gluten: "麸质"
        case .egg: "蛋"
        case .meat: "猪牛肉"
        }
    }

    var coreAllergen: FoodAllergen {
        switch self {
        case .soy: .soy
        case .dairy: .dairy
        case .nuts: .nuts
        case .seafood: .shellfish
        case .gluten: .gluten
        case .egg: .egg
        case .meat: .porkBeef
        }
    }

    init(coreAllergen: FoodAllergen) {
        switch coreAllergen {
        case .soy: self = .soy
        case .dairy: self = .dairy
        case .nuts: self = .nuts
        case .shellfish: self = .seafood
        case .gluten: self = .gluten
        case .egg: self = .egg
        case .porkBeef: self = .meat
        }
    }
}

struct Nutrients: Decodable {
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?

    func scaled(by factor: Double) -> Self {
        Self(kcal: kcal.map { $0 * factor }, protein: protein.map { $0 * factor },
             carbs: carbs.map { $0 * factor }, fat: fat.map { $0 * factor })
    }

    static func sum(_ amounts: [Self]) -> Self {
        func sum(_ key: KeyPath<Self, Double?>) -> Double? {
            let values = amounts.compactMap { $0[keyPath: key] }
            guard values.count == amounts.count else { return nil }
            return (values.reduce(0, +) * 10).rounded() / 10
        }
        return Self(kcal: sum(\.kcal), protein: sum(\.protein), carbs: sum(\.carbs), fat: sum(\.fat))
    }

    var energy: String { kcal.map { String(Int($0.rounded())) } ?? "—" }

    static func grams(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(1))) + " g" } ?? "—"
    }
}

struct Ingredient: Decodable, Identifiable {
    let name: String
    var grams: Int
    let cooked: Bool
    var id: String { name + (cooked ? ".cooked" : ".raw") }
    var basis: String { cooked ? "熟重" : "生重" }
}

struct Dish: Decodable, Identifiable {
    let id: String
    let name: String
    let slot: MealSlot
    let minutes: Int
    let tools: String
    let allergens: [FoodLimit]
    let vegan: Bool
    let photo: Int
    let base: Nutrients
    let ingredients: [Ingredient]
    let directions: String

    var grams: Int { ingredients.reduce(0) { $0 + $1.grams } }

    var warning: String {
        let items = allergens.map { limit in
            if limit == .seafood && name.contains("鱼") { return "鱼类" }
            return limit.label
        }
        return items.isEmpty ? "请核对配料" : "含" + items.joined(separator: "、")
    }

    static let catalog: [Self] = {
        guard let url = Bundle.main.url(forResource: "recipes_v1", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let recipes = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return recipes
    }()

    /// 按标准菜谱 ID 解析前端 `Dish`（优先匹配 Bundle `recipes_v1.json`，无 Bundle 环境下回退至 `RecipeSeedCatalog`）。
    static func resolve(recipeID: String) -> Self? {
        if let found = catalog.first(where: { $0.id == recipeID }) {
            return found
        }
        guard let seed = RecipeSeedCatalog.recipe(for: recipeID) else { return nil }
        let idx = RecipeSeedCatalog.all.firstIndex(where: { $0.id == recipeID }) ?? 0
        return Dish(
            id: seed.id,
            name: seed.nameZH,
            slot: MealSlot(coreSlot: seed.slot),
            minutes: seed.prepMinutes,
            tools: seed.cookingTools,
            allergens: seed.allergens.map(FoodLimit.init(coreAllergen:)),
            vegan: seed.isVegan,
            photo: idx,
            base: Nutrients(
                kcal: seed.macros.kcal,
                protein: seed.macros.proteinGrams,
                carbs: seed.macros.carbsGrams,
                fat: seed.macros.fatGrams
            ),
            ingredients: seed.ingredients.map {
                Ingredient(name: $0.name, grams: Int($0.grams.rounded()), cooked: $0.state == .cooked)
            },
            directions: seed.directions
        )
    }
}

struct FoodFilters {
    var excluded: Set<FoodLimit> = []
    var veganOnly = false
    var avoiding = ""
    var minutes = 0
    var tools = ""

    var dietaryPreferences: DietaryPreferences {
        let custom = Set(
            avoiding.split { "，,、 \n".contains($0) }.map(String.init).filter { !$0.isEmpty }
        )
        return DietaryPreferences(
            excludedAllergens: Set(excluded.map(\.coreAllergen)),
            isVeganOnly: veganOnly,
            customExcludedIngredients: custom,
            maxPrepMinutes: minutes > 0 ? minutes : nil,
            preferredTools: tools.isEmpty ? nil : tools
        )
    }

    mutating func apply(_ prefs: DietaryPreferences) {
        excluded = Set(prefs.excludedAllergens.map(FoodLimit.init(coreAllergen:)))
        veganOnly = prefs.isVeganOnly
        if !prefs.customExcludedIngredients.isEmpty {
            avoiding = prefs.customExcludedIngredients.sorted().joined(separator: "、")
        }
        minutes = prefs.maxPrepMinutes ?? 0
        tools = prefs.preferredTools ?? ""
    }

    func allows(_ dish: Dish) -> Bool {
        let words = avoiding.split { "，,、 \n".contains($0) }
        return excluded.isDisjoint(with: dish.allergens) && (!veganOnly || dish.vegan)
            && !words.contains { word in
                dish.name.contains(word) || dish.ingredients.contains { $0.name.contains(word) }
            }
    }
}

struct MealAttachment: Identifiable {
    static let limit = 4
    let id = UUID()
    let data: Data
}

struct MealEntry: Identifiable {
    let id: UUID
    var recordedAt = Date.now
    var slot: MealSlot
    var dish: Dish?
    var name = ""
    var photos: [MealAttachment] = []
    var grams = 100
    var base = Nutrients()

    init(id: UUID = UUID(), slot: MealSlot) {
        self.id = id
        self.slot = slot
    }

    init(_ recipe: Dish) {
        id = UUID()
        slot = recipe.slot
        dish = recipe
        name = recipe.name
        grams = recipe.grams
        base = recipe.base
    }

    init(record: FoodEntryRecord, date: Date = .now) {
        id = record.id
        recordedAt = date
        slot = MealSlot(coreSlot: record.slot)
        dish = record.recipeID.flatMap(Dish.resolve(recipeID:))
        name = record.title
        grams = record.grams ?? dish?.grams ?? 100
        base = Nutrients(
            kcal: record.optionalBaseMacros.kcal,
            protein: record.optionalBaseMacros.proteinGrams,
            carbs: record.optionalBaseMacros.carbsGrams,
            fat: record.optionalBaseMacros.fatGrams
        )
    }

    var baseWeight: Int { dish?.grams ?? 100 }
    var ratio: Double { Double(grams) / Double(baseWeight) }
    var amount: Nutrients { base.scaled(by: ratio) }
    var title: String {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? (dish?.name ?? "餐食照片") : text
    }
    var valid: Bool {
        guard dish != nil || !photos.isEmpty || !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              photos.count <= MealAttachment.limit, (1...10000).contains(grams) else { return false }
        let values = [base.kcal, base.protein, base.carbs, base.fat].compactMap { $0 }
        if values.isEmpty { return dish == nil }
        return base.kcal != nil && values.allSatisfy { (0...10000).contains($0) }
    }
}

struct ScheduledDish: Identifiable {
    let dish: Dish
    var day: Int
    var servings: Int
    var slot: MealSlot
    var id: String { "\(day).\(slot.rawValue)" }

    init(dish: Dish, day: Int, servings: Int) {
        self.dish = dish
        self.day = day
        self.servings = servings
        slot = dish.slot
    }

    init(dish: Dish, day: Int, servings: Int, slot: MealSlot) {
        self.dish = dish
        self.day = day
        self.servings = servings
        self.slot = slot
    }
}

/// 本次前端体验的独立数据。只有已确认的记录参与摄入计算。
struct MealDiary {
    var goal: Int?
    var filters = FoodFilters()
    var selectedSlot: MealSlot = .dinner
    private(set) var entries: [MealEntry] = []
    var records: [MealEntry] { entries.filter { SportDates.calendar.isDateInToday($0.recordedAt) } }
    private(set) var hydration = HydrationLog()
    private let previewContent: Bool

    var recommendation: Dish? {
        if let ai = aiDailyMealRecommendations.first(where: { $0.slot == selectedSlot })?.dish {
            return ai
        }
        return previewContent ? choices(for: selectedSlot).first : nil
    }
    private(set) var aiDailyMealRecommendations: [ScheduledDish] = []

    var aiMealsTotalNutrients: Nutrients {
        let amounts = aiDailyMealRecommendations.map { $0.dish.base.scaled(by: Double($0.servings)) }
        return amounts.isEmpty ? Nutrients() : Nutrients.sum(amounts)
    }

    init(previewContent: Bool = false) {
        self.previewContent = previewContent
        if previewContent {
            goal = 2000
            entries = Dish.catalog.filter { $0.photo == 0 || $0.photo == 5 }.map { dish in
                var meal = MealEntry(dish)
                meal.recordedAt = SportDates.calendar.date(bySettingHour: dish.photo == 0 ? 8 : 12,
                                                           minute: 15, second: 0, of: .now) ?? .now
                return meal
            }
            hydration = HydrationLog(sampleDay: .now)
        }
    }
    private(set) var plans: [ScheduledDish] = []
    private var previous: [ScheduledDish]?
    var checked: Set<Ingredient.ID> = []

    var water: Int { hydration.amount(on: .now) }
    var total: Nutrients { Self.intake(records) }

    static func intake(_ entries: [MealEntry]) -> Nutrients {
        let values = entries.compactMap { $0.base.kcal == nil ? nil : $0.amount }
        return values.isEmpty && !entries.isEmpty ? Nutrients() : Nutrients.sum(values)
    }
    var canUndoPlan: Bool { previous != nil }

    func choices(for slot: MealSlot? = nil) -> [Dish] {
        Dish.catalog.filter { dish in
            (slot == nil || dish.slot == slot) && filters.allows(dish)
                && (filters.minutes == 0 || dish.minutes <= filters.minutes)
                && (filters.tools.isEmpty || dish.tools == filters.tools)
        }
    }

    mutating func drink(_ ml: Int, at time: Date = .now) { hydration.add(ml, at: time) }
    mutating func undoDrink() { hydration.undo(on: .now) }

    mutating func save(_ entry: MealEntry) {
        guard entry.valid else { return }
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
        else { entries.append(entry) }
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    /// 将 `LocalNutritionStore` 当日已确认记餐合并进 `MealDiary.entries`（重启恢复不丢记录）。
    mutating func merge(foodEntries: [FoodEntryRecord], today: Date = .now) {
        let calendar = SportDates.calendar
        for record in foodEntries {
            if entries.contains(where: { $0.id == record.id }) { continue }
            let day = Self.parseLocalDate(record.localDate, calendar: calendar) ?? today
            entries.append(MealEntry(record: record, date: day))
        }
    }

    func scheduled(on date: Date, today: Date) -> [ScheduledDish] {
        let calendar = SportDates.calendar
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: today),
                                             to: calendar.startOfDay(for: date)).day
        return plans.filter { $0.day == offset }
    }

    mutating func schedule(_ plan: ScheduledDish) {
        guard (0..<7).contains(plan.day), PhonePreferences.portionRange.contains(plan.servings),
              filters.allows(plan.dish) else { return }
        previous = plans
        plans.removeAll { $0.id == plan.id }
        plans.append(plan)
        checked.removeAll()
    }

    mutating func unschedule(_ id: ScheduledDish.ID) {
        previous = plans
        plans.removeAll { $0.id == id }
        checked.removeAll()
    }

    mutating func undoSchedule() {
        guard let previous else { return }
        plans = previous
        self.previous = nil
        checked.removeAll()
    }

    /// 将 `LocalNutritionStore` 的计划排餐合并至未来 7 天排餐视图，供「一周排餐」与「健康日历」即时刷新。
    mutating func merge(plannedMeals: [PlannedMealSlot], today: Date = .now, replaceWindow: Bool = false) {
        let calendar = SportDates.calendar
        let startToday = calendar.startOfDay(for: today)
        var nextPlans = replaceWindow ? [] : plans

        for item in plannedMeals {
            guard let date = Self.parseLocalDate(item.localDate, calendar: calendar) else { continue }
            let offset = calendar.dateComponents([.day], from: startToday, to: calendar.startOfDay(for: date)).day ?? -1
            guard (0..<7).contains(offset),
                  let dish = Dish.resolve(recipeID: item.recipeID),
                  filters.allows(dish) else { continue }
            let uiSlot = MealSlot(coreSlot: item.slot)
            let clampedServings = max(
                PhonePreferences.portionRange.lowerBound,
                min(PhonePreferences.portionRange.upperBound, Int(item.servings.rounded()))
            )
            let scheduled = ScheduledDish(dish: dish, day: offset, servings: clampedServings, slot: uiSlot)
            nextPlans.removeAll { $0.id == scheduled.id }
            nextPlans.append(scheduled)
        }
        plans = nextPlans
        checked.removeAll()
        refreshAIRecommendationsFromPlans()
    }

    /// 在首页与墨驰对话生成健康餐推荐时，按本机过敏原过滤后即时生成「饮食摄入」页早/中/晚餐推荐（含热量与营养成分）。
    mutating func setAIRecommendedMeals(from drafts: [AgentMealSwapDraft]) {
        let slotOrder: [MealSlot] = [.breakfast, .lunch, .dinner, .snack, .late]
        var bySlot: [MealSlot: ScheduledDish] = [:]
        for draft in drafts {
            guard let dish = Dish.resolve(recipeID: draft.recipeID),
                  filters.allows(dish) else { continue }
            let uiSlot = MealSlot(coreSlot: draft.slot)
            let servings = max(
                PhonePreferences.portionRange.lowerBound,
                min(PhonePreferences.portionRange.upperBound, Int(draft.servings.rounded()))
            )
            if bySlot[uiSlot] == nil {
                bySlot[uiSlot] = ScheduledDish(dish: dish, day: 0, servings: servings, slot: uiSlot)
            }
        }
        let ordered = slotOrder.compactMap { bySlot[$0] }
        if !ordered.isEmpty {
            aiDailyMealRecommendations = ordered
        }
    }

    private mutating func refreshAIRecommendationsFromPlans() {
        let slotOrder: [MealSlot] = [.breakfast, .lunch, .dinner, .snack, .late]
        let dayZero = plans.filter { $0.day == 0 && filters.allows($0.dish) }
        let source = dayZero.isEmpty ? plans.filter { filters.allows($0.dish) } : dayZero
        var bySlot: [MealSlot: ScheduledDish] = [:]
        for item in source where bySlot[item.slot] == nil {
            bySlot[item.slot] = item
        }
        let ordered = slotOrder.compactMap { bySlot[$0] }
        if !ordered.isEmpty {
            aiDailyMealRecommendations = ordered
        }
    }

    private static func parseLocalDate(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    var shopping: [Ingredient] {
        var combined: [Ingredient.ID: Ingredient] = [:]
        for plan in plans where filters.allows(plan.dish) {
            for var item in plan.dish.ingredients {
                item.grams = item.grams * plan.servings + (combined[item.id]?.grams ?? 0)
                combined[item.id] = item
            }
        }
        return combined.values.sorted { $0.id < $1.id }
    }
}
