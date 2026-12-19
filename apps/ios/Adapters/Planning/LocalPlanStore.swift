import Foundation
import TrainingCore

/// 重复向计划车添加同一动作时的明确处理策略（对齐 `workout-plan-cart-v1.md` 反重复约束）。
enum DuplicateCartAddPolicy: Sendable, Equatable {
    case promptOnDuplicate
    case incrementSetsByOne
    case appendAsSeparateEntry
}

enum CartAddOutcome: Sendable, Equatable {
    case added(TrainingCore.WorkoutCart)
    case incrementedExisting(TrainingCore.WorkoutCart)
    case duplicateRequiresChoice(existingExerciseID: String)
}

/// 本机受保护原子存储：管理训练建档偏好、周计划（`weekly_plan.json`）与训练计划车（`workout_cart.json`）。
/// 遵循「草案预览 -> 确认生效」与版本号乐观锁，绝不回写历史已完成组。
actor LocalPlanStore: PhonePlanStore {
    private static let currentSchema = 1

    private struct ProfileBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var profile: TrainingProfile
    }

    private struct WeeklyPlanBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var plan: WeeklyPlan
    }

    private struct CartBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var cart: TrainingCore.WorkoutCart
    }

    private struct TrainingGoalsBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var goals: TrainingGoalsRecord
    }

    private struct CalendarScheduleBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var book: WorkoutScheduleBook
    }

    private let folder: URL
    private var profileFile: URL { folder.appending(path: "training_profile.json") }
    private var weeklyPlanFile: URL { folder.appending(path: "weekly_plan.json") }
    private var cartFile: URL { folder.appending(path: "workout_cart.json") }
    private var goalsFile: URL { folder.appending(path: "training_goals.json") }
    private var calendarScheduleFile: URL { folder.appending(path: "calendar_schedule.json") }

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Plans")) {
        self.folder = folder
    }

    // MARK: - Profile & Initial Plan

    func profile() throws(TrainingFailure) -> TrainingProfile {
        if let box: ProfileBox = try readBox(from: profileFile) {
            return box.profile
        }
        return TrainingProfile()
    }

    /// 保存建档偏好；若尚无周计划，离线确定性生成首份周分化计划并原子落盘。
    @discardableResult
    func saveProfile(
        _ profile: TrainingProfile,
        regenerateWeeklyPlan: Bool = false
    ) throws(TrainingFailure) -> WeeklyPlan {
        let existingGen: Int64 = (try readBox(from: profileFile) as ProfileBox?)?.generation ?? 0
        let profileBox = ProfileBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: existingGen + 1,
            profile: profile
        )
        try writeBox(profileBox, to: profileFile)

        if !regenerateWeeklyPlan, let existingPlan: WeeklyPlanBox = try readBox(from: weeklyPlanFile) {
            return existingPlan.plan
        }
        let generated = WorkoutPlanEngine.generateWeeklyPlan(profile: profile)
        let planGen: Int64 = (try readBox(from: weeklyPlanFile) as WeeklyPlanBox?)?.generation ?? 0
        try writeBox(
            WeeklyPlanBox(schema: Self.currentSchema, minWriterSchema: Self.currentSchema, generation: planGen + 1, plan: generated),
            to: weeklyPlanFile
        )
        return generated
    }

    // MARK: - Weekly Plan

    func weeklyPlan() throws(TrainingFailure) -> WeeklyPlan {
        if let box: WeeklyPlanBox = try readBox(from: weeklyPlanFile) {
            return box.plan
        }
        let currentProfile = try profile()
        return WorkoutPlanEngine.generateWeeklyPlan(profile: currentProfile)
    }

    /// 用户确认 Diff 后应用操作至周计划，带 `expectedRevision` 乐观锁防并发覆盖。
    func applyPlanOperations(
        _ operations: [PlanOperation],
        expectedRevision: Int
    ) throws(TrainingFailure) -> WeeklyPlan {
        let currentBox: WeeklyPlanBox? = try readBox(from: weeklyPlanFile)
        let currentPlan = if let currentBox { currentBox.plan } else { try weeklyPlan() }
        guard currentPlan.revision == expectedRevision else {
            throw .staleRevision
        }
        let nextPlan = try WorkoutPlanEngine.apply(operations, to: currentPlan)
        let nextBox = WeeklyPlanBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: (currentBox?.generation ?? 0) + 1,
            plan: nextPlan
        )
        try writeBox(nextBox, to: weeklyPlanFile)
        return nextPlan
    }

    // MARK: - Workout Cart

    func cart() throws(TrainingFailure) -> TrainingCore.WorkoutCart {
        if let box: CartBox = try readBox(from: cartFile) {
            return box.cart
        }
        return TrainingCore.WorkoutCart()
    }

    /// 加入训练计划车：同动作重复点击默认返回 `.duplicateRequiresChoice` 避免误点重复。
    func addToCart(
        _ item: PlanExerciseItem,
        duplicatePolicy: DuplicateCartAddPolicy = .promptOnDuplicate
    ) throws(TrainingFailure) -> CartAddOutcome {
        try WorkoutPlanEngine.validate([.add(weekday: nil, item: item)])
        let currentBox: CartBox? = try readBox(from: cartFile)
        var currentCart = currentBox?.cart ?? TrainingCore.WorkoutCart()

        if let existingIndex = currentCart.items.firstIndex(where: { $0.exerciseID == item.exerciseID }) {
            switch duplicatePolicy {
            case .promptOnDuplicate:
                return .duplicateRequiresChoice(existingExerciseID: item.exerciseID)
            case .incrementSetsByOne:
                let nextSets = currentCart.items[existingIndex].targetSets + 1
                guard nextSets <= WorkoutPlanEngine.maxSafeSetsPerExercise else {
                    throw .invalidInput
                }
                currentCart.items[existingIndex].targetSets = nextSets
                currentCart.revision += 1
                try writeCart(currentCart, previousGeneration: currentBox?.generation ?? 0)
                return .incrementedExisting(currentCart)
            case .appendAsSeparateEntry:
                currentCart.items.append(item)
                currentCart.revision += 1
                try writeCart(currentCart, previousGeneration: currentBox?.generation ?? 0)
                return .added(currentCart)
            }
        }

        currentCart.items.append(item)
        currentCart.revision += 1
        try writeCart(currentCart, previousGeneration: currentBox?.generation ?? 0)
        return .added(currentCart)
    }

    /// 用户预览确认旁侧顾问建议后，将其应用到购物车。
    func applyCartOperations(
        _ operations: [PlanOperation],
        expectedRevision: Int
    ) throws(TrainingFailure) -> TrainingCore.WorkoutCart {
        let currentBox: CartBox? = try readBox(from: cartFile)
        let currentCart = currentBox?.cart ?? TrainingCore.WorkoutCart()
        guard currentCart.revision == expectedRevision else {
            throw .staleRevision
        }
        let nextCart = try WorkoutPlanEngine.apply(operations, to: currentCart)
        try writeCart(nextCart, previousGeneration: currentBox?.generation ?? 0)
        return nextCart
    }

    /// 将当前训练计划车保存到指定周计划日，并清空购物车草稿。
    func commitCartToWeekday(_ weekday: PlanWeekday, expectedPlanRevision: Int) throws(TrainingFailure) -> WeeklyPlan {
        let cartBox: CartBox? = try readBox(from: cartFile)
        let currentCart = cartBox?.cart ?? TrainingCore.WorkoutCart()
        guard !currentCart.items.isEmpty else { throw .invalidInput }

        let planBox: WeeklyPlanBox? = try readBox(from: weeklyPlanFile)
        var currentPlan = if let planBox { planBox.plan } else { try weeklyPlan() }
        guard currentPlan.revision == expectedPlanRevision else {
            throw .staleRevision
        }

        if let idx = currentPlan.days.firstIndex(where: { $0.weekday == weekday }) {
            currentPlan.days[idx].status = .pending
            if currentPlan.days[idx].title == "计划休息日" {
                currentPlan.days[idx].title = "自定义训练日"
            }
            currentPlan.days[idx].items = currentCart.items
        }
        currentPlan.revision += 1

        try writeBox(
            WeeklyPlanBox(
                schema: Self.currentSchema,
                minWriterSchema: Self.currentSchema,
                generation: (planBox?.generation ?? 0) + 1,
                plan: currentPlan
            ),
            to: weeklyPlanFile
        )

        var clearedCart = currentCart
        clearedCart.items = []
        clearedCart.targetWeekday = nil
        clearedCart.revision += 1
        try writeCart(clearedCart, previousGeneration: cartBox?.generation ?? 0)
        return currentPlan
    }

    /// 运行本机 Tier-1 实时旁侧顾问体检（100% 离线）。
    func inspectCurrentCart(
        highLoadZones48h: Set<AvatarMuscleZone> = [],
        unavailableEquipment: Set<EquipmentKind> = []
    ) throws(TrainingFailure) -> [PlanAdjustmentSuggestion] {
        let currentCart = try cart()
        let currentProfile = try profile()
        return PlanAdvisorEngine.inspect(
            items: currentCart.items,
            weekday: currentCart.targetWeekday,
            profile: currentProfile,
            highLoadZones48h: highLoadZones48h,
            unavailableEquipment: unavailableEquipment
        )
    }

    /// 整体替换购物车条目（供前端拖拽排序、组次微调后原子落盘）。
    @discardableResult
    func replaceCartItems(_ items: [PlanExerciseItem]) throws(TrainingFailure) -> TrainingCore.WorkoutCart {
        let currentBox: CartBox? = try readBox(from: cartFile)
        var nextCart = currentBox?.cart ?? TrainingCore.WorkoutCart()
        if !items.isEmpty {
            try WorkoutPlanEngine.validate(items.map { .add(weekday: nil, item: $0) })
        }
        nextCart.items = items
        nextCart.revision += 1
        try writeCart(nextCart, previousGeneration: currentBox?.generation ?? 0)
        return nextCart
    }

    /// 清空训练计划车草稿。
    @discardableResult
    func clearCart() throws(TrainingFailure) -> TrainingCore.WorkoutCart {
        try replaceCartItems([])
    }

    // MARK: - v3 训练目标与日历级排课（P0-3）

    /// 读取已确认保存的训练目标；未设置过时返回 `nil`（对齐 v3 `hasGoals` 语义，绝不虚构分母）。
    func trainingGoals() throws(TrainingFailure) -> TrainingGoalsRecord? {
        guard let box: TrainingGoalsBox = try readBox(from: goalsFile) else { return nil }
        guard box.goals.isValid else { throw .damagedStore }
        return box.goals
    }

    @discardableResult
    func saveTrainingGoals(_ goals: TrainingGoalsRecord) throws(TrainingFailure) -> TrainingGoalsRecord {
        guard goals.isValid else { throw .invalidInput }
        let existingGen: Int64 = (try readBox(from: goalsFile) as TrainingGoalsBox?)?.generation ?? 0
        let box = TrainingGoalsBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: existingGen + 1,
            goals: goals
        )
        try writeBox(box, to: goalsFile)
        return goals
    }

    /// 读取日历级排课账本（按公历 `"YYYY-MM-DD"` 索引）。
    func calendarSchedule() throws(TrainingFailure) -> WorkoutScheduleBook {
        guard let box: CalendarScheduleBox = try readBox(from: calendarScheduleFile) else {
            return WorkoutScheduleBook()
        }
        guard box.book.plans.allSatisfy({ key, plan in
            key == plan.localDate && plan.normalized() == plan
        }), box.book.removedDates.allSatisfy(CalendarDayPlan.isValidLocalDateKey) else {
            throw .damagedStore
        }
        return box.book
    }

    func calendarPlan(for localDate: String) throws(TrainingFailure) -> CalendarDayPlan? {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        return try calendarSchedule().plans[localDate]
    }

    func isDateExplicitlyCleared(_ localDate: String) throws(TrainingFailure) -> Bool {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        return try calendarSchedule().removedDates.contains(localDate)
    }

    /// 批量原子保存一天或多天日历排课（自动规范化、移除同日清空墓碑，不触碰历史已完成组）。
    @discardableResult
    func saveCalendarPlans(_ plans: [CalendarDayPlan]) throws(TrainingFailure) -> WorkoutScheduleBook {
        guard !plans.isEmpty else { throw .invalidInput }
        let normalizedPlans: [CalendarDayPlan] = try plans.map { draft throws(TrainingFailure) in
            guard let clean = draft.normalized() else { throw .invalidInput }
            return clean
        }

        let currentBox: CalendarScheduleBox? = try readBox(from: calendarScheduleFile)
        var book = try calendarSchedule()
        for plan in normalizedPlans {
            book.plans[plan.localDate] = plan
            book.removedDates.remove(plan.localDate)
        }
        book.revision += 1

        try writeBox(
            CalendarScheduleBox(
                schema: Self.currentSchema,
                minWriterSchema: Self.currentSchema,
                generation: (currentBox?.generation ?? 0) + 1,
                book: book
            ),
            to: calendarScheduleFile
        )
        return book
    }

    /// 清空指定日期排课并记录删除墓碑，防止默认分化排课回填。
    @discardableResult
    func clearCalendarPlan(for localDate: String) throws(TrainingFailure) -> WorkoutScheduleBook {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        let currentBox: CalendarScheduleBox? = try readBox(from: calendarScheduleFile)
        var book = try calendarSchedule()
        book.plans[localDate] = nil
        book.removedDates.insert(localDate)
        book.revision += 1

        try writeBox(
            CalendarScheduleBox(
                schema: Self.currentSchema,
                minWriterSchema: Self.currentSchema,
                generation: (currentBox?.generation ?? 0) + 1,
                book: book
            ),
            to: calendarScheduleFile
        )
        return book
    }

    /// 将当前计划车直接保存到指定具体日期（`YYYY-MM-DD`），并清空购物车草稿。
    @discardableResult
    func commitCartToDate(
        _ localDate: String,
        title: String = "",
        note: String = ""
    ) throws(TrainingFailure) -> WorkoutScheduleBook {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        let cartBox: CartBox? = try readBox(from: cartFile)
        let currentCart = cartBox?.cart ?? TrainingCore.WorkoutCart()
        guard !currentCart.items.isEmpty else { throw .invalidInput }

        let dayPlan = CalendarDayPlan(
            localDate: localDate,
            title: title,
            note: note,
            items: currentCart.items,
            isRestDay: false
        )
        let updatedBook = try saveCalendarPlans([dayPlan])

        var clearedCart = currentCart
        clearedCart.items = []
        clearedCart.targetWeekday = nil
        clearedCart.revision += 1
        try writeCart(clearedCart, previousGeneration: cartBox?.generation ?? 0)
        return updatedBook
    }

    // MARK: - Atomic Protected File Helpers

    private func writeCart(_ cart: TrainingCore.WorkoutCart, previousGeneration: Int64) throws(TrainingFailure) {
        let box = CartBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: previousGeneration + 1,
            cart: cart
        )
        try writeBox(box, to: cartFile)
    }

    private struct EnvelopeHeader: Decodable {
        let schema: Int
        let minWriterSchema: Int
        let generation: Int64
    }

    private func readBox<T: Decodable>(from url: URL) throws(TrainingFailure) -> T? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw .unavailable
        }

        guard let header = try? JSONDecoder().decode(EnvelopeHeader.self, from: data),
              header.schema == Self.currentSchema,
              header.minWriterSchema <= Self.currentSchema,
              header.generation >= 0,
              let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw .damagedStore
        }
        return value
    }

    private func writeBox<T: Encodable>(_ value: T, to url: URL) throws(TrainingFailure) {
        do {
            var directory = folder
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            try directory.setResourceValues(dirValues)

            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])

            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var target = url
            try target.setResourceValues(fileValues)
        } catch {
            throw .saveFailed
        }
    }
}
