import SwiftUI
import TrainingCore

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

    var canonicalExerciseID: String {
        ExerciseCatalog.frontendExerciseIDMap[rawValue] ?? rawValue
    }

    static func fromCanonicalID(_ exerciseID: String) -> Exercise? {
        let trimmed = exerciseID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = Exercise(rawValue: trimmed) {
            return direct
        }
        let canonical = FreeExerciseCatalog.canonicalJournalID(for: trimmed)?.id ?? trimmed
        if let pair = ExerciseCatalog.frontendExerciseIDMap.first(where: { $0.value == canonical }) {
            return Exercise(rawValue: pair.key)
        }
        return nil
    }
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
    @ObservationIgnored private let planStore: (any PhonePlanStore)?
    @ObservationIgnored private let nutritionStore: (any PhoneNutritionStore)?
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
    /// 首页与墨驰讨论减脂平台期后保留的最新分析摘要（供「健康 -> 趋势」平台期曲线卡展示）。
    var aiPlateauAnalysisNote: String?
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
        personalAgent: (any PhonePersonalAgent)? = nil,
        planStore: (any PhonePlanStore)? = nil,
        nutritionStore: (any PhoneNutritionStore)? = nil
    ) {
        conversation = MochiConversation(
            folder: conversationFolder,
            preview: previewContent,
            agent: previewContent ? nil : personalAgent
        )
        self.defaults = defaults
        self.planStore = previewContent ? nil : planStore
        self.nutritionStore = previewContent ? nil : nutritionStore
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
        conversation.onCardProposed = { [weak self] card in
            guard let self else { return }
            if card.kind == .mealPlan || card.kind == .mealSwap {
                let drafts = card.mealPlans.isEmpty ? (card.mealSwap.map { [$0] } ?? []) : card.mealPlans
                if !drafts.isEmpty {
                    self.food.setAIRecommendedMeals(from: drafts)
                }
            }
        }
        conversation.onPlateauDiscussed = { [weak self] note in
            self?.aiPlateauAnalysisNote = note
        }
        conversation.onCardApplied = { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .appliedCalendarSchedule(let book):
                self.applyCalendarBook(book)
            case .appliedMealPlan(let meals):
                self.applyPlannedMeals(meals)
            case .appliedMealSwap(let meal):
                self.applyPlannedMeals([meal])
            default:
                break
            }
        }
        if !previewContent, planStore != nil {
            Task { [weak self] in
                await self?.reloadCalendarFromPlanStore()
            }
        }
        if !previewContent, nutritionStore != nil {
            Task { [weak self] in
                await self?.reloadMealsFromNutritionStore()
            }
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

    func applyCalendarBook(_ book: WorkoutScheduleBook) {
        _ = schedule.merge(book: book)
    }

    func reloadCalendarFromPlanStore() async {
        guard !previewContent, let planStore else { return }
        guard let book = try? await planStore.calendarSchedule() else { return }
        if book.revision == 0 && book.plans.isEmpty && book.removedDates.isEmpty {
            let legacy = schedule.allCalendarDayPlans()
            if !legacy.isEmpty {
                _ = try? await planStore.saveCalendarPlans(legacy)
            }
            return
        }
        _ = schedule.merge(book: book)
    }

    func saveSchedule(_ changes: [Date: DayPlan]) -> Bool {
        let saved = schedule.save(changes)
        if saved, !previewContent, let planStore {
            let calendarPlans = changes.compactMap { date, plan in
                plan.toCalendarDayPlan(localDate: SportDates.key(date))
            }
            if !calendarPlans.isEmpty {
                Task { _ = try? await planStore.saveCalendarPlans(calendarPlans) }
            }
        }
        return saved
    }

    func clearDay(_ date: Date) -> Bool {
        let cleared = schedule.clear(date)
        if cleared, !previewContent, let planStore {
            let key = SportDates.key(date)
            Task { _ = try? await planStore.clearCalendarPlan(for: key) }
        }
        return cleared
    }

    // MARK: - 排餐、饮食记录、热量目标与筛选双向同步（LocalNutritionStore <-> MealDiary）

    func applyPlannedMeals(_ slots: [PlannedMealSlot], today: Date = .now) {
        food.merge(plannedMeals: slots, today: today, replaceWindow: false)
    }

    func reloadMealsFromNutritionStore(today: Date = .now) async {
        guard !previewContent, let nutritionStore else { return }
        if let prefs = try? await nutritionStore.preferences() {
            food.filters.apply(prefs)
        }
        if let savedGoal = try? await nutritionStore.dailyCalorieGoal() {
            food.goal = savedGoal
        }
        let todayKey = SportDates.key(today)
        if let savedEntries = try? await nutritionStore.foodEntries(for: todayKey), !savedEntries.isEmpty {
            food.merge(foodEntries: savedEntries, today: today)
        }
        if let planned = try? await nutritionStore.plannedMeals(), !planned.isEmpty {
            food.merge(plannedMeals: planned, today: today, replaceWindow: true)
        }
    }

    func setCalorieGoalAndSync(_ goal: Int?) {
        food.goal = goal
        guard !previewContent, let nutritionStore else { return }
        Task {
            try? await nutritionStore.setDailyCalorieGoal(goal)
        }
    }

    func saveMealEntryAndSync(_ entry: MealEntry) {
        food.save(entry)
        guard !previewContent, let nutritionStore else { return }
        let localDate = SportDates.key(entry.recordedAt)
        let coreSlot = entry.slot.coreSlot
        let title = entry.title
        let recipeID = entry.dish?.id
        let grams = entry.grams
        let baseWeight = entry.baseWeight
        let macros = OptionalNutritionMacros(
            proteinGrams: entry.base.protein,
            carbsGrams: entry.base.carbs,
            fatGrams: entry.base.fat,
            kcal: entry.base.kcal
        )
        let photoData = entry.photos.map(\.data)
        Task {
            let existingRev = (try? await nutritionStore.foodEntries(for: localDate))?
                .first(where: { $0.id == entry.id })?.revision ?? 0
            _ = try? await nutritionStore.confirmFlexibleFoodEntry(
                id: entry.id,
                localDate: localDate,
                slot: coreSlot,
                title: title,
                recipeID: recipeID,
                grams: grams,
                baseWeightGrams: baseWeight,
                macros: macros,
                photoDataList: photoData,
                expectedRevision: existingRev
            )
        }
    }

    func removeMealEntryAndSync(_ entry: MealEntry) {
        food.remove(entry.id)
        guard !previewContent, let nutritionStore else { return }
        let localDate = SportDates.key(entry.recordedAt)
        Task {
            let existingRev = (try? await nutritionStore.foodEntries(for: localDate))?
                .first(where: { $0.id == entry.id })?.revision ?? 1
            try? await nutritionStore.deleteFoodEntry(id: entry.id, expectedRevision: existingRev)
        }
    }

    func undoMealScheduleAndSync(today: Date = .now) {
        food.undoSchedule()
        guard !previewContent, let nutritionStore else { return }
        Task {
            _ = try? await nutritionStore.undoLastPlanChange()
            await reloadMealsFromNutritionStore(today: today)
        }
    }

    func scheduleMealAndSync(_ plan: ScheduledDish, today: Date = .now) {
        food.schedule(plan)
        guard !previewContent, let nutritionStore,
              let date = SportDates.calendar.date(byAdding: .day, value: plan.day, to: SportDates.calendar.startOfDay(for: today)) else {
            return
        }
        let localDate = SportDates.key(date)
        let coreSlot = plan.slot.coreSlot
        let recipeID = plan.dish.id
        let servings = Double(plan.servings)
        Task {
            _ = try? await nutritionStore.schedulePlannedMeal(
                localDate: localDate,
                slot: coreSlot,
                recipeID: recipeID,
                servings: servings
            )
        }
    }

    func unscheduleMealAndSync(_ id: ScheduledDish.ID, today: Date = .now) {
        let existing = food.plans.first(where: { $0.id == id })
        food.unschedule(id)
        guard !previewContent, let nutritionStore, let existing,
              let date = SportDates.calendar.date(byAdding: .day, value: existing.day, to: SportDates.calendar.startOfDay(for: today)) else {
            return
        }
        let localDate = SportDates.key(date)
        let coreSlot = existing.slot.coreSlot
        Task {
            if let all = try? await nutritionStore.plannedMeals() {
                for row in all where row.localDate == localDate && row.slot == coreSlot {
                    try? await nutritionStore.removePlannedMeal(id: row.id)
                }
            }
        }
    }

    func syncFoodFiltersToNutritionStore() {
        guard !previewContent, let nutritionStore else { return }
        let prefs = food.filters.dietaryPreferences
        Task {
            try? await nutritionStore.updatePreferences(prefs)
        }
    }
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
