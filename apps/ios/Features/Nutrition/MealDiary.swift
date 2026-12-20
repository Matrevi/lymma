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
    var fileName: String?
}

struct MealEntry: Identifiable {
    let id: UUID
    var recordedAt = Date.now
    var slot: MealSlot
    var dish: Dish?
    var name = ""
    var photos: [MealAttachment] = []
    var unloadedPhotoNames: [String] = []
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
        unloadedPhotoNames = record.photoFileNames
        let unit = dish?.grams ?? 100
        grams = record.grams ?? unit
        // 旧版记录按份数，手填记录的基准克重也可能不同。转换到编辑页使用的单位。
        let factor = record.effectiveScaleFactor * Double(unit) / Double(max(1, grams))
        let values = record.optionalBaseMacros.scaled(by: factor)
        base = Nutrients(kcal: values.kcal, protein: values.proteinGrams,
                         carbs: values.carbsGrams, fat: values.fatGrams)
    }

    var baseWeight: Int { dish?.grams ?? 100 }
    var ratio: Double { Double(grams) / Double(baseWeight) }
    var amount: Nutrients { base.scaled(by: ratio) }
    var retainedPhotoNames: [String]? {
        if photos.isEmpty { return unloadedPhotoNames.isEmpty ? nil : unloadedPhotoNames }
        let names = photos.compactMap(\.fileName)
        return names.count == photos.count ? names : nil
    }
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
    var historyAvailable = true
    var records: [MealEntry] { records(on: .now) }

    func records(on day: Date) -> [MealEntry] {
        let calendar = SportDates.calendar
        return entries.filter { calendar.isDate($0.recordedAt, inSameDayAs: day) }
    }
    private(set) var hydration = HydrationLog()
    private let previewContent: Bool
    private var proposedMeals: [AgentMealSwapDraft] = []
    private var planStart: Date?

    var recommendation: Dish? { recommendationOptions(on: .now).first }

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
    mutating func undoDrink(on date: Date = .now) { hydration.undo(on: date) }

    mutating func restoreWater(_ saved: [WaterEntryRecord]?) {
        hydration.restore(saved)
    }

    mutating func addWater(_ ml: Int, today: Date) {
        hydration.addToReading(ml, at: SportDates.calendar.isDateInToday(today) ? .now : today)
    }

    mutating func save(_ entry: MealEntry) {
        guard entry.valid else { return }
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
        else { entries.append(entry) }
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    mutating func didSavePhotos(_ record: FoodEntryRecord) {
        guard !record.photoFileNames.isEmpty, let index = entries.firstIndex(where: { $0.id == record.id }),
              entries[index].photos.count == record.photoFileNames.count else { return }
        for (offset, name) in record.photoFileNames.enumerated() {
            entries[index].photos[offset].fileName = name
        }
    }

    /// 只替换读取成功的日期范围，尚未保存的修改和删除由本机会话保留。
    mutating func merge(foodEntries: [FoodEntryRecord], replacing dates: Set<String>, preserving pending: Set<UUID>) {
        let calendar = SportDates.calendar
        var incoming = Dictionary(foodEntries.map { ($0.id, $0) }, uniquingKeysWith: {
            $0.revision > $1.revision ? $0 : $1
        })
        entries = entries.compactMap { old in
            guard !pending.contains(old.id) else { return old }
            guard let record = incoming.removeValue(forKey: old.id) else {
                return dates.contains(SportDates.key(old.recordedAt)) ? nil : old
            }
            guard let day = Self.parseLocalDate(record.localDate, calendar: calendar) else { return old }
            let time = calendar.isDate(old.recordedAt, inSameDayAs: day) ? old.recordedAt : day
            var refreshed = MealEntry(record: record, date: time)
            if !old.photos.isEmpty, old.retainedPhotoNames == record.photoFileNames {
                refreshed.photos = old.photos
                refreshed.unloadedPhotoNames = []
            }
            return refreshed
        }
        for row in foodEntries where !pending.contains(row.id) {
            guard let record = incoming.removeValue(forKey: row.id),
                  let day = Self.parseLocalDate(record.localDate, calendar: calendar) else { continue }
            entries.append(MealEntry(record: record, date: day))
        }
    }

    func scheduled(on date: Date, today: Date) -> [ScheduledDish] {
        let calendar = SportDates.calendar
        let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: today),
                                             to: calendar.startOfDay(for: date)).day
        return plans.filter { $0.day == offset }
    }

    private func plansStarting(on date: Date) -> [ScheduledDish] {
        let calendar = SportDates.calendar
        guard let planStart, let elapsed = calendar.dateComponents([.day], from: planStart,
            to: calendar.startOfDay(for: date)).day, elapsed != 0 else { return plans }
        return plans.compactMap { original in
            var item = original
            item.day -= elapsed
            return (0..<7).contains(item.day) ? item : nil
        }
    }

    mutating func schedule(_ plan: ScheduledDish, today: Date = .now) {
        guard (0..<7).contains(plan.day), PhonePreferences.portionRange.contains(plan.servings),
              filters.allows(plan.dish) else { return }
        plans = plansStarting(on: today)
        planStart = SportDates.calendar.startOfDay(for: today)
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
        var nextPlans = replaceWindow ? [] : plansStarting(on: startToday)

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
        planStart = startToday
        proposedMeals.removeAll { draft in
            plannedMeals.contains { $0.localDate == draft.localDate && $0.slot == draft.slot && $0.recipeID == draft.recipeID }
        }
    }

    mutating func setAIRecommendedMeals(from drafts: [AgentMealSwapDraft]) {
        proposedMeals = drafts
    }

    /// 每次按所选日期和当前筛选重算。明确排餐优先，未确认的墨驰推荐不写入计划。
    func dailyMealRecommendations(on today: Date) -> [ScheduledDish] {
        let key = SportDates.key(today)
        let scheduled = self.scheduled(on: today, today: planStart ?? today)
        let slotOrder: [MealSlot] = [.breakfast, .lunch, .dinner, .snack, .late]
        return slotOrder.compactMap { slot in
            if let plan = scheduled.first(where: { $0.slot == slot && permitsRecommendation($0.dish) }) {
                return plan
            }
            for draft in proposedMeals where draft.localDate == key && draft.slot == slot.coreSlot {
                guard let dish = Dish.resolve(recipeID: draft.recipeID), dish.slot == slot,
                      permitsRecommendation(dish), draft.servings.isFinite, (0.5...5).contains(draft.servings) else { continue }
                let range = PhonePreferences.portionRange
                let servings = max(range.lowerBound, min(range.upperBound, Int(draft.servings.rounded())))
                return ScheduledDish(dish: dish, day: 0, servings: servings)
            }
            return nil
        }
    }

    func recommendationOptions(on today: Date) -> [Dish] {
        let preferred = dailyMealRecommendations(on: today).first { $0.slot == selectedSlot }?.dish
        let candidates = NutritionEngine.recommendRecipes(slot: selectedSlot.coreSlot, preferences: filters.dietaryPreferences)
        var result = [Dish]()
        if let preferred { result.append(preferred) }
        for recipe in candidates where recipe.id != preferred?.id {
            if let dish = Dish.resolve(recipeID: recipe.id), dish.slot == selectedSlot, permitsRecommendation(dish) {
                result.append(dish)
            }
        }
        if selectedSlot == .dinner, !previewContent, preferred == nil, result.count > 1 {
            let day = SportDates.calendar.component(.day, from: today)
            let logged = IntakeHistory(endingAt: today, food: self).day(today).portions
            let names = Set(logged.filter { $0.slot == .dinner }.map(\.name))
            let start = (day + 1) % result.count
            let next = result.indices.map { (start + $0) % result.count }
                .first { !names.contains(result[$0].name) } ?? start
            result = Array(result[next...] + result[..<next])
        }
        return result
    }

    private func permitsRecommendation(_ dish: Dish) -> Bool {
        filters.allows(dish) && (filters.minutes == 0 || dish.minutes <= filters.minutes)
            && (filters.tools.isEmpty || dish.tools == filters.tools)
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
