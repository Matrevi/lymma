import Foundation
import Testing
@testable import LymmaPhone

private func homeSet(_ date: Date, exercise: String = "bodyweight-squat") -> SavedSet {
    let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: exercise, exerciseVersion: 1,
                         finishedAt: date, detectedReps: 7)
    return SavedSet(draft: draft, confirmedReps: 8, revision: 1, restUntil: nil)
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
    #expect(progress.focus == .backAndArms)
    let nextDay = WeekProgress(rows, on: day.addingTimeInterval(86400), calendar: calendar)
    #expect(nextDay.focus == .legs)
    let nextWeek = WeekProgress(rows, on: monday.addingTimeInterval(7 * 86400), calendar: calendar)
    #expect(nextWeek.days == 0 && nextWeek.focus == nextDay.focus)
    let goals = TrainingGoals(cycle: [.shoulders, .arms, .legs, .chest, .back], start: day)
    let reset = WeekProgress(rows, on: day, goals: goals, calendar: calendar)
    #expect(reset.focus == .shoulders && reset.days == 2)
    let continued = WeekProgress(rows, on: monday.addingTimeInterval(7 * 86400), goals: goals, calendar: calendar)
    #expect(continued.focus == .arms && continued.days == 0)
}

@Test func weatherAdviceUsesConditionAndTemperature() {
    let mild = LocalWeather(temperature: 18, condition: .sunny)
    let hot = LocalWeather(temperature: 32, condition: .sunny)
    let rain = LocalWeather(temperature: 18, condition: .rain)
    #expect(hot.clothing != mild.clothing && hot.activity != mild.activity)
    #expect(rain.clothing.contains("雨") && rain.activity.contains("室内"))
    for condition in Sky.allCases {
        for t in [-30, 0, 10, 18, 25, 32, 45] {
            let guide = LocalWeather(temperature: t, condition: condition)
            #expect(!guide.clothing.isEmpty && !guide.activity.isEmpty)
        }
    }
}

@MainActor @Test func energyAndWeatherStayOnTheirOwnDate() throws {
    let session = FrontendSession()
    let today = Date.now
    let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: today))
    session.energy = .manual(day: today, calories: 120)
    #expect(session.energy.value(on: today) == 120)
    #expect(session.energy.value(on: tomorrow) == nil)
    session.manualWeather = (today, LocalWeather(temperature: 12, condition: .rain))
    #expect(session.weather(for: today)?.temperature == 12)
    #expect(session.weather(for: tomorrow) == nil)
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
    #expect(next.energy == .sample)
    #expect(next.goals.split == .five)
    #expect(next.plan(for: .now, focus: .shoulders).first?.exercise == .raise)
    #expect(next.plan(for: .now, focus: .back).isEmpty)
    next.plans[Calendar.current.startOfDay(for: .now)] = [PlanEntry(exercise: .curl), PlanEntry(exercise: .press)]
    #expect(next.plan(for: .now, focus: .legs).count == 2)
}
