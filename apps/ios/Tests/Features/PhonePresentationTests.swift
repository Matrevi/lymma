import Foundation
import Testing
@testable import LymmaPhone

@Test func localizedWeekAndMonthUseConfirmedSets() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    let friday = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
    let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)))
    let week = TrainingDates.week(friday, calendar: calendar)
    #expect(week.start == monday)
    #expect(week.duration == 604800)
    func record(_ time: Date, reps: Int) -> SavedSet {
        let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: "bodyweight-squat",
                             exerciseVersion: 1, finishedAt: time, detectedReps: 7)
        return SavedSet(draft: draft, confirmedReps: reps, revision: 1, restUntil: nil)
    }
    let rows = [record(monday, reps: 5), record(friday, reps: 8), record(friday.addingTimeInterval(60), reps: 8),
                record(week.end, reps: 10), record(monday.addingTimeInterval(-1), reps: 3)]
    let total = TrainingSummary(rows, during: week, calendar: calendar)
    #expect(total.days == 2)
    #expect(total.groups == 3)
    #expect(total.reps == 21)
    let month = try #require(calendar.dateInterval(of: .month, for: friday))
    #expect(TrainingSummary(rows, during: month, calendar: calendar).reps == 26)
}

@Test func searchAndPlanningAreIndependentOfJournal() {
    #expect(Exercise.filtered("  肩 ", category: .dumbbells) == [.raise])
    #expect(Exercise.filtered("哑铃", category: .bodyweight).isEmpty)
    #expect(Exercise.filtered("", category: .frequent).count == 4)
    var cart = WorkoutCart()
    cart.add(.curl)
    cart.add(.press)
    cart.add(.curl)
    #expect(cart.entries.count == 2)
    #expect(cart.suggestsPressFirst)
    cart.prioritizePress()
    #expect(cart.entries.map(\.exercise) == [.press, .curl])
    #expect(!cart.suggestsPressFirst)
}
