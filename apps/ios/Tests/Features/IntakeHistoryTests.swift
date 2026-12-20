import SwiftUI
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor struct IntakeHistoryTests {
    private let day = Date(timeIntervalSince1970: 1_797_739_200)

    @Test func waterUsesVisibleStartAndUndoOnlyRemovesTodaysDrinks() throws {
        let session = FrontendSession()
        func snapshot() -> HealthDiary { HealthDiary(today: day, session: session, records: []) }
        let days = snapshot().series(30, ending: day)
        #expect(days.compactMap(\.water).count == 28)
        #expect(days.suffix(7).compactMap(\.water) == [1750, 2000, 1500, 2250, 1750, 2000, 1250])
        #expect(days.allSatisfy { $0.water == snapshot().intakeHistory.water(on: $0.date) })
        #expect(!session.food.hydration.hasDrink(on: day))
        #expect(session.food.hydration.amount(on: day) == 0 && session.food.entries.isEmpty)
        let next = try #require(SportDates.calendar.date(byAdding: .day, value: 1, to: day))
        #expect(snapshot().day(next).water == nil)
        session.food.addWater(250, today: day)
        #expect(snapshot().day(day).water == 1500)
        #expect(session.food.hydration.amount(on: day) == 250)
        session.food.addWater(500, today: day)
        #expect(snapshot().day(day).water == 2000)
        let tomorrow = HealthDiary(today: next, session: session, records: [])
        #expect(tomorrow.day(next).water == 1250 && tomorrow.day(day).water == 2000)
        session.food.undoDrink(on: next)
        #expect(snapshot().day(day).water == 2000)
        session.food.undoDrink(on: day)
        #expect(snapshot().day(day).water == 1500)
        session.food.undoDrink(on: day)
        session.food.undoDrink(on: day)
        #expect(snapshot().day(day).water == 1250 && snapshot().day(day).intake == 2000)
        #expect(!session.food.hydration.hasDrink(on: day))
        let preview = FrontendSession(previewContent: true)
        let now = Date.now
        preview.food.addWater(250, today: now)
        #expect(preview.food.hydration.reading(on: now, endingAt: now) == 1500)
    }

    @Test func savedWaterWinsPerDateWithoutWritingTheDisplayHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalNutritionStore(folder: directory)
        let session = FrontendSession(nutritionStore: store)
        let key = SportDates.key(day)
        let yesterday = try #require(SportDates.calendar.date(byAdding: .day, value: -1, to: day))
        let keys = Set(TrainingAnalyticsEngine.windowDateKeys(endingAt: key, count: 28))
        func water(_ date: Date) -> Int? {
            HealthDiary(today: day, session: session, records: []).day(date).water
        }
        #expect(water(day) == nil)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(water(day) == 1250 && water(yesterday) == 2000)
        #expect(try await store.waterEntries(in: keys).isEmpty)
        _ = try await store.logWater(localDate: key, milliliters: 150, recordedAt: day)
        _ = try await store.logWater(localDate: key, milliliters: 250, recordedAt: day)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(water(day) == 400 && water(yesterday) == 2000)
        #expect(!session.food.hydration.hasDrink(on: day))
        session.food.addWater(250, today: day)
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(water(day) == 650)
        session.food.undoDrink(on: day)
        #expect(water(day) == 400)
        #expect(try await store.waterEntries(in: keys).count == 2)
        try Data("bad".utf8).write(to: directory.appending(path: "nutrition.json"))
        await session.reloadMealsFromNutritionStore(today: day)
        #expect(water(day) == 400 && water(yesterday) == nil)
        session.food.addWater(250, today: yesterday)
        #expect(water(yesterday) == 250)
        session.food.undoDrink(on: yesterday)
        #expect(water(yesterday) == nil)
        session.food.restoreWater([])
        #expect(water(yesterday) == 2000)
    }

    @Test func captureWaterPlanAndCalendar() async throws {
        let session = FrontendSession()
        session.food.addWater(250, today: day)
        let plan = NavigationStack {
            HydrationPlanEditor(plan: session.waterPlan, today: day)
        }.environment(session)
        try await IsolatedPhoneLayout.capture(plan, "Health-WaterPlan", height: 880, waitForComposition: true)
        let calendar = NavigationStack {
            SportCalendarView(date: day, today: day, records: [], focus: nil)
        }.environment(session)
        try await IsolatedPhoneLayout.capture(calendar, "Health-WaterCalendar", height: 1220, waitForComposition: true)
    }

    @Test func dayTotalsUseEachMealOnceAndNeverWriteImportedEntries() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalNutritionStore(folder: directory)
        let session = FrontendSession(nutritionStore: store)
        let key = SportDates.key(day)
        let days = TrainingAnalyticsEngine.windowDateKeys(endingAt: key, count: 28)
        let values = IntakeHistory.imported(endingAt: key)
        #expect(values.count == 28 && values[days[27]] == 2000)
        #expect(days.suffix(7).compactMap { values[$0] } == [1960, 2040, 1970, 2030, 1950, 2050, 2000])
        await session.reloadMealsFromNutritionStore(today: day)
        let diary = HealthDiary(today: day, session: session, records: [])
        let month = diary.series(30, ending: day)
        #expect(month.compactMap(\.intake).count == 28 && month[0].intake == nil)
        for item in month.suffix(28) {
            let reading = diary.intakeHistory.day(item.date)
            #expect(!item.hasMeal && reading.portions.count == 4)
            #expect(reading.portions.reduce(0) { $0 + (Int($1.amount.energy) ?? 0) } == item.intake)
        }
        #expect(session.food.entries.isEmpty && session.food.total.kcal == 0)
        #expect(try await store.foodEntries(in: Set(days)).isEmpty)
        let kcal = OptionalNutritionMacros(proteinGrams: nil, carbsGrams: nil, fatGrams: nil, kcal: 290)
        _ = try await store.confirmFlexibleFoodEntry(id: UUID(), localDate: days[26], slot: .breakfast, title: "燕麦",
            recipeID: nil, grams: 150, baseWeightGrams: 100, macros: kcal, photoDataList: [], expectedRevision: 0)
        let blank = OptionalNutritionMacros(proteinGrams: nil, carbsGrams: nil, fatGrams: nil, kcal: nil)
        _ = try await store.confirmFlexibleFoodEntry(id: UUID(), localDate: days[25], slot: .lunch, title: "午餐",
            recipeID: nil, grams: 100, baseWeightGrams: 100, macros: blank, photoDataList: [], expectedRevision: 0)
        await session.reloadMealsFromNutritionStore(today: day)
        await session.reloadMealsFromNutritionStore(today: day)
        let updated = HealthDiary(today: day, session: session, records: []).series(7, ending: day)
        #expect(session.food.entries.count == 2 && updated[5].intake == 435)
        #expect(updated[4].intake == 1950 && !updated[4].incomplete && updated[4].hasMeal)
        let recent = await IntakeHistory.load(endingAt: key, nutritionStore: store)
        #expect(recent == updated.compactMap(\.intake).map(Double.init))
        #expect(try await store.foodEntries(in: Set(days)).count == 2)
        #expect(HealthMetrics.intakeRoute(for: day, isToday: true) == .meals)
        #expect(HealthMetrics.intakeRoute(for: updated[5].date, isToday: false) == .mealDay(updated[5].date))
    }

    @Test func emptyCalorieNotesKeepEditableItemsAndFourIndependentMeals() throws {
        var food = MealDiary()
        func reading(_ date: Date) -> IntakeHistory.Day {
            IntakeHistory(endingAt: day, food: food).day(date)
        }
        var note = MealEntry(slot: .lunch)
        note.name = "手写午餐"
        note.recordedAt = day
        food.save(note)
        var photo = MealEntry(slot: .dinner)
        photo.photos = [MealAttachment(data: Data([1, 2, 3]))]
        photo.recordedAt = day
        food.save(photo)
        let result = reading(day)
        #expect(result.hasMeal && !result.incomplete && result.total.kcal == 2000)
        #expect(result.portions.count == 6)
        #expect(result.independentPortions.count == 4)
        #expect(result.independentPortions.compactMap(\.amount.kcal).reduce(0, +) == 2000)
        #expect(result.portions.filter { $0.amount.kcal == nil }.map(\.name) == ["手写午餐", "餐食照片"])
        #expect(food.entries.count == 2 && food.entries.allSatisfy { $0.base.kcal == nil })
        #expect(food.entries.last?.photos.first?.id == photo.photos.first?.id)
        note.base.kcal = 0
        food.save(note)
        #expect(reading(day).total.kcal == 0 && reading(day).independentPortions.isEmpty)
        #expect(reading(day).incomplete && reading(day).portions.count == 2)
        note.base.kcal = 510
        food.save(note)
        #expect(reading(day).total.kcal == 510 && reading(day).independentPortions.isEmpty)
        food.remove(note.id)
        #expect(reading(day).total.kcal == 2000 && reading(day).portions.count == 5)
        let older = try #require(SportDates.calendar.date(byAdding: .day, value: -28, to: day))
        photo.recordedAt = older
        food.save(photo)
        #expect(reading(older).hasMeal && reading(older).total.kcal == nil)
        #expect(reading(older).independentPortions.isEmpty && reading(older).portions.count == 1)
        #expect(!reading(day).hasMeal && reading(day).independentPortions.count == 4)
    }

    @Test func storedNotesAndZeroKcalMatchHealthAndPlateauWithoutWritingMeals() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LocalNutritionStore(folder: folder)
        let key = SportDates.key(day)
        let days = TrainingAnalyticsEngine.windowDateKeys(endingAt: key, count: 7)
        _ = try await store.confirmFlexibleFoodEntry(localDate: key, slot: .lunch, title: "手写午餐")
        _ = try await store.confirmFlexibleFoodEntry(localDate: days[5], slot: .lunch, title: "无糖茶",
                                                      macros: .init(kcal: 0))
        _ = try await store.confirmFlexibleFoodEntry(localDate: days[4], slot: .lunch, title: "米饭",
                                                      macros: .init(kcal: 220))
        _ = try await store.confirmFlexibleFoodEntry(localDate: days[4], slot: .dinner, title: "晚间餐食")
        let session = FrontendSession(nutritionStore: store)
        await session.reloadMealsFromNutritionStore(today: day)
        let diary = HealthDiary(today: day, session: session, records: [])
        let recent = diary.series(7, ending: day)
        #expect(recent.compactMap(\.intake) == [1960, 2040, 1970, 2030, 220, 0, 2000])
        #expect(recent[4].incomplete && !recent[5].incomplete && !recent[6].incomplete)
        let projected = await IntakeHistory.load(endingAt: key, nutritionStore: store)
        #expect(projected == recent.compactMap(\.intake).map(Double.init))
        let trend = await FatLossTrend.load(endingAt: key,
            bodyMetricsStore: LocalBodyMetricsStore(folder: folder.appending(path: "Body")),
            nutritionStore: store, activeTrainingDaysLast14: 0)
        #expect(trend?.trackedIntakeDaysLast7 == 7)
        #expect(try await store.optionalDailySummary(for: key).totalKcal == nil)
        #expect(try await store.foodEntries(in: Set(days)).count == 4)
        #expect(session.food.entries.count == 4)
        let calendar = NavigationStack {
            SportCalendarView(date: day, today: day, records: [], focus: nil)
        }.environment(session)
        try await IsolatedPhoneLayout.capture(calendar, "Health-IntakeNoteCalendar", height: 1300,
                                              waitForComposition: true)
        let detail = NavigationStack { IntakeDayView(date: day, today: day) }.environment(session)
        try await IsolatedPhoneLayout.capture(detail, "Health-IntakeNoteHistory", height: 980, waitForComposition: true)
        try Data("bad".utf8).write(to: folder.appending(path: "nutrition.json"))
        await session.reloadMealsFromNutritionStore(today: day)
        let damaged = IntakeHistory(endingAt: day, food: session.food).day(day)
        #expect(damaged.hasMeal && damaged.total.kcal == nil && damaged.independentPortions.isEmpty)
        #expect(await IntakeHistory.load(endingAt: key, nutritionStore: store).isEmpty)
    }

    @Test func retainsHistoricalServingSizesAndSkipsUnreadableDays() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalNutritionStore(folder: directory)
        let key = SportDates.key(day)
        let record = try await store.confirmFlexibleFoodEntry(id: UUID(), localDate: key, slot: .lunch, title: "自选午餐",
            recipeID: nil, grams: 300, baseWeightGrams: 200, macros: .init(kcal: 260), photoDataList: [], expectedRevision: 0)
        #expect(MealEntry(record: record).amount.energy == "390")
        let session = FrontendSession(nutritionStore: store)
        await session.reloadMealsFromNutritionStore(today: day)
        let known = IntakeHistory(endingAt: day, food: session.food)
        #expect(known.day(day).total.energy == "390")
        try Data("bad".utf8).write(to: directory.appending(path: "nutrition.json"))
        await session.reloadMealsFromNutritionStore(today: day)
        let previous = SportDates.calendar.date(byAdding: .day, value: -1, to: day)!
        let history = IntakeHistory(endingAt: day, food: session.food)
        #expect(history.day(previous).total.kcal == nil)
        #expect(history.day(day).total.energy == "390")
        #expect(await IntakeHistory.load(endingAt: key, nutritionStore: store).isEmpty)
    }

    @Test func analysisEvidenceRequiresAToolResult() async throws {
        func trace(_ name: String = "analyze_fat_loss_plateau", id: String = "test-run") -> AgentToolTrace {
            AgentToolTrace(name: name, callId: id, invokedBy: "model", plateauStatus: "suspected_plateau",
                           calorieBalanceBand: "near_maintenance", recommendation: "review_portions",
                           trackedBodyDaysLast28: 28, activeTrainingDaysLast14: 6, trackedIntakeDaysLast7: 7)
        }
        let question = MochiConversation.plateauPrompt
        let reply = "最近两周体重变化不大。"
        let chat = MochiConversation()
        let identifier = UUID()
        func refresh(_ receipt: AgentToolTrace?) {
            let turn = LANConnection.History.Turn(runId: identifier.uuidString, messageID: identifier, at: day,
                inputKind: "text", question: question, reply: reply, sourceMode: .cloudPersonalized, toolTrace: receipt)
            chat.mergeCloudHistory(.init(revision: 1, turns: [turn]))
        }
        for invalid: AgentToolTrace? in [nil, trace("other"), trace(id: " ")] {
            refresh(invalid)
            #expect(chat.messages.last?.plateauResult == nil)
        }
        refresh(trace())
        let answer = try #require(chat.messages.last)
        #expect(answer.displayText == reply && answer.plateauResult == trace())
        #expect(chat.messages.first?.plateauResult == nil && chat.cards(for: answer).isEmpty)
        #expect(MochiMessage(kind: .typed, text: question, toolTrace: trace()).plateauResult == nil)
        let restored = try JSONDecoder().decode(MochiMessage.self, from: JSONEncoder().encode(answer))
        #expect(restored.plateauResult == trace())
        let panel = PlateauAnalysisResult(trace: trace()).padding(16).background(Palette.homeCanvas)
        try await IsolatedPhoneLayout.capture(panel.environment(\.dynamicTypeSize, .xxLarge), "Mochi-PlateauResult", height: 380)
    }

    @Test func captureDailyCaloriesAndBodyFat() async throws {
        let session = FrontendSession()
        let diary = HealthDiary(today: day, session: session, records: [])
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalBodyMetricsStore(folder: directory.appending(path: "Body"))
        let nutrition = LocalNutritionStore(folder: directory.appending(path: "Food"))
        try await store.saveBodyFatPercent(20.5, for: SportDates.key(day))
        let loaded = await FatLossTrend.load(endingAt: SportDates.key(day), bodyMetricsStore: store,
                                             nutritionStore: nutrition, activeTrainingDaysLast14: 0)
        let trendData = try #require(loaded)
        let history = SportHistory(today: day, records: [], fixtures: false, fatLossTrend: trendData)
        #expect(history.points(.fat, days: 7).compactMap(\.value).count == 7)
        #expect(history.points(.fat, days: 30).last?.value == 20.5)
        let detail = BodyTrendDetail(metric: .fat, history: history, today: day, days: 30)
        #expect(history.points(.fat, days: 30).compactMap(\.value).count == 28)
        try await IsolatedPhoneLayout.capture(detail, "Health-FatHistory", height: 1100)
        let food = NavigationStack {
            NutritionView(inProfile: true, today: day)
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await IsolatedPhoneLayout.capture(food, "Health-Nutrition", height: 1070, waitForComposition: true)
        let previous = diary.series(7, ending: day)[5].date
        let daily = NavigationStack {
            IntakeDayView(date: previous, today: day)
        }.environment(session)
        try await IsolatedPhoneLayout.capture(daily, "Health-IntakeDay", height: 900)
        let chartSession = FrontendSession(previewContent: true)
        chartSession.food = MealDiary()
        let trend = NavigationStack {
            HealthTrendsView(diary: diary, end: day, today: day, records: [])
        }.environment(chartSession)
        try await IsolatedPhoneLayout.capture(trend, "Health-IntakeTrend", height: 1600, waitForComposition: true)
    }
}
