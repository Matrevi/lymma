import Foundation

enum TrainingFocus: String, Codable {
    case legs = "腿部", chestAndShoulders = "胸肩", backAndArms = "背臂"
    case chest = "胸部", back = "背部", shoulders = "肩部", arms = "手臂"

    var exercises: [Exercise] {
        switch self {
        case .legs: [.highKnees, .calf]
        case .chest: [.press, .pushUp]
        case .chestAndShoulders: [.press, .raise, .pushUp]
        case .backAndArms: [.row, .curl]
        case .arms: [.curl]
        case .shoulders: [.raise]
        case .back: [.row]
        }
    }
}

enum TrainingSplit: String, CaseIterable {
    case three = "三分化"
    case five = "五分化"

    var stages: [TrainingFocus] {
        switch self {
        case .three: [.legs, .chestAndShoulders, .backAndArms]
        case .five: [.legs, .chest, .back, .shoulders, .arms]
        }
    }
}

struct TrainingGoals: Codable, Equatable {
    var calories = 500
    var days = 3
    var cycle = TrainingSplit.three.stages
    var start: Date?

    var split: TrainingSplit { cycle.count == 5 ? .five : .three }
    var valid: Bool {
        (1...99_999).contains(calories) && (2...6).contains(days) &&
        cycle.count == split.stages.count && Set(cycle) == Set(split.stages)
    }
}

struct WeekProgress {
    struct Day {
        let title: String
        let trained: Bool
        let isToday: Bool
    }

    let weekdays: [Day]
    var days: Int { weekdays.filter(\.trained).count }
    let focus: TrainingFocus

    init(_ records: [SavedSet], on date: Date, goals: TrainingGoals = TrainingGoals(), calendar: Calendar = .current) {
        let week = TrainingDates.week(date, calendar: calendar)
        let today = calendar.startOfDay(for: date)
        let trained = Set(records.lazy.map { calendar.startOfDay(for: $0.draft.finishedAt) }.filter { $0 <= today })
        weekdays = zip("一二三四五六日", TrainingDates.days(in: week, calendar: calendar)).map { title, date in
            let day = calendar.startOfDay(for: date)
            return Day(title: String(title), trained: trained.contains(day), isToday: day == today)
        }
        // 本周天数按周清零。循环只在新的训练日推进，不随周一重新开始。
        let anchor = goals.start.map { calendar.startOfDay(for: $0) } ?? .distantPast
        let offset = trained.filter { $0 >= anchor && $0 < today }.count
        focus = goals.cycle[offset % goals.cycle.count]
    }
}

/// 活动能量与日记分开。没有读数时不按动作或训练组估算。
enum EnergyReading: Equatable {
    case sample
    case manual(day: Date, calories: Int)
    case unavailable

    func value(on date: Date) -> Int? {
        switch self {
        case .sample: 335
        case .manual(let day, let calories): Calendar.current.isDate(day, inSameDayAs: date) ? calories : nil
        case .unavailable: nil
        }
    }
}

struct EnergyProgress {
    let consumed: Int?
    let goal: Int

    var fraction: Double? {
        guard let consumed, consumed >= 0, goal > 0 else { return nil }
        return min(Double(consumed) / Double(goal), 1)
    }

    var percent: Int? {
        fraction.map { $0 == 1 ? 100 : min(99, Int(($0 * 100).rounded())) }
    }

    static func parse(_ text: String, allowZero: Bool) -> Int? {
        guard text.allSatisfy(\.isNumber), let value = Int(text),
              value >= (allowZero ? 0 : 1), value <= 99_999 else { return nil }
        return value
    }
}
