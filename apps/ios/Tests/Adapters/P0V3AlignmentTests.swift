import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func localJournalAcceptsAllElevenV3ExercisesAndUpstreamFreeCatalog() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let journal = LocalJournal(folder: folder)
    for (_, backendID) in ExerciseCatalog.frontendExerciseIDMap {
        let draft = try await journal.manualDraft(exerciseID: backendID)
        let saved = try await journal.confirm(draft, reps: 10, expectedRevision: 0)
        #expect(saved.draft.exerciseID == backendID)
    }

    // 887 离线库任意动作亦可记组
    let freeDraft = try await journal.manualDraft(exerciseID: "Barbell_Curl")
    let savedFree = try await journal.confirm(freeDraft, reps: 8, expectedRevision: 0)
    #expect(savedFree.draft.exerciseID == "Barbell_Curl")

    // 未知动作依然严格拦截
    await #expect(throws: TrainingFailure.invalidInput) {
        _ = try await journal.manualDraft(exerciseID: "unknown_hallucinated_move")
    }

    let reopened = LocalJournal(folder: folder)
    let all = try await reopened.sets(in: DateInterval(start: .distantPast, end: .distantFuture))
    #expect(all.count == ExerciseCatalog.frontendExerciseIDMap.count + 1)
}

@Test func planStorePersistsCalendarScheduleGoalsAndCartCommitToDate() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store: any PhonePlanStore = LocalPlanStore(folder: folder)
    // 未设置前返回 nil（对齐 v3 hasGoals = false）
    #expect(try await store.trainingGoals() == nil)

    let goals = TrainingGoalsRecord(
        dailyActiveKcalGoal: 550,
        weeklyDaysGoal: 4,
        splitCycle: TrainingSplitKind.five.stages,
        cycleStartDate: "2026-12-14"
    )
    _ = try await store.saveTrainingGoals(goals)
    #expect(try await store.trainingGoals() == goals)

    // 购物车提交至具体公历日期
    _ = try await store.addToCart(PlanExerciseItem(exerciseID: "push_up", targetSets: 3, targetRepsMin: 12, targetRepsMax: 12), duplicatePolicy: .promptOnDuplicate)
    let afterCommit = try await store.commitCartToDate("2026-12-20", title: "胸部训练", note: "控制离心")
    #expect(afterCommit.plans["2026-12-20"]?.items.first?.exerciseID == "push_up")
    #expect(try await store.cart().items.isEmpty)

    // 显式清空单日保留删除墓碑
    _ = try await store.clearCalendarPlan(for: "2026-12-20")
    #expect(try await store.calendarPlan(for: "2026-12-20") == nil)
    #expect(try await store.isDateExplicitlyCleared("2026-12-20"))

    let reopened = LocalPlanStore(folder: folder)
    #expect(try await reopened.trainingGoals() == goals)
    #expect(try await reopened.isDateExplicitlyCleared("2026-12-20"))
}

