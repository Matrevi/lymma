import SwiftUI

enum TrainingDates {
    static func homeLabel(_ day: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        day.formatted(Date.VerbatimFormatStyle(
            format: "\(month: .defaultDigits)月\(day: .defaultDigits)日 \(weekday: .abbreviated)",
            locale: Locale(identifier: "zh_CN"), timeZone: timeZone,
            calendar: Calendar(identifier: .gregorian)
        ))
    }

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
    case frequent = "常用", bodyweight = "徒手", dumbbells = "哑铃", cardio = "有氧"
}

enum Exercise: String, CaseIterable, Identifiable, Codable {
    case rope, curl, press, crunch, row, jack, squat, raise, pushUp, calf, highKnees
    var id: String { rawValue }

    /// 只有已接入的项目允许向日记申请草稿，UI 标识不能代替存储标识。
    var journalID: String? { self == .squat ? "bodyweight-squat" : nil }

    /// 支持真机视觉姿态计次与纠偏的动作标识（深蹲 + 4 大哑铃动作）。
    var cameraExerciseID: String? {
        switch self {
        case .squat: "bodyweight-squat"
        case .curl: "dumbbell_bicep_curl"
        case .row: "single_arm_dumbbell_row"
        case .press: "dumbbell_bench_press"
        case .raise: "dumbbell_lateral_raise"
        default: nil
        }
    }

    static func recordTitle(for id: String) -> String {
        #if DEBUG
        if id.hasPrefix("demo."), let exercise = Exercise(rawValue: String(id.dropFirst(5))) {
            return exercise.title
        }
        #endif
        let label = ExerciseDisplayName.label(for: id)
        return label == id ? "本机训练" : label
    }

    var title: String {
        switch self {
        case .calf: "站姿提踵"
        case .rope: "跳绳"
        case .jack: "开合跳"
        case .crunch: "卷腹"
        case .highKnees: "高抬腿"
        case .squat: "徒手深蹲"
        case .row: "单臂划船"
        case .pushUp: "俯卧撑"
        case .curl: "哑铃弯举"
        case .press: "哑铃卧推"
        case .raise: "哑铃侧平举"
        }
    }

    var region: String {
        switch self {
        case .calf, .squat, .highKnees: "腿部"
        case .crunch: "核心"
        case .rope, .jack: "全身"
        case .row: "背部"
        case .curl: "手臂"
        case .press, .pushUp: "胸部"
        case .raise: "肩部"
        }
    }

    var equipment: String {
        switch self {
        case .row, .curl, .raise, .press: "哑铃"
        case .rope: "跳绳"
        default: "徒手"
        }
    }

    var cardio: Bool { self == .rope || self == .jack || self == .highKnees }
    var detail: String { region + " · " + (cardio ? "有氧" : equipment) }

    var cues: [String] {
        switch self {
        case .rope: ["手肘靠近身体", "用手腕带动跳绳", "双脚轻轻落地"]
        case .jack: ["双脚并拢站立", "分腿跳起，同时举起双手", "落回起始位置"]
        case .crunch: ["仰卧屈膝，双脚着地", "肩胛轻轻离地", "缓慢回落"]
        case .highKnees: ["上身保持直立", "双腿交替抬膝", "手臂自然摆动"]
        case .squat: ["双脚站稳，屈髋屈膝", "回到站立位"]
        case .calf: ["双脚平行站立", "抬起脚跟，稍作停留", "缓慢落下脚跟"]
        case .row: ["单手扶凳，背部保持平直", "把哑铃拉向腰侧", "缓慢放下，换侧练习"]
        case .pushUp: ["双手撑地，身体保持一条直线", "屈肘下放", "推起身体回到起始位置"]
        case .curl: ["大臂夹紧贴体侧", "掌心上翻弯举满", "核心收紧腰不晃", "顶峰微停慢放直"]
        case .press: ["沉肩收胛五点稳", "大臂约四十五度", "小臂垂直腕不折", "双臂同步推至顶"]
        case .raise: ["微屈手肘肩前倾", "双肩下沉莫耸肩", "抬至肩平手腕正", "慢下控制保张力"]
        }
    }

    static func filtered(_ query: String, category: ExerciseCategory) -> [Exercise] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.filter { item in
            let matches = switch category {
            case .frequent: true
            case .cardio: item.cardio
            case .bodyweight, .dumbbells: item.equipment == category.rawValue
            }
            return matches && (key.isEmpty || (item.title + item.detail + item.equipment).contains(key))
        }
    }
}

