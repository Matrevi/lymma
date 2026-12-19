import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private func testCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    return cal
}

@Test func monthGridStartsOnMondayAndHandlesShortMonths() throws {
    let cal = testCalendar()
    let january = try #require(cal.date(from: DateComponents(year: 2024, month: 1, day: 31)))
    let february = SportDates.shift(january, months: 1, calendar: cal)
    #expect(cal.component(.day, from: february) == 29)
    #expect(SportDates.month(february, calendar: cal).compactMap { $0 }.count == 29)
    let march = SportDates.shift(january, months: 2, calendar: cal)
    let grid = SportDates.month(march, calendar: cal)
    #expect(grid.count == 35)
    #expect(grid.prefix(4).allSatisfy { $0 == nil })
    #expect(grid.compactMap { $0 }.map { cal.component(.day, from: $0) } == Array(1...31))
    let december = SportDates.shift(january, months: -1, calendar: cal)
    #expect(cal.component(.year, from: december) == 2023)
    let sixWeeks = SportDates.shift(january, months: 8, calendar: cal)
    #expect(SportDates.month(sixWeeks, calendar: cal).count == 42)
    #expect(SportDates.month(january, calendar: cal).first! != nil)
}

@MainActor @Test func calendarKeepsConfirmedEditsOnlyAndHandlesRemoval() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let date = Date.now
    let other = Calendar.current.date(byAdding: .day, value: 2, to: date)!
    let row = PlanEntry(exercise: .row, sets: 4, reps: 10)
    let plan = DayPlan(title: "拉力训练", note: "健身房", entries: [row])
    let session = FrontendSession(defaults: defaults)
    #expect(session.saveSchedule([date: plan, other: .rest]))
    let restored = FrontendSession(defaults: defaults)
    #expect(restored.dayPlan(date, focus: .legs) == plan)
    #expect(restored.dayPlan(date, focus: .legs)?.entries == [row])
    #expect(restored.dayPlan(other, focus: .legs)?.isRest == true)
    let suggestions = SportDates.proposals(for: date, goals: TrainingGoals(), starting: .back)
    #expect(suggestions.count == 7)
    #expect(suggestions.filter { !$0.plan.isRest }.count == 3)
    #expect(restored.saveSchedule([other: DayPlan(title: "游泳")]))
    #expect(restored.dayPlan(date, focus: .arms) == plan)
    #expect(restored.clearDay(other))
    #expect(FrontendSession(defaults: defaults).dayPlan(other, focus: .arms) == nil)
    #expect(!restored.saveSchedule([date: DayPlan(title: "  ")]))
    #expect(restored.dayPlan(date, focus: .legs) == plan)
    defaults.set(Data([0, 1]), forKey: WorkoutSchedule.key)
    let broken = FrontendSession(defaults: defaults)
    #expect(!broken.saveSchedule([date: .rest]))
    #expect(defaults.data(forKey: WorkoutSchedule.key) == Data([0, 1]))
}

@Test func sportTrendsSeparateConfirmedRecordsFromFixtures() throws {
    let cal = testCalendar()
    let now = try #require(cal.date(from: DateComponents(year: 2025, month: 3, day: 12, hour: 13)))
    let original = UUID()
    func entry(_ offset: Int, reps: Int, id: UUID = UUID(), revision: Int = 1) -> SavedSet {
        let day = cal.date(byAdding: .day, value: offset, to: now)!
        let draft = SetDraft(setID: id, sessionID: nil, exerciseID: "row", exerciseVersion: 1,
                             finishedAt: day, detectedReps: 8)
        return SavedSet(draft: draft, confirmedReps: reps, revision: revision, restUntil: nil)
    }
    let rows = [entry(-1, reps: 7, id: original), entry(-1, reps: 8, id: original, revision: 2),
                entry(-1, reps: 5), entry(-6, reps: 6), entry(-7, reps: 12),
                entry(-2, reps: 0), entry(1, reps: 80)]
    let history = SportHistory(today: now, records: rows, calendar: cal, fixtures: false)
    #expect(!history.hasNoTraining(days: 7))
    #expect(SportHistory(today: now, records: [], calendar: cal, fixtures: false).hasNoTraining(days: 7))
    #expect(!SportHistory(today: now, records: nil, calendar: cal, fixtures: false).hasNoTraining(days: 7))
    #expect(history.points(.reps, days: 7).compactMap(\.value).reduce(0, +) == 19)
    #expect(history.points(.days, days: 7).compactMap(\.value).reduce(0, +) == 2)
    #expect(history.points(.days, days: 90).compactMap(\.value).reduce(0, +) == 3)
    #expect(history.points(.duration, days: 30).allSatisfy { $0.value == nil })
    #expect(history.points(.weight, days: 7).allSatisfy { $0.value == nil })
    #expect(history.muscles(days: 7).isEmpty)
    let sample = SportHistory(today: now, records: nil, calendar: cal, fixtures: true)
    #expect(sample.points(.days, days: 7).allSatisfy { $0.value == nil })
    #expect(sample.points(.duration, days: 7).compactMap(\.value).reduce(0, +) == 226)
    #expect(sample.points(.weight, days: 90).count == 90)
    #expect(sample.points(.volume, days: 90).count == 13)
    #expect(sample.points(.fat, days: 7).last?.date == cal.startOfDay(for: now))
    #expect(sample.muscles(days: 7).allSatisfy { $0.sets > 0 })
}