@Test func nutritionStoreSupportsFlexibleMacrosMealPhotosWaterUndoHydrationPlanAndShoppingChecks() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store: any PhoneNutritionStore = LocalNutritionStore(folder: folder)
    let today = "2026-12-19"

    // 初始饮水计划与热量目标为 nil
    #expect(try await store.hydrationPlan() == nil)
    #expect(try await store.dailyCalorieGoal() == nil)

    try await store.setDailyCalorieGoal(2100)
    let hPlan = try #require(HydrationPlanRecord(goalMilliliters: 2200, reminderMinutes: [540, 720, 960]))
    try await store.saveHydrationPlan(hPlan)

    // 纯照片/纯文字记餐（宏量全空）+ 4 张照片落盘，第 5 张被拦截
    let samplePhoto = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02])
    await #expect(throws: TrainingFailure.invalidInput) {
        _ = try await store.confirmFlexibleFoodEntry(
            id: UUID(),
            localDate: today,
            slot: .lunch,
            title: "拍照餐",
            recipeID: nil,
            grams: 200,
            baseWeightGrams: 100,
            macros: OptionalNutritionMacros(),
            photoDataList: Array(repeating: samplePhoto, count: 5),
            expectedRevision: 0
        )
    }

    let photoMeal = try await store.confirmFlexibleFoodEntry(
        id: UUID(),
        localDate: today,
        slot: .lunch,
        title: "自制鸡胸沙拉",
        recipeID: nil,
        grams: 250,
        baseWeightGrams: 100,
        macros: OptionalNutritionMacros(),
        photoDataList: [samplePhoto, samplePhoto],
        expectedRevision: 0
    )
    #expect(photoMeal.photoFileNames.count == 2)
    #expect(try await store.loadMealPhotoData(fileName: photoMeal.photoFileNames[0]) == samplePhoto)

    let optSummary = try await store.optionalDailySummary(for: today)
    #expect(optSummary.hasIncompleteMacros)
    #expect(optSummary.totalKcal == nil)
    #expect(optSummary.dailyCalorieGoal == 2100)

    // 删除记录时同步清理餐食照片
    try await store.deleteFoodEntry(id: photoMeal.id, expectedRevision: photoMeal.revision)
    #expect(try await store.loadMealPhotoData(fileName: photoMeal.photoFileNames[0]) == nil)

    // 饮水记录 + 撤回最后一次
    _ = try await store.logWater(localDate: today, milliliters: 250, recordedAt: Date(timeIntervalSince1970: 1_700_000_000))
    _ = try await store.logWater(localDate: today, milliliters: 500, recordedAt: Date(timeIntervalSince1970: 1_700_000_600))
    let undone = try await store.undoLastWater(for: today)
    #expect(undone?.milliliters == 500)
    #expect(try await store.dailySummary(for: today).totalWaterMilliliters == 250)

    // 排餐支持 6 人份、单步撤销与采购清单勾选
    let planned = try await store.schedulePlannedMeal(localDate: today, slot: .dinner, recipeID: "lu_01_chicken_rice_broccoli", servings: 6.0)
    let list = try await store.shoppingList(forDates: [today])
    let firstKey = try #require(list.first?.key)
    try await store.setShoppingItemChecked(firstKey, checked: true)
    #expect(try await store.checkedShoppingKeys().contains(firstKey))
    #expect(try await store.canUndoPlanChange())
    #expect(try await store.undoLastPlanChange())
    #expect(try await store.plannedMeals().isEmpty)
    #expect(try await store.checkedShoppingKeys().isEmpty)
    _ = planned
}

@Test func accountNamespaceIsolatesGuestAndMultipleAccountsAcrossStores() async throws {
    let base = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: base) }

    let guestRoot = AccountNamespace.guest.resolvedRoot(under: base)
    let aliceRoot = AccountNamespace.account("Alice+Test@Example.com").resolvedRoot(under: base)
    let bobRoot = AccountNamespace.account("bob@example.com").resolvedRoot(under: base)

    #expect(guestRoot == base)
    #expect(aliceRoot != guestRoot)
    #expect(aliceRoot != bobRoot)

    let guestJournal = LocalJournal(folder: guestRoot.appending(path: "Journal"))
    let aliceJournal = LocalJournal(folder: aliceRoot.appending(path: "Journal"))

    let guestDraft = try await guestJournal.manualDraft(exerciseID: "bodyweight-squat")
    _ = try await guestJournal.confirm(guestDraft, reps: 10, expectedRevision: 0)

    let aliceDraft = try await aliceJournal.manualDraft(exerciseID: "push_up")
    _ = try await aliceJournal.confirm(aliceDraft, reps: 15, expectedRevision: 0)

    let allInterval = DateInterval(start: .distantPast, end: .distantFuture)
    let guestSets = try await guestJournal.sets(in: allInterval)
    let aliceSets = try await aliceJournal.sets(in: allInterval)
    #expect(guestSets.count == 1 && guestSets[0].draft.exerciseID == "bodyweight-squat")
    #expect(aliceSets.count == 1 && aliceSets[0].draft.exerciseID == "push_up")

    // 成就陈列模式（automatic vs custom）持久化校验
    let achStore: any PhoneAchievementStore = LocalAchievementStore(folder: aliceRoot.appending(path: "Achievements"))
    let acctKey = AccountNamespace.account("Alice+Test@Example.com").storageAccountKey
    _ = try await achStore.sync(
        accountID: acctKey,
        workouts: [AchievementWorkoutSample(sourceID: UUID(), performedAt: .now, durationSeconds: 600)],
        exercises: [],
        timeZone: .current
    )
    try await achStore.setBadgeDisplayMode(.custom([.badge01]), accountID: acctKey)
    #expect(try await achStore.state(for: acctKey).badgeDisplayMode == .custom([.badge01]))
    try await achStore.setBadgeDisplayMode(.automatic, accountID: acctKey)
    #expect(try await achStore.state(for: acctKey).badgeDisplayMode == .automatic)
}
