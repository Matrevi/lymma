import Foundation
import Testing
@testable import LymmaPhone

@MainActor @Test func daySummarySeparatesCalendarDaysAndMissingValues() throws {
    let session = FrontendSession()
    let calendar = SportDates.calendar
    let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 12)))
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: noon))
    let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: noon))
    var meal = MealEntry(slot: .breakfast)
    meal.name = "燕麦"
    meal.recordedAt = yesterday
    session.food.save(meal)
    session.food.drink(250, at: yesterday)
    session.energy = .manual(day: yesterday, calories: 0)
    let diary = HealthDiary(today: noon, session: session, records: [])
    #expect(diary.day(yesterday).intake == nil)
    #expect(diary.day(yesterday).hasMeal && !diary.report(yesterday).hasTraining)
    #expect(diary.day(yesterday).energy == 0)
    #expect(diary.day(yesterday).hasEnergyReading)
    #expect(diary.day(yesterday).water == 250)
    #expect(diary.day(noon).water == 0 && diary.day(noon).intake == 0)
    #expect(diary.day(noon).energy == nil)
    #expect(!diary.day(noon).hasEnergyReading)
    #expect(diary.day(tomorrow).intake == nil && diary.day(tomorrow).water == nil)
    meal.base.kcal = 290
    session.food.save(meal)
    let days = HealthDiary(today: noon, session: session, records: []).series(7, ending: noon)
    #expect(days.count == 7)
    #expect(days[5].intake == 290 && days[5].hasMeal && !days[5].hasTraining)
    #expect(days[5].hasEnergyReading)
    #expect(!days[6].hasMeal && !days[6].hasTraining)
    #expect(days[4].intake == nil && days[4].water == nil)
}

@MainActor @Test func healthDiaryKeepsOnlyLatestConfirmedSetAndNeverInfersEnergy() {
    let session = FrontendSession()
    let date = Date.now
    let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: "demo.row",
                         exerciseVersion: 1, finishedAt: date, detectedReps: nil)
    let records = [2, 1].map {
        SavedSet(draft: draft, confirmedReps: $0 * 8, revision: $0, restUntil: nil)
    }
    let diary = HealthDiary(today: date, session: session, records: records)
    #expect(diary.day(date).hasTraining && !diary.day(date).hasMeal)
    #expect(diary.report(date).movements.map(\.reps) == [16])
    #expect(diary.day(date).energy == nil)
    #expect(diary.series(90, ending: date).count == 90)
}