@MainActor @Test func agentCalendarCardSyncsToCalendarUIAndTwoWayPlanStore() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "lymma-cal-sync-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let journal = LocalJournal(folder: dir.appending(path: "Journal"))
    let planStore = LocalPlanStore(folder: dir.appending(path: "Plans"))
    let nutritionStore = LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
    let agentStore = LocalAgentStore(folder: dir.appending(path: "Agent"), accountKey: "acct-sync")
    let agent = CloudAgentAdapter(
        accountKey: "acct-sync",
        journal: journal,
        planStore: planStore,
        nutritionStore: nutritionStore,
        store: agentStore,
        transport: OfflineAgentTransport()
    )

    let session = FrontendSession(
        defaults: defaults,
        conversationFolder: dir.appending(path: "Conv"),
        personalAgent: agent,
        planStore: planStore
    )

    let cal = SportDates.calendar
    let day1 = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 20)))
    let day2 = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 21)))
    let key1 = SportDates.key(day1)
    let key2 = SportDates.key(day2)

    let card = AgentDecisionCard(
        accountKey: "acct-sync",
        kind: .calendarPlan,
        sourceMode: .cloudPersonalized,
        title: "墨驰两日排期",
        rationale: "力量与恢复结合",
        actionLabel: "确认写入日历",
        expectedCalendarRevision: 0,
        calendarPlans: [
            CalendarDayPlan(
                localDate: key1,
                title: "背腿综合训练",
                note: "控制节奏",
                items: [
                    PlanExerciseItem(exerciseID: "single_arm_dumbbell_row", targetSets: 4, targetRepsMin: 8, targetRepsMax: 10),
                    PlanExerciseItem(exerciseID: "bodyweight-squat", targetSets: 3, targetRepsMin: 10, targetRepsMax: 12),
                    PlanExerciseItem(exerciseID: "plank", targetSets: 3, targetRepsMin: 30, targetRepsMax: 45)
                ]
            ),
            CalendarDayPlan.restDay(localDate: key2, note: "拉伸放松")
        ]
    )

    // 1. Agent 确认卡片落盘并实时同步至日历 UI
    let outcome = try await agent.applyCard(card)
    guard case .appliedCalendarSchedule(let book) = outcome else {
        Issue.record("预期返回 .appliedCalendarSchedule")
        return
    }
    session.applyCalendarBook(book)

    let uiPlan1 = try #require(session.dayPlan(day1, today: day1, focus: nil))
    #expect(uiPlan1.title == "背腿综合训练")
    #expect(uiPlan1.entries.map(\.exercise) == [.row, .squat])
    #expect(uiPlan1.entries[0].sets == 4 && uiPlan1.entries[0].reps == 10)
    #expect(uiPlan1.note.contains("控制节奏"))
    #expect(uiPlan1.note.contains("扩展动作"))

    let uiPlan2 = try #require(session.dayPlan(day2, today: day1, focus: nil))
    #expect(uiPlan2.isRest == true)

    // 2. 新建会话无 UserDefaults 时，可从 LocalPlanStore 完整恢复日历排课
    let freshSession = FrontendSession(defaults: nil, planStore: planStore)
    await freshSession.reloadCalendarFromPlanStore()
    #expect(freshSession.dayPlan(day1, today: day1, focus: nil)?.title == "背腿综合训练")
    #expect(freshSession.dayPlan(day2, today: day1, focus: nil)?.isRest == true)
}
