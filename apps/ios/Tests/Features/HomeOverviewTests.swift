import Foundation
import Testing
@testable import LymmaPhone

private func homeSet(_ date: Date, exercise: String = "row") -> SavedSet {
    let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: exercise, exerciseVersion: 1,
                         finishedAt: date, detectedReps: 7)
    return SavedSet(draft: draft, confirmedReps: 8, revision: 1, restUntil: nil)
}

@Test func homeDateUsesLocalDayAndWeekday() throws {
    let china = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    let utc = try #require(TimeZone(secondsFromGMT: 0))
    let midnight = try Date("2026-12-31T16:00:00Z", strategy: .iso8601)
    #expect(TrainingDates.homeLabel(midnight.addingTimeInterval(-1), timeZone: china) == "12月31日 周四")
    #expect(TrainingDates.homeLabel(midnight, timeZone: china) == "1月1日 周五")
    #expect(TrainingDates.homeLabel(midnight, timeZone: utc) == "12月31日 周四")
}

@Test func dailyEnergyUsesOnlyCalories() {
    #expect(EnergyProgress(consumed: 335, goal: 500).percent == 67)
    #expect(EnergyProgress(consumed: 335, goal: 670).percent == 50)
    #expect(EnergyProgress(consumed: nil, goal: 500).fraction == nil)
    #expect(EnergyProgress(consumed: 0, goal: 500).percent == 0)
    #expect(EnergyProgress(consumed: 120, goal: 0).fraction == nil)
    let over = EnergyProgress(consumed: 670, goal: 500)
    #expect(over.fraction == 1 && over.consumed == 670)
    #expect(EnergyProgress.parse("0", allowZero: false) == nil)
    #expect(EnergyProgress.parse("0", allowZero: true) == 0)
    #expect(EnergyProgress.parse("-5", allowZero: true) == nil)
    #expect(EnergyProgress.parse("1.5", allowZero: false) == nil)
}

@Test func weekStageOnlyAdvancesOnNewTrainingDays() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12)))
    let monday = TrainingDates.week(day, calendar: calendar).start
    let rows = [homeSet(monday.addingTimeInterval(-1)), homeSet(monday), homeSet(day), homeSet(day)]
    let progress = WeekProgress(rows, on: day, calendar: calendar)
    #expect(progress.days == 2)
    #expect(progress.weekdays.map(\.title).joined() == "一二三四五六日")
    #expect(progress.weekdays.filter(\.trained).map(\.title) == ["一", "五"])
    #expect(progress.weekdays.filter(\.isToday).map(\.title) == ["五"])
    #expect(progress.focus == .backAndArms)
    let nextDay = WeekProgress(rows, on: day.addingTimeInterval(86400), calendar: calendar)
    #expect(nextDay.focus == .legs)
    let nextWeek = WeekProgress(rows, on: monday.addingTimeInterval(7 * 86400), calendar: calendar)
    #expect(nextWeek.days == 0 && nextWeek.focus == nextDay.focus)
    #expect(nextWeek.weekdays.first?.isToday == true)
    let sunday = monday.addingTimeInterval(6 * 86400)
    let preview = WeekProgress(rows + [homeSet(sunday)], on: day, calendar: calendar)
    #expect(preview.days == 2 && preview.weekdays.last?.trained == false)
    let finished = WeekProgress(rows + [homeSet(sunday)], on: sunday, calendar: calendar)
    #expect(finished.days == 3 && finished.weekdays.last?.isToday == true)
    #expect(finished.weekdays.last?.trained == true)
    let goals = TrainingGoals(cycle: [.shoulders, .arms, .legs, .chest, .back], start: day)
    let reset = WeekProgress(rows, on: day, goals: goals, calendar: calendar)
    #expect(reset.focus == .shoulders && reset.days == 2)
    let continued = WeekProgress(rows, on: monday.addingTimeInterval(7 * 86400), goals: goals, calendar: calendar)
    #expect(continued.focus == .arms && continued.days == 0)
}

@Test func weatherDisplaysReadOnlySnapshot() {
    #expect(LocalWeather.today.degrees == "18°")
    #expect(LocalWeather.today.condition == .sunny)
    #expect(LocalWeather(temperature: nil, condition: .rain).degrees == "—")
}

@Test func eachSplitHasVariedExercises() {
    for split in TrainingSplit.allCases {
        #expect(split.stages.allSatisfy { !$0.exercises.isEmpty })
        let activities = Set(split.stages.flatMap(\.exercises))
        #expect(activities.isSuperset(of: [.row, .raise, .calf, .curl, .press, .pushUp]))
        #expect(activities.allSatisfy { $0.journalID == nil })
    }
    #expect(Exercise.filtered("", category: .bodyweight).contains(.crunch))
    #expect(Exercise.filtered("跳", category: .cardio) == [.rope, .jack])
    #expect(Exercise.filtered("核心", category: .frequent) == [.crunch])
    #expect(Exercise.allCases.filter { $0.journalID != nil }.count == 1)
    #expect(Exercise.allCases.allSatisfy { !$0.cues.isEmpty })
    #expect(TrainingFocus.backAndArms.exercises == [.row, .curl])
}

@MainActor @Test func firstUseKeepsEditorDefaultsSeparateFromReadings() throws {
    let session = FrontendSession()
    let today = Date.now
    let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
    #expect(!session.hasGoals && !session.hasWaterPlan)
    #expect(session.energy.value(on: today) == nil)
    #expect(session.dayPlan(today, today: today, focus: .legs) == nil)
    #expect(session.dayPlan(tomorrow, today: today, focus: .legs) == nil)
    #expect(session.food.water == 0 && session.food.records.isEmpty)
    #expect(session.nickname.isEmpty)
    session.food.drink(250)
    #expect(session.food.water == 250 && !session.hasWaterPlan)
    session.energy = .manual(day: today, calories: 0)
    #expect(session.energy.value(on: today) == 0 && !session.hasGoals)
    #expect(session.saveSchedule([today: .rest]))
    #expect(session.dayPlan(today, today: today, focus: .back) == .rest)
    session.saveGoals(TrainingGoals())
    #expect(session.hasGoals && session.dayPlan(today, today: today, focus: .back) == .rest)
    #expect(FrontendSession(previewContent: true).energy == .sample)
}

@MainActor @Test func energyStaysOnItsOwnDate() throws {
    let session = FrontendSession()
    let today = Date.now
    let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
    session.energy = .manual(day: today, calories: 120)
    #expect(session.energy.value(on: today) == 120)
    #expect(session.energy.value(on: tomorrow) == nil)
}

@MainActor @Test func onlyGoalPreferencesSurviveRelaunch() throws {
    let id = "home-" + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    let first = FrontendSession(defaults: store)
    first.energy = .manual(day: .now, calories: 30)
    let goals = TrainingGoals(calories: 670, days: 4, cycle: TrainingSplit.five.stages, start: .now)
    first.saveGoals(goals)
    let next = FrontendSession(defaults: store)
    #expect(next.goals == goals)
    #expect(next.energy == .unavailable)
    #expect(next.hasGoals)
    #expect(next.goals.split == .five)
    #expect(next.plan(for: .now, focus: .shoulders).first?.exercise == .raise)
    #expect(next.plan(for: .now, focus: .back).first?.exercise == .row)
    #expect(next.saveSchedule([.now: DayPlan(entries: [PlanEntry(exercise: .curl), PlanEntry(exercise: .press)])]))
    #expect(next.plan(for: .now, focus: .legs).count == 2)
}
