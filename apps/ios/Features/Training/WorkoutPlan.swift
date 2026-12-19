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

enum Exercise: String, CaseIterable, Identifiable, Codable {
    case rope, curl, press, crunch, row, jack, squat, raise, pushUp, calf, highKnees
    var id: String { rawValue }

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

    var cardio: Bool { self == .rope || self == .jack || self == .highKnees }
}

struct PlanEntry: Identifiable, Hashable, Codable {
    let exercise: Exercise
    var sets = 3
    var reps = 8
    var id: Exercise { exercise }
}

/// 本机保留确认的日程、目标、分化顺序和应用偏好。读数与互动保留在本次会话。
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
    enum EnergySource { case watch, manual }
    var energySource = EnergySource.watch
    var healthWorkouts: [WatchStoredSessionSummary] = []
    var pendingWorkout: PhoneWorkoutMode?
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

    private(set) var schedule: WorkoutSchedule
    private(set) var energyHistory: [Date: Int] = [:]
    var energy: EnergyReading {
        didSet {
            if case .manual = energy { energySource = .manual }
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
    // 每个会话独立创建图文。个人主页的陈列资料不进入日记和奖励计算。
    var profileDays: [Date: TrainingIntensity] = [:]
    var profileAwards: Set<ProfileBadge> = []

    func profileBadges(live: BadgeCollection?) -> BadgeCollection {
        if previewContent { return .preview }
        let current = live ?? .empty
        guard !profileAwards.isEmpty else { return current }
        return BadgeCollection(earned: current.earned.union(profileAwards),
                               progress: current.progress.filter { !profileAwards.contains($0.key) })
    }

    var posts = CommunityPost.samples
    var communityDraft: PostDraft?
    let communityChat: CommunityChatStore
    @ObservationIgnored var onMembershipChange: ((FrontendSession) -> Void)?
    var followedAuthors: Set<PostAuthor> {
        didSet { onMembershipChange?(self) }
    }
    var joinedCircles: Set<TrainingCircle> = [] {
        didSet { onMembershipChange?(self) }
    }

    func dayPlan(_ date: Date, today: Date = .now, focus: TrainingFocus?) -> DayPlan? {
        schedule.day(date, today: today, focus: hasGoals ? focus : nil, previewContent: previewContent)
    }

    func saveSchedule(_ changes: [Date: DayPlan]) -> Bool { schedule.save(changes) }
    func clearDay(_ date: Date) -> Bool { schedule.clear(date) }
}

enum PhoneRoute: Hashable {
    case history, week, goals, meals, wardrobe, privacy, settings, badges, space
    case preference(SettingsCategory)
    case sportCalendar(Date), fitnessAnalysis(Date)
    case training, healthTrends(Date)
    case profile, myPosts, circle(TrainingCircle), post(String)

    var hidesSportTabs: Bool {
        if case .sportCalendar = self { return true }
        if case .healthTrends = self { return true }
        if case .fitnessAnalysis = self { return true }
        return false
    }
}
