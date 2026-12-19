import Foundation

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
}

struct FoodFilters {
    var excluded: Set<FoodLimit> = []
    var veganOnly = false
    var avoiding = ""
    var minutes = 0
    var tools = ""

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
    let id = UUID()
    var recordedAt = Date.now
    var slot: MealSlot
    var dish: Dish?
    var name = ""
    var photos: [MealAttachment] = []
    var grams = 100
    var base = Nutrients()

    init(slot: MealSlot) { self.slot = slot }

    init(_ recipe: Dish) {
        slot = recipe.slot
        dish = recipe
        name = recipe.name
        grams = recipe.grams
        base = recipe.base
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
        previewContent ? choices(for: selectedSlot).first : nil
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
