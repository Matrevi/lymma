import Foundation
import TrainingCore

enum SportDates {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    static let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    static func key(_ date: Date, calendar: Calendar = calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func dateLabel(_ date: Date) -> String {
        "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }

    static func week(_ date: Date, calendar: Calendar = calendar) -> [Date] {
        TrainingDates.days(in: TrainingDates.week(date, calendar: calendar), calendar: calendar)
    }

    static func month(_ date: Date, calendar: Calendar = calendar) -> [Date?] {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start,
              let range = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let leading = (calendar.component(.weekday, from: start) + 5) % 7
        let slots = (leading + range.count + 6) / 7 * 7
        return (0..<slots).map { i in
            let index = i - leading
            return (0..<range.count).contains(index) ? calendar.date(byAdding: .day, value: index, to: start) : nil
        }
    }

    static func shift(_ date: Date, months: Int, calendar: Calendar = calendar) -> Date {
        calendar.date(byAdding: .month, value: months, to: calendar.startOfDay(for: date)) ?? date
    }

    struct Proposal: Identifiable {
        let date: Date
        let plan: DayPlan
        var id: Date { date }
    }

    /// 只拟定选中周。按目标天数分散训练日，休息日不消耗分化阶段。
    static func proposals(for date: Date, goals: TrainingGoals, starting: TrainingFocus?) -> [Proposal] {
        let start = starting.flatMap { goals.cycle.firstIndex(of: $0) } ?? 0
        let slots = (0..<goals.days).map { 7 * $0 / goals.days }
        return week(date).enumerated().map { index, day in
            guard let step = slots.firstIndex(of: index) else { return Proposal(date: day, plan: .rest) }
            let focus = goals.cycle[(start + step) % goals.cycle.count]
            return Proposal(date: day, plan: DayPlan(focus: focus))
        }
    }
}

struct DayPlan: Codable, Equatable {
    var title = ""
    var note = ""
    var entries: [PlanEntry] = []
    var isRest = false

    static let rest = DayPlan(isRest: true)

    var displayTitle: String {
        if isRest { return "休息日" }
        if !title.isEmpty { return title }
        if entries.isEmpty { return "自由训练" }
        if entries.allSatisfy(\.exercise.cardio) { return "有氧训练" }
        let regions = Set(entries.map(\.exercise.region))
        if regions.count == 1, let only = regions.first { return only + "训练" }
        return regions.isSubset(of: ["胸部", "肩部", "背部", "手臂"]) ? "上肢训练" : "全身训练"
    }

    var shortTitle: String { isRest ? "休息" : String(displayTitle.prefix(2)) }
    var startRoute: PhoneRoute {
        if entries.count > 1 { return .todayPlan }
        return entries.first.map(PhoneRoute.preparation) ?? .cart
    }

    var normalized: DayPlan? {
        let name = isRest ? "" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = isRest ? [] : entries
        guard isRest || !name.isEmpty || !list.isEmpty,
              Set(list.map(\.id)).count == list.count,
              list.allSatisfy({ (1...20).contains($0.sets) && (1...100).contains($0.reps) }) else { return nil }
        return DayPlan(title: name, note: text, entries: list, isRest: isRest)
    }
}

extension DayPlan {
    init(focus: TrainingFocus) {
        self.init(title: focus.rawValue + "训练", entries: focus.exercises.map { PlanEntry(exercise: $0) })
    }

    init(calendarPlan: CalendarDayPlan) {
        if calendarPlan.isRestDay {
            self.init(title: "", note: calendarPlan.note, entries: [], isRest: true)
            return
        }
        var seen = Set<Exercise>()
        var entries: [PlanEntry] = []
        var extraLabels: [String] = []
        for item in calendarPlan.items {
            let sets = max(1, min(20, item.targetSets))
            let reps = max(1, min(100, item.targetRepsMax))
            if let uiExercise = Exercise.fromCanonicalID(item.exerciseID) {
                if seen.insert(uiExercise).inserted {
                    entries.append(PlanEntry(exercise: uiExercise, sets: sets, reps: reps))
                }
            } else {
                let label = ExerciseDisplayName.label(for: item.exerciseID)
                extraLabels.append("\(label) \(sets)组×\(reps)次")
            }
        }
        var noteLines: [String] = []
        let trimmedNote = calendarPlan.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty { noteLines.append(trimmedNote) }
        if !extraLabels.isEmpty {
            noteLines.append("扩展动作：" + extraLabels.joined(separator: "、"))
        }
        let rawTitle = calendarPlan.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = (rawTitle.isEmpty && entries.isEmpty) ? "墨驰定制训练" : rawTitle
        self.init(
            title: finalTitle,
            note: noteLines.joined(separator: "\n"),
            entries: entries,
            isRest: false
        )
    }

    func toCalendarDayPlan(localDate: String) -> CalendarDayPlan? {
        guard let clean = normalized else { return nil }
        if clean.isRest {
            return CalendarDayPlan.restDay(localDate: localDate, note: clean.note)
        }
        let items = clean.entries.map { entry in
            PlanExerciseItem(
                exerciseID: entry.exercise.canonicalExerciseID,
                targetSets: entry.sets,
                targetRepsMin: entry.reps,
                targetRepsMax: entry.reps
            )
        }
        return CalendarDayPlan(
            localDate: localDate,
            title: clean.title,
            note: clean.note,
            items: items,
            isRestDay: false
        ).normalized()
    }
}

/// 日期键是排课当地的公历年月日，跨时区打开不发生前后一天的偏移。
struct WorkoutSchedule {
    static let key = "lymma.workoutSchedule.v1"
    private struct Book: Codable {
        var plans: [String: DayPlan] = [:]
        var removed: Set<String> = []
    }
    private var book = Book()
    private let defaults: UserDefaults?
    private(set) var unreadable = false

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        guard let raw = defaults?.object(forKey: Self.key) else { return }
        guard let data = raw as? Data, let value = try? JSONDecoder().decode(Book.self, from: data),
              value.plans.values.allSatisfy({ $0.normalized == $0 }) else {
            unreadable = true
            return
        }
        book = value
    }

    func hasEdit(_ date: Date) -> Bool {
        let key = SportDates.key(date)
        return book.plans[key] != nil || book.removed.contains(key)
    }

    func day(_ date: Date, today: Date, focus: TrainingFocus?, previewContent: Bool = false) -> DayPlan? {
        let key = SportDates.key(date)
        if let plan = book.plans[key] { return plan }
        let calendar = SportDates.calendar
        if calendar.isDate(date, inSameDayAs: today) { return focus.map(DayPlan.init(focus:)) }
        #if DEBUG
        if previewContent, !unreadable, !book.removed.contains(key),
           let distance = calendar.dateComponents([.day], from: calendar.startOfDay(for: today),
                                                  to: calendar.startOfDay(for: date)).day,
           (-28...14).contains(distance) {
            return Self.demoWeek[(calendar.component(.weekday, from: date) + 5) % 7]
        }
        #endif
        return nil
    }

    #if DEBUG
    private static let demoWeek: [DayPlan] = [
        DayPlan(focus: .chestAndShoulders), .rest,
        DayPlan(title: "有氧训练", entries: [.init(exercise: .rope), .init(exercise: .jack)]),
        DayPlan(focus: .backAndArms), .rest, DayPlan(focus: .legs),
        DayPlan(title: "核心训练", entries: [.init(exercise: .crunch)])
    ]
    #endif

    mutating func save(_ changes: [Date: DayPlan]) -> Bool {
        guard !changes.isEmpty else { return false }
        var updated = book
        for (date, draft) in changes {
            guard let plan = draft.normalized else { return false }
            let key = SportDates.key(date)
            updated.plans[key] = plan
            updated.removed.remove(key)
        }
        return commit(updated)
    }

    mutating func clear(_ date: Date) -> Bool {
        let key = SportDates.key(date)
        var updated = book
        updated.plans.removeValue(forKey: key)
        updated.removed.insert(key)
        return commit(updated)
    }

    func allCalendarDayPlans() -> [CalendarDayPlan] {
        book.plans.keys.sorted().compactMap { key in
            book.plans[key]?.toCalendarDayPlan(localDate: key)
        }
    }

    /// 将 `LocalPlanStore` 的日历排课账本合并进当前 UI 排课视图并同步落盘，供健康日历实时刷新。
    @discardableResult
    mutating func merge(book remote: WorkoutScheduleBook) -> Bool {
        guard !unreadable else { return false }
        var updated = book
        var changed = false
        for dateKey in remote.removedDates {
            if updated.plans.removeValue(forKey: dateKey) != nil || updated.removed.insert(dateKey).inserted {
                changed = true
            }
        }
        for (dateKey, calendarPlan) in remote.plans {
            let mapped = DayPlan(calendarPlan: calendarPlan)
            guard let clean = mapped.normalized else { continue }
            if updated.plans[dateKey] != clean || updated.removed.contains(dateKey) {
                updated.plans[dateKey] = clean
                updated.removed.remove(dateKey)
                changed = true
            }
        }
        guard changed else { return true }
        return commit(updated)
    }

    private mutating func commit(_ next: Book) -> Bool {
        guard !unreadable, let data = try? JSONEncoder().encode(next) else { return false }
        defaults?.set(data, forKey: Self.key)
        book = next
        return true
    }
}
