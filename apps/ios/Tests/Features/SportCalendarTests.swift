import Foundation
import Testing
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