struct PlanEntry: Identifiable, Hashable, Codable {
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

/// 本机保留确认的日程、目标、分化顺序和应用偏好。计划车、读数与互动保留在本次会话。
@MainActor @Observable
final class FrontendSession {
    let conversation: MochiConversation
    private let defaults: UserDefaults?
    let previewContent: Bool
    private(set) var hasGoals: Bool
    private(set) var hasWaterPlan: Bool
    private static let goalsKey = "lymma.trainingGoals.v1"
    private(set) var goals = TrainingGoals()
    private(set) var waterPlan: HydrationPlan
    var preferences: PhonePreferences {
        didSet { preferences.save(to: defaults) }
    }
    var food: MealDiary
    /// nil 表示跟随今天，浏览月历时保留用户明确选中的日期。
    var healthDate: Date?
    var excludeSoy: Bool {
        get { food.filters.excluded.contains(.soy) }
        set {
            if newValue { food.filters.excluded.insert(.soy) }
            else { food.filters.excluded.remove(.soy) }
        }
    }

    init(
        defaults: UserDefaults? = nil,
        previewContent: Bool = false,
        conversationFolder: URL? = nil,
        personalAgent: (any PhonePersonalAgent)? = nil
    ) {
        conversation = MochiConversation(
            folder: conversationFolder,
            preview: previewContent,
            agent: previewContent ? nil : personalAgent
        )
        self.defaults = defaults
        self.previewContent = previewContent
        communityChat = CommunityChatStore(previewContent: previewContent)
        followedAuthors = previewContent ? [.ye, .ji, .chen] : []
        food = MealDiary(previewContent: previewContent)
        energy = previewContent ? .sample : .unavailable
        hasGoals = previewContent
        schedule = WorkoutSchedule(defaults: defaults)
        preferences = PhonePreferences.load(from: defaults)
        badgeDisplay = BadgeDisplay.load(from: defaults)
        let savedWater = HydrationPlan.saved(in: defaults)
        hasWaterPlan = previewContent || savedWater != nil
        waterPlan = savedWater ?? .initial
        if let data = defaults?.data(forKey: Self.goalsKey),
           let saved = try? JSONDecoder().decode(TrainingGoals.self, from: data), saved.valid {
            goals = saved
            hasGoals = true
        }
    }

    func saveWaterPlan(_ plan: HydrationPlan) {
        plan.save(to: defaults)
        waterPlan = plan
        hasWaterPlan = true
    }

    func saveGoals(_ changes: TrainingGoals) {
        guard changes.valid, let data = try? JSONEncoder().encode(changes) else { return }
        defaults?.set(data, forKey: Self.goalsKey)
        goals = changes
        hasGoals = true
    }

    var cart = WorkoutCart()
    private(set) var schedule: WorkoutSchedule
    private(set) var energyHistory: [Date: Int] = [:]
    var energy: EnergyReading {
        didSet {
            if case let .manual(day, calories) = oldValue, !SportDates.calendar.isDateInToday(day) {
                energyHistory[SportDates.calendar.startOfDay(for: day)] = calories
            }
        }
    }
    var nickname = ""
    var badgeDisplay: BadgeDisplay {
        didSet { badgeDisplay.save(to: defaults) }
    }
    var outfit = "经典黑"
    var posts = CommunityPost.samples
    var communityDraft: PostDraft?
    let communityChat: CommunityChatStore
    var followedAuthors: Set<PostAuthor>
    var joinedCircles: Set<TrainingCircle> = []

    func dayPlan(_ date: Date, today: Date = .now, focus: TrainingFocus?) -> DayPlan? {
        schedule.day(date, today: today, focus: hasGoals ? focus : nil, previewContent: previewContent)
    }

    func plan(for date: Date, focus: TrainingFocus?) -> [PlanEntry] {
        dayPlan(date, focus: focus)?.entries ?? []
    }

    func saveSchedule(_ changes: [Date: DayPlan]) -> Bool { schedule.save(changes) }
    func clearDay(_ date: Date) -> Bool { schedule.clear(date) }
}

enum PhoneRoute: Hashable {
    case history, week, goals, todayPlan, cart, preparation(PlanEntry), meals, wardrobe, privacy, settings, badges, space
    case preference(SettingsCategory)
    case library, sportCalendar(Date)
    case training, healthTrends(Date)
    case profile, myPosts, circle(TrainingCircle), post(String)

    var hidesSportTabs: Bool {
        if case .sportCalendar = self { return true }
        if case .healthTrends = self { return true }
        return false
    }
}
