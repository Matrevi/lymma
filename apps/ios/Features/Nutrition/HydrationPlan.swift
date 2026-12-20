import Foundation

/// 只保存用户选择的目标和本地分钟。饮水事件留在本次前端会话。
struct HydrationPlan: Codable, Equatable {
    private static let key = "lymma.hydrationPlan.v1"
    static let initial = HydrationPlan()
    let goal: Int
    let minutes: [Int]

    private init() {
        goal = 2000
        minutes = (4...10).map { $0 * 120 }
    }

    init?(goal: Int, minutes: [Int]) {
        guard (1...99_999).contains(goal), minutes.allSatisfy({ (0..<1440).contains($0) }) else { return nil }
        self.goal = goal
        self.minutes = Set(minutes).sorted()
    }

    static func load(from defaults: UserDefaults?) -> Self {
        saved(in: defaults) ?? .initial
    }

    static func saved(in defaults: UserDefaults?) -> Self? {
        guard let data = defaults?.data(forKey: key),
              let plan = try? JSONDecoder().decode(Self.self, from: data),
              let checked = Self(goal: plan.goal, minutes: plan.minutes) else { return nil }
        return checked
    }

    func save(to defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    static func minute(_ date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    func remainingFraction(after amount: Int) -> Double {
        max(0, min(1, 1 - Double(amount) / Double(goal)))
    }

    func prompt(for log: HydrationLog, at now: Date, calendar: Calendar = .current,
                displayed: Int? = nil) -> String {
        let amount = displayed ?? log.amount(on: now, calendar: calendar)
        if amount >= goal { return "今日达标" }
        guard let first = minutes.first else { return "完成 \(amount * 100 / goal)%" }
        let minute = Self.minute(now, calendar: calendar)
        if let due = minutes.last(where: { $0 <= minute }), minute - due < 15,
           !log.hasDrink(since: due, on: now, calendar: calendar) {
            return "该喝水了"
        }
        if let next = minutes.first(where: { $0 > minute }) { return "下次 " + Self.clock(next) }
        return "明天 " + Self.clock(first)
    }
}

struct HydrationLog {
    private let sampleDay: Date?
    private var saved: [String: Int] = [:]
    private var available = true
    private var startingAmounts: [String: Int] = [:]
    private var events: [(time: Date, ml: Int)] = []

    init(sampleDay: Date? = nil) { self.sampleDay = sampleDay }

    /// 本地快照按日期替换。读取失败时保留已知值，其他日期不补读数。
    mutating func restore(_ records: [WaterEntryRecord]?) {
        available = records != nil
        guard let records else { return }
        saved = Dictionary(grouping: records, by: \.localDate).mapValues { rows in
            rows.reduce(0) { $0 + $1.milliliters }
        }
    }

    func reading(on date: Date, endingAt today: Date) -> Int? {
        let calendar = SportDates.calendar
        let key = SportDates.key(date)
        let actual = amount(on: date, calendar: calendar)
        if let recorded = saved[key] { return recorded + actual }
        if let start = startingAmounts[key] { return start + actual }
        if actual > 0 { return actual }
        return available ? IntakeHistory.water(on: date, endingAt: today) : nil
    }

    /// 快捷加水沿用屏幕上的起点。只有本次新增量进入 events 和撤销栈。
    mutating func addToReading(_ ml: Int, at time: Date) {
        guard ml == 250 || ml == 500 else { return }
        let key = SportDates.key(time)
        if saved[key] == nil, startingAmounts[key] == nil, amount(on: time) == 0 {
            startingAmounts[key] = reading(on: time, endingAt: time)
        }
        add(ml, at: time)
    }

    func amount(on date: Date, calendar: Calendar = .current) -> Int {
        let initial = sampleDay.map { calendar.isDate($0, inSameDayAs: date) } == true ? 1250 : 0
        return events.reduce(initial) { total, event in
            calendar.isDate(event.time, inSameDayAs: date) ? total + event.ml : total
        }
    }

    mutating func add(_ ml: Int, at time: Date) {
        guard ml == 250 || ml == 500 else { return }
        events.append((time, ml))
    }

    func hasDrink(since minute: Int = 0, on date: Date, calendar: Calendar = .current) -> Bool {
        events.contains { calendar.isDate($0.time, inSameDayAs: date)
            && HydrationPlan.minute($0.time, calendar: calendar) >= minute }
    }

    mutating func undo(on date: Date, calendar: Calendar = .current) {
        if let index = events.lastIndex(where: { calendar.isDate($0.time, inSameDayAs: date) }) {
            events.remove(at: index)
            if !hasDrink(on: date, calendar: calendar) {
                startingAmounts[SportDates.key(date, calendar: calendar)] = nil
            }
        }
    }
}
