import SwiftUI

enum TrainingDates {
    static func week(_ day: Date, calendar: Calendar = .current) -> DateInterval {
        var monday = calendar
        monday.firstWeekday = 2
        return monday.dateInterval(of: .weekOfYear, for: day) ?? DateInterval(start: day, duration: 0)
    }

    static func days(in week: DateInterval, calendar: Calendar = .current) -> [Date] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
    }
}

struct TrainingSummary {
    let days: Int
    let groups: Int
    let reps: Decimal

    init(_ records: [SavedSet], during period: DateInterval, calendar: Calendar = .current) {
        let included = records.filter { period.start <= $0.draft.finishedAt && $0.draft.finishedAt < period.end }
        days = Set(included.map { calendar.startOfDay(for: $0.draft.finishedAt) }).count
        groups = included.count
        reps = included.reduce(.zero) { $0 + Decimal($1.confirmedReps) }
    }
}

enum ExerciseCategory: String, CaseIterable {
    case frequent = "常用", bodyweight = "徒手", dumbbells = "哑铃"
}

enum Exercise: String, CaseIterable, Identifiable {
    case squat, curl, press, raise
    var id: String { rawValue }

    var title: String {
        switch self {
        case .squat: "徒手深蹲"
        case .curl: "哑铃弯举"
        case .press: "哑铃卧推"
        case .raise: "哑铃侧平举"
        }
    }

    var region: String {
        switch self {
        case .squat: "腿部"
        case .curl: "手臂"
        case .press: "胸部"
        case .raise: "肩部"
        }
    }

    var equipment: ExerciseCategory { self == .squat ? .bodyweight : .dumbbells }

    var cues: [String] {
        switch self {
        case .squat: ["双脚站稳，屈髋屈膝向下蹲。", "回到站立位，完成一次。"]
        case .curl: ["大臂夹紧贴体侧", "掌心上翻弯举满", "核心收紧腰不晃", "顶峰微停慢放直"]
        case .press: ["沉肩收胛五点稳", "大臂约四十五度", "小臂垂直腕不折", "双臂同步推至顶"]
        case .raise: ["微屈手肘肩前倾", "双肩下沉莫耸肩", "抬至肩平手腕正", "慢下控制保张力"]
        }
    }

    static func filtered(_ query: String, category: ExerciseCategory) -> [Exercise] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.filter { item in
            (category == .frequent || item.equipment == category) &&
            (key.isEmpty || (item.title + item.region + item.equipment.rawValue).contains(key))
        }
    }
}

struct PlanEntry: Identifiable, Hashable {
    let exercise: Exercise
    var sets = 3
    var reps = 8
    var id: Exercise { exercise }
}

struct WorkoutCart {
    var entries: [PlanEntry] = []

    mutating func add(_ exercise: Exercise) {
        guard !entries.contains(where: { $0.exercise == exercise }) else { return }
        entries.append(PlanEntry(exercise: exercise))
    }

    var suggestsPressFirst: Bool {
        guard let press = entries.firstIndex(where: { $0.exercise == .press }),
              let curl = entries.firstIndex(where: { $0.exercise == .curl }) else { return false }
        return press > curl
    }

    mutating func prioritizePress() {
        guard suggestsPressFirst,
              let press = entries.firstIndex(where: { $0.exercise == .press }),
              let curl = entries.firstIndex(where: { $0.exercise == .curl }) else { return }
        let entry = entries.remove(at: press)
        entries.insert(entry, at: curl)
    }
}

/// 只持久化用户确认的目标与分化顺序。计划车、读数与互动保留在本次会话。
@MainActor @Observable
final class FrontendSession {
    private let defaults: UserDefaults?
    private static let goalsKey = "lymma.trainingGoals.v1"
    private(set) var goals = TrainingGoals()

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.goalsKey),
           let saved = try? JSONDecoder().decode(TrainingGoals.self, from: data), saved.valid {
            goals = saved
        }
    }

    func saveGoals(_ changes: TrainingGoals) {
        guard changes.valid, let data = try? JSONEncoder().encode(changes) else { return }
        defaults?.set(data, forKey: Self.goalsKey)
        goals = changes
    }

    var cart = WorkoutCart()
    var plans: [Date: [PlanEntry]] = [:]
    var energy = EnergyReading.sample
    var manualWeather: (day: Date, value: LocalWeather)?
    var nickname = "林一"
    var outfit = "经典黑"
    var posts = CommunityPost.samples
    var mealCount = 0

    func weather(for date: Date) -> LocalWeather? {
        guard let manualWeather, Calendar.current.isDate(manualWeather.day, inSameDayAs: date) else { return nil }
        return manualWeather.value
    }

    func plan(for date: Date, focus: TrainingFocus?) -> [PlanEntry] {
        let calendar = Calendar.current
        if let saved = plans[calendar.startOfDay(for: date)] { return saved }
        guard calendar.isDateInToday(date), let focus else { return [] }
        return focus.exercises.map { PlanEntry(exercise: $0) }
    }
}

enum PhoneRoute: Hashable {
    case history, week, goals, todayPlan, cart, preparation(PlanEntry), meals, wardrobe, privacy, settings
}
