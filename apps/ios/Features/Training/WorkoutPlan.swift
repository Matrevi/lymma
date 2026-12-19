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
            case .appliedWorkoutCart(let coreCart):
                self.applyWorkoutCart(coreCart)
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
                await self?.reloadCartFromPlanStore()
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

    // MARK: - 训练计划车双向同步（LocalPlanStore <-> WorkoutCart）

    func applyWorkoutCart(_ coreCart: TrainingCore.WorkoutCart) {
        var seen = Set<Exercise>()
        var mapped: [PlanEntry] = []
        for item in coreCart.items {
            guard let uiExercise = Exercise.fromCanonicalID(item.exerciseID),
                  seen.insert(uiExercise).inserted else { continue }
            let sets = max(1, min(20, item.targetSets))
            let reps = max(1, min(100, item.targetRepsMax))
            mapped.append(PlanEntry(exercise: uiExercise, sets: sets, reps: reps))
        }
        cart.entries = mapped
    }

    func reloadCartFromPlanStore() async {
        guard !previewContent, let planStore else { return }
        guard let coreCart = try? await planStore.cart() else { return }
        if !coreCart.items.isEmpty {
            applyWorkoutCart(coreCart)
        }
    }

    func syncCartToPlanStore() {
        guard !previewContent, let planStore else { return }
        let items = cart.entries.map { entry in
            PlanExerciseItem(
                exerciseID: entry.exercise.canonicalExerciseID,
                targetSets: max(1, min(WorkoutPlanEngine.maxSafeSetsPerExercise, entry.sets)),
                targetRepsMin: entry.reps,
                targetRepsMax: entry.reps
            )
        }
        Task {
            _ = try? await planStore.replaceCartItems(items)
        }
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
