import Foundation
import TrainingCore

/// 只读摄入序列。独立餐次没有可保存为个人记录的 ID。
struct IntakeHistory {
    struct Portion {
        let slot: MealSlot
        let name: String
        let amount: Nutrients
    }

    struct Day {
        let total: Nutrients
        let personalPortions: [Portion]
        let independentPortions: [Portion]
        var portions: [Portion] { personalPortions + independentPortions }
        var hasMeal: Bool { !personalPortions.isEmpty }
        var incomplete: Bool {
            independentPortions.isEmpty && personalPortions.contains { $0.amount.kcal == nil }
        }
    }

    private let entries: [String: [MealEntry]]
    private let values: [String: Int]
    private let hydration: HydrationLog
    private let today: Date

    init(endingAt today: Date, food: MealDiary) {
        self.today = today
        hydration = food.hydration
        entries = Dictionary(grouping: food.entries) { SportDates.key($0.recordedAt) }
        values = food.historyAvailable ? Self.imported(endingAt: SportDates.key(today)) : [:]
    }

    private static let milliliters = [
        1500, 1750, 1750, 2000, 1500, 2250, 1750,
        2000, 1750, 1500, 2000, 1750, 2250, 2000,
        1750, 2000, 2250, 1750, 1500, 2000, 1750,
        1750, 2000, 1500, 2250, 1750, 2000, 1250
    ]

    static func water(on date: Date, endingAt today: Date) -> Int? {
        let calendar = SportDates.calendar
        guard let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                                    to: calendar.startOfDay(for: today)).day,
              milliliters.indices.contains(offset) else { return nil }
        return milliliters[milliliters.count - 1 - offset]
    }

    func water(on date: Date) -> Int? { hydration.reading(on: date, endingAt: today) }

    static func imported(endingAt today: String) -> [String: Int] {
        let keys = TrainingAnalyticsEngine.windowDateKeys(endingAt: today, count: 28)
        let kcal = [1850, 1830, 1920, 1870, 1810, 1930, 1890,
                    1840, 1870, 1920, 1850, 1960, 1910, 1940,
                    1980, 2020, 1960, 2010, 1940, 2030, 1990,
                    1960, 2040, 1970, 2030, 1950, 2050, 2000]
        return Dictionary(uniqueKeysWithValues: zip(keys, kcal))
    }

    /// 与页面使用同一选择规则。只有整日没有实记热量时，才使用独立的分日总量。
    static func load(endingAt today: String, nutritionStore: any PhoneNutritionStore) async -> [Double] {
        let values = imported(endingAt: today)
        var result: [Double] = []
        for key in TrainingAnalyticsEngine.windowDateKeys(endingAt: today, count: 7) {
            guard let summary = try? await nutritionStore.optionalDailySummary(for: key) else { continue }
            if summary.confirmedMealCount > 0, let kcal = summary.totalKcal {
                result.append(kcal)
            } else if let kcal = values[key] {
                result.append(Double(kcal))
            }
        }
        return result
    }

    func day(_ date: Date) -> Day {
        let key = SportDates.key(date)
        let meals = entries[key] ?? []
        let personal = MealSlot.allCases.flatMap { slot in
            meals.filter { $0.slot == slot }.map { Portion(slot: slot, name: $0.title, amount: $0.amount) }
        }
        let total = meals.isEmpty ? Nutrients() : MealDiary.intake(meals)
        guard total.kcal == nil, let kcal = values[key] else {
            return Day(total: total, personalPortions: personal, independentPortions: [])
        }
        let n = SportDates.calendar.component(.day, from: date)
        let breakfast = kcal / 4 - (n % 3) * 10
        let lunch = kcal / 3 + (n % 4) * 10
        let snack = kcal / 10 + (n % 5) * 5
        let parts: [(MealSlot, Int)] = [(.breakfast, breakfast), (.lunch, lunch), (.snack, snack),
                                       (.dinner, kcal - breakfast - lunch - snack)]
        let rows = parts.map { slot, energy in
            let options = Dish.catalog.filter { $0.slot == slot }
            let dish = options.isEmpty ? nil : options[n % options.count]
            var amount = Nutrients()
            if let dish, let base = dish.base.kcal, base > 0 {
                amount = dish.base.scaled(by: Double(energy) / base)
            }
            amount.kcal = Double(energy)
            return Portion(slot: slot, name: dish?.name ?? slot.label, amount: amount)
        }
        return Day(total: Nutrients.sum(rows.map(\.amount)), personalPortions: personal, independentPortions: rows)
    }
}
