import Foundation
import Testing
@testable import LymmaPhone

private let utc = TimeZone(secondsFromGMT: 0)!
private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar.date(from: DateComponents(year: year, month: month, day: day))!
}

private func logged(_ day: Date, _ count: Int, exercise: String = "a", id: UUID = UUID(), revision: Int = 1) -> SavedSet {
    let draft = SetDraft(setID: id, sessionID: nil, exerciseID: exercise, exerciseVersion: 1,
                         finishedAt: day, detectedReps: nil)
    return SavedSet(draft: draft, confirmedReps: count, revision: revision, restUntil: nil)
}

@Test func trainingYearUsesRealWeekdayAlignmentAndSeparatesMissingData() {
    let now = date(2026, 8, 1)
    let empty = TrainingYear(year: 2024, today: now, records: [], timeZone: utc)
    #expect(empty.days.count == 366)
    #expect(empty.days[59].date == date(2024, 2, 29))
    #expect(empty.leading == 0 && empty.columns == 53)
    #expect(empty.count == 0 && empty.days.allSatisfy { $0.level == .rest })
    let wide = TrainingYear(year: 2012, today: now, records: [], timeZone: utc)
    #expect(wide.leading == 6 && wide.columns == 54)
    #expect(wide.days.last?.date == date(2012, 12, 31))
    let missing = TrainingYear(year: 2026, today: now, records: nil, timeZone: utc)
    #expect(missing.count == nil && missing.days.first?.level == .missing)
    #expect(missing.days.count == 365 && missing.days.last?.level == .future)
    #expect(missing.month(at: 0) == 1 && missing.month(at: 1) == 12)
}

@Test func yearIntensityUsesOnlyPriorSameMovementDaysAndLatestRevisions() {
    let one = UUID()
    let day = date(2026, 1, 1)
    var rows = [logged(date(2025, 12, 4), 10), logged(date(2025, 12, 20), 10),
                logged(date(2025, 12, 30), 100), logged(day, 1, id: one),
                logged(day, 8, id: one, revision: 2), logged(day, 4),
                logged(day, 200, exercise: "b"), logged(date(2026, 1, 3), 70)]
    rows += rows
    let year = TrainingYear(year: 2026, today: day, records: rows.reversed(), timeZone: utc)
    #expect(year.count == 1 && year.days.first?.level == .strong)
    #expect(year.days[2].level == .future)
    let later = TrainingYear(year: 2026, today: date(2026, 1, 3), records: rows, timeZone: utc)
    #expect(later.count == 2 && later.days.first?.level == .strong)
    #expect(later.days[2].level == .high)
    let first = TrainingYear(year: 2026, today: day, records: [logged(day, 4)], timeZone: utc)
    #expect(first.count == 1 && first.days[0].level == .learning)
    let shifted = TrainingYear(year: 2025, today: day, records: [logged(day, 4)],
                               timeZone: TimeZone(secondsFromGMT: -3600)!)
    #expect(shifted.count == 1 && shifted.days.last?.level == .learning)
}

@Test func relativeTrainingBandsHaveStableCutoffs() {
    #expect([0.59, 0.60, 1.09, 1.10, 1.49, 1.50].map(TrainingIntensity.init(ratio:)) ==
            [.light, .moderate, .moderate, .strong, .strong, .high])
    let now = date(2026, 3, 30)
    let rows = [logged(date(2026, 3, 1), 30), logged(date(2026, 3, 4), 30),
                logged(date(2026, 3, 15), 30), logged(now, 10)]
    let expired = TrainingYear(year: 2026, today: now, records: rows, timeZone: utc)
    #expect(expired.days.first { $0.date == now }?.level == .learning)
}

@Test func trainingYearComparesExercisesIndependentlyAndCountsDistinctDays() {
    let now = date(2026, 4, 6)
    let history = (1...3).flatMap { day in
        [logged(date(2026, 4, day), 100), logged(date(2026, 4, day), 5, exercise: "b")]
    }
    let rows = history + [logged(now, 50), logged(now, 10, exercise: "b"), logged(date(2026, 4, 5), 0)]
    let year = TrainingYear(year: 2026, today: now, records: rows, timeZone: utc)
    #expect(year.count == 4)
    #expect(year.days.first { $0.date == now }?.level == .strong)
    #expect(year.days.first { $0.date == date(2026, 4, 5) }?.level == .rest)
}

@Test func profileDaysOnlyFillPastGapsWithoutChangingMeasuredIntensity() {
    let today = date(2026, 1, 5)
    let days: [Date: TrainingIntensity] = [date(2025, 12, 31): .high, date(2026, 1, 1): .light,
        date(2026, 1, 2): .moderate, date(2026, 1, 3): .strong, today: .high, date(2026, 1, 6): .high]
    let year = TrainingYear(year: 2026, today: today, records: [logged(date(2026, 1, 3), 8)],
                            timeZone: utc, profileDays: days)
    #expect(year.count == 3)
    #expect(year.days.prefix(6).map(\.level) == [.light, .moderate, .learning, .rest, .rest, .future])
    #expect(TrainingYear(year: 2025, today: today, records: [], timeZone: utc, profileDays: days).count == 1)
    #expect(TrainingYear(year: 2026, today: today, records: nil, timeZone: utc, profileDays: days).count == nil)
}
