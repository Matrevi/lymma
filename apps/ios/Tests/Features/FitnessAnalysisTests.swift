import AVFoundation
import SwiftUI
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor struct FitnessAnalysisTests {
    private let now = Date(timeIntervalSince1970: 1_797_739_200)

    private func watch(id: UUID = UUID(), seconds: Int = 80, bpm: Double? = 110, kcal: Double = 12,
                       final: Bool = true, demo: Bool = false, kind: WatchSessionKind = .motion) -> WatchStoredSessionSummary {
        let meta = WatchSessionMeta(id: id, startDate: now.addingTimeInterval(-Double(seconds)), endDate: now,
                                    sampleRate: 50, sampleCount: 100, activityName: kind == .route ? "户外跑步" : "力量训练",
                                    steps: 68, distanceMeters: 65, activeEnergyKcal: kcal, averageHeartRate: bpm,
                                    isDemo: demo, kind: kind)
        return .init(id: id, meta: meta, totalSets: 5, totalReps: 100, totalHandTravelMeters: 0,
                     peakExplosiveness: 0, routeSummary: nil, isFinalFile: final, storedAt: now)
    }

    private func group(_ id: String, secondsAgo: Double = 1, review: Bool = true, sessionID: UUID? = nil) -> SavedSet {
        let evaluation = (0..<8).map { index in
            RepEvaluationSummary(repIndex: index + 1, startMs: 0, peakMs: 1400, endMs: 3000,
                                 concentricMs: 1400, eccentricMs: 1600,
                                 triggeredCues: index == 1 ? [.curlElbowDrift] : [])
        }
        let draft = SetDraft(setID: UUID(), sessionID: sessionID, exerciseID: id, exerciseVersion: 1,
                             finishedAt: now.addingTimeInterval(-secondsAgo), detectedReps: 8,
                             cameraReview: review ? CameraSetReview(evaluation) : nil)
        return SavedSet(draft: draft, confirmedReps: 8, revision: 1, restUntil: nil)
    }

    private func workout(ending end: Date, seconds: Double = 60, active: Double? = nil,
                         sets: Int? = 2, reps: Int = 10, bpm: Double? = nil,
                         kind: WatchSessionKind = .motion, meters: Double = 0,
                         analysedSets: Int = 0, analysedReps: Int = 0,
                         name: String = "合成训练", id: UUID = UUID(), final: Bool = true) -> WatchStoredSessionSummary {
        let meta = WatchSessionMeta(id: id, startDate: end.addingTimeInterval(-seconds), endDate: end,
                                    sampleRate: 15, sampleCount: 30, activityName: name,
                                    distanceMeters: meters, averageHeartRate: bpm, liveRepCount: reps,
                                    kind: kind, activeDuration: active, setCount: sets)
        return .init(id: meta.id, meta: meta, totalSets: analysedSets, totalReps: analysedReps, totalHandTravelMeters: 0,
                     peakExplosiveness: 0, routeSummary: nil, isFinalFile: final, storedAt: end)
    }

    @Test func muscleProgressUsesSevenLocalDaysAndCurrentRevisions() throws {
        let calendar = SportDates.calendar
        let today = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 10)))
        let first = try #require(calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: today)))
        let session = FrontendSession()
        func set(_ exercise: String, at date: Date) -> SavedSet {
            group(exercise, secondsAgo: now.timeIntervalSince(date))
        }
        let old = set("press", at: first.addingTimeInterval(-1))
        let initial = set("Dumbbell_Bench_Press", at: first)
        let revised = SavedSet(draft: initial.draft, confirmedReps: 5, revision: 2, restUntil: nil)
        let recent = set("dumbbell_bench_press", at: today.addingTimeInterval(-1))
        let future = set("row", at: today.addingTimeInterval(1))
        let records = [old, initial, revised, recent, future]
        let diary = HealthDiary(today: today, session: session, records: records)
        let report = diary.report(today)
        let chest = try #require(report.muscleProgress.zones.first { $0.id == .chest })
        #expect(chest.count == 2 && chest.percent == 17 && chest.level == .green)
        #expect(chest.movements.count == 1 && chest.movements.first?.reps == 13)
        #expect(report.regions.first?.count == 1 && report.reps == 8)
        #expect(report.muscleProgress.zones.first { $0.id == .back }?.count == 0)
        let historical = diary.report(first).muscleProgress
        #expect(historical.zones.first?.count == 2)
        #expect(historical.zones.first?.movements.first?.sets.last?.draft.finishedAt == first)
        let deleted = HealthDiary(today: today, session: session, records: [old, recent]).report(today)
        #expect(deleted.muscleProgress.zones.first?.count == 1)
        let expired = HealthDiary(today: today, session: session, records: [old]).report(today)
        #expect(expired.muscleProgress.source == .noData)
        #expect(expired.muscleProgress.zones.allSatisfy { $0.count == nil && $0.level == nil })
    }

    @Test func muscleProgressMapsSixZonesAndLoadBands() {
        let exercises = ["pushUp", "raise", "One-Arm_Dumbbell_Row", "squat", "Crunches", "dumbbell_bicep_curl"]
        let counts = [2, 3, 5, 6, 8, 9]
        var sets = zip(exercises, counts).flatMap { id, count in (0..<count).map { _ in group(id) } }
        sets += [group("unknown"), group("outdoor_running"), group("plank")]
        let report = HealthDiary(today: now, session: FrontendSession(), records: sets).report(now)
        let progress = report.muscleProgress
        #expect(progress.source == .recorded)
        #expect(progress.zones.map(\.id) == [.chest, .shoulders, .back, .legs, .abs, .arms])
        #expect(progress.zones.compactMap(\.count) == counts)
        #expect(progress.zones.compactMap(\.level) == [.green, .yellow, .yellow, .orange, .orange, .red])
        #expect(report.regions.reduce(0) { $0 + $1.count } == counts.reduce(0, +))
        let extra = (0..<14).map { _ in group("Ab_Roller") }
        let full = HealthDiary(today: now, session: FrontendSession(), records: extra).report(now)
        let abs = full.muscleProgress.zones.first { $0.id == .abs }
        #expect(abs?.percent == 100 && abs?.count == 14 && abs?.level == .red)
        #expect(abs?.movements.first?.zone == .abs)
        #expect(full.muscleProgress.planningCounts?["mat_abs"] == 14)
    }

    @Test func importedMuscleMovementsMatchLocalDatesAndStayOutsideTheDiary() throws {
        let calendar = SportDates.calendar
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 9)))
        let session = FrontendSession()
        let diary = HealthDiary(today: date, session: session, records: [])
        let progress = diary.report(date).muscleProgress
        let first = try #require(calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: date)))
        #expect(progress.confirmedCounts.isEmpty)
        #expect(progress.zones.compactMap(\.count) == [9, 6, 4, 10, 2, 5])
        #expect(progress.planningCounts == diary.report(date).muscleProgress.planningCounts)
        for zone in progress.zones {
            let rows = zone.importedMovements
            #expect(!rows.isEmpty && zone.movements.isEmpty)
            #expect(rows.reduce(0) { $0 + $1.count } == zone.count)
            #expect(Set(rows.map(\.id)).count == rows.count)
            for row in rows {
                let action = try #require(ExerciseCatalog.definition(for: row.id))
                #expect(action.primaryZone == zone.id && row.title == action.displayName)
                #expect(row.date >= first && row.date < calendar.startOfDay(for: date))
                #expect(!diary.day(row.date).hasTraining && diary.report(row.date).sets.isEmpty)
            }
        }
        let abs = try #require(progress.zones.first { $0.id == .abs })
        #expect(abs.importedMovements.map(\.id) == ["crunch"])
        let day = try #require(calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: date)))
        #expect(abs.importedMovements.first?.date == day)
    }

    @Test func muscleReferenceIsSeparateFromRestHistoryAndUnavailableData() throws {
        let session = FrontendSession()
        let yesterday = try #require(SportDates.calendar.date(byAdding: .day, value: -1, to: now))
        let tomorrow = try #require(SportDates.calendar.date(byAdding: .day, value: 1, to: now))
        let empty = HealthDiary(today: now, session: session, records: [])
        let reference = empty.report(now)
        #expect(reference.muscleProgress.source == .reference)
        #expect(reference.muscleProgress.zones.compactMap(\.percent) == [75, 50, 33, 83, 17, 42])
        #expect(reference.muscleProgress.zones.allSatisfy { !$0.importedMovements.isEmpty && $0.movements.isEmpty })
        #expect(!reference.hasTraining && reference.regions.isEmpty && !empty.day(now).hasTraining)
        #expect(empty.report(yesterday).muscleProgress.source == .noData)
        #expect(empty.report(tomorrow).muscleProgress.source == .noData)
        #expect(HealthDiary(today: now, session: session, records: nil).report(now).muscleProgress.source == .unavailable)
        session.healthWorkouts = [workout(ending: now, sets: 4, reps: 32), watch(kind: .route)]
        let automatic = HealthDiary(today: now, session: session, records: []).report(now)
        #expect(automatic.muscleProgress.source == .reference && automatic.watchCount?.reps == 32)
        session.healthWorkouts = []
        #expect(session.saveSchedule([now: .rest]))
        let rest = HealthDiary(today: now, session: session, records: []).report(now).muscleProgress
        #expect(rest.isRestDay && rest.source == .noData)
        let earlier = group("crunch", secondsAgo: now.timeIntervalSince(yesterday))
        let trained = HealthDiary(today: now, session: session, records: [earlier]).report(now).muscleProgress
        #expect(trained.isRestDay && trained.source == .recorded)
        #expect(trained.zones.first { $0.id == .abs }?.count == 1)
        #expect(trained.zones.allSatisfy { $0.importedMovements.isEmpty })
        #expect(trained.zones.compactMap(\.count) == [0, 0, 0, 0, 1, 0])
    }

    @Test func watchCountsExcludeOnlyCoveredStrengthSessions() {
        let first = workout(ending: now.addingTimeInterval(-60), sets: 3, reps: 24)
        let last = workout(ending: now, sets: 2, reps: 10)
        let session = FrontendSession()
        session.healthWorkouts = [last, first, last, workout(ending: now, sets: nil, reps: 0),
                                  workout(ending: now, kind: .route, meters: 650)]
        func report(_ sets: [SavedSet]) -> FitnessReport {
            HealthDiary(today: now, session: session, records: sets).report(now)
        }
        // 显式关联优先于核对时间，避免把晚确认的组算到下一场。
        let linked = group("bodyweight-squat", sessionID: first.id)
        let mixed = report([linked, linked])
        #expect(mixed.sets.count == 1 && mixed.reps == 8)
        #expect(mixed.watchCount?.sets == 2 && mixed.watchCount?.reps == 10)
        #expect(mixed.regions.count == 1 && mixed.regions.first?.count == 1)
        #expect(mixed.meters == 650)
        let boundary = group("bodyweight-squat", secondsAgo: 60)
        #expect(report([boundary]).watchCount?.reps == 10)
        let current = group("bodyweight-squat", secondsAgo: 12)
        #expect(report([current]).watchCount?.reps == 24)
        #expect(report([boundary, current]).watchCount == nil)
        let beforeBoth = group("bodyweight-squat", secondsAgo: 150)
        #expect(report([beforeBoth]).watchCount?.sets == 5)
        #expect(report([beforeBoth]).watchCount?.reps == 34)
        let empty = workout(ending: now, seconds: 30, sets: nil, reps: 0)
        let tie = workout(ending: now, sets: 4, reps: 40)
        let expected = last.id.uuidString < tie.id.uuidString ? last.id : tie.id
        for order in [[empty, tie, last], [last, empty, tie]] {
            let matched = FitnessReport.representedSessions(sets: [current], watches: order)
            #expect(matched == Set([expected]))
        }
    }

    @Test func watchCountsRespectOvernightConfirmations() {
        let midnight = SportDates.calendar.startOfDay(for: now)
        let session = FrontendSession()
        session.healthWorkouts = [workout(ending: midnight.addingTimeInterval(30))]
        let after = midnight.addingTimeInterval(60)
        let confirmed = group("bodyweight-squat", secondsAgo: now.timeIntervalSince(midnight) - 12)
        let diary = HealthDiary(today: after, session: session, records: [confirmed])
        let previous = diary.report(midnight.addingTimeInterval(-30))
        #expect(previous.duration == 60 && previous.watchCount == nil)
        #expect(diary.report(after).reps == 8 && diary.report(after).watches.isEmpty)
    }

    @Test func watchHeartRateUsesActiveTimeAndSmallDistancesKeepUnits() {
        let first = workout(ending: now.addingTimeInterval(-120), seconds: 600, active: 60, bpm: 100)
        let second = workout(ending: now.addingTimeInterval(-60), bpm: 140, kind: .route, meters: 3)
        let rest = workout(ending: now, active: 0, bpm: 180)
        let report = FitnessReport(date: now, sets: [], watches: [first, second, rest])
        #expect(report.duration == 120 && report.heartRate == 120)
        #expect(report.distanceReading?.unit == "米" && report.distanceReading?.value == "3")
        #expect(report.includesLegacyDuration)
        let paused = FitnessReport(date: now, sets: [], watches: [rest])
        #expect(paused.heartRate == nil && !paused.includesLegacyDuration)
    }

    @Test func watchAndAdditionalEnergyCombineOncePerLocalDay() throws {
        let session = FrontendSession()
        let id = UUID()
        session.healthWorkouts = [watch(id: id), watch(id: id, kcal: 78, final: false), watch(demo: true),
                                  watch(seconds: 40, bpm: 140, kcal: 6), watch(bpm: nil, kcal: 0)]
        func diary() -> HealthDiary { HealthDiary(today: now, session: session, records: []) }
        let yesterday = try #require(SportDates.calendar.date(byAdding: .day, value: -1, to: now))
        let report = diary().report(now)
        #expect(report.heartRate == 120 && report.duration == 200)
        #expect(report.watches.count == 3 && report.sets.isEmpty && report.reps == 0)
        #expect(diary().day(now).energy == 18 && diary().day(yesterday).energy == nil)
        #expect(!diary().report(yesterday).hasTraining)
        #expect(session.saveAdditionalEnergy(0, on: now))
        #expect(diary().day(now).additionalEnergy == 0 && diary().day(now).energy == 18)
        #expect(session.saveAdditionalEnergy(45, on: yesterday))
        #expect(session.saveAdditionalEnergy(24, on: now))
        #expect(session.saveAdditionalEnergy(24, on: SportDates.calendar.startOfDay(for: now)))
        let combined = diary()
        #expect(combined.day(now).watchEnergy == 18 && combined.day(now).energy == 42)
        #expect(combined.day(yesterday).energy == 45 && !combined.day(yesterday).hasTraining)
        for window in [7, 30, 90] {
            let days = combined.series(window, ending: now)
            #expect(days.last?.energy == 42 && days.dropLast().last?.energy == 45)
        }
        session.food.drink(250, at: now)
        #expect(diary().day(now).water == 250 && diary().day(now).energy == 42)
        var meal = MealEntry(slot: .lunch)
        meal.name = "燕麦"
        meal.recordedAt = now
        meal.base.kcal = 290
        session.food.save(meal)
        #expect(diary().day(now).intake == 290 && diary().day(now).energy == 42)
        #expect(session.saveAdditionalEnergy(30, on: now))
        #expect(diary().day(now).energy == 48)
        #expect(session.saveAdditionalEnergy(nil, on: now))
        #expect(diary().day(now).energy == 18 && diary().day(yesterday).energy == 45)
        session.healthWorkouts = [watch(bpm: nil, kcal: 0, kind: .route)]
        let running = diary().report(now)
        #expect(running.runningOnly && running.heartRate == nil && running.watchEnergy == nil)
        #expect(diary().day(now).energy == nil)
        #expect(session.saveAdditionalEnergy(0, on: now))
        #expect(diary().day(now).energy == 0)
    }

    @Test func additionalEnergyPersistsPerAccountAndRejectsDamagedData() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "first")
        let start = SportDates.calendar.startOfDay(for: now)
        let yesterday = start.addingTimeInterval(-1)
        let first = FrontendSession(conversationFolder: folder)
        #expect(first.saveAdditionalEnergy(85, on: yesterday))
        #expect(first.saveAdditionalEnergy(0, on: start))
        #expect(!first.saveAdditionalEnergy(-1, on: now))
        #expect(!first.saveAdditionalEnergy(100_000, on: now))
        let other = FrontendSession(conversationFolder: root.appending(path: "second"))
        #expect(other.additionalEnergy(on: now) == nil)
        let demo = FrontendSession(previewContent: true, conversationFolder: folder)
        #expect(demo.additionalEnergy(on: now) == nil)
        #expect(demo.saveAdditionalEnergy(9, on: now))
        #expect(HealthDiary(today: now, session: demo, records: nil).day(now).energy == 344)

        let restored = FrontendSession(conversationFolder: folder)
        #expect(restored.additionalEnergy(on: now) == 0 && restored.additionalEnergy(on: yesterday) == 85)
        #expect(restored.saveAdditionalEnergy(nil, on: now))
        let reopened = FrontendSession(conversationFolder: folder)
        #expect(reopened.additionalEnergy(on: now) == nil && reopened.additionalEnergy(on: yesterday) == 85)

        let file = folder.appending(path: "AdditionalEnergy/by-day.json")
        let original = try Data(contentsOf: file)
        for bad in [Data("!".utf8), Data(#"{"2026-02-30":5}"#.utf8), Data(#"{"2026-02-20":-1}"#.utf8)] {
            try bad.write(to: file)
            #expect(!reopened.saveAdditionalEnergy(6, on: now))
            #expect(reopened.additionalEnergyUnavailable && reopened.additionalEnergy(on: yesterday) == 85)
            let damaged = FrontendSession(conversationFolder: folder)
            #expect(damaged.additionalEnergyUnavailable)
            #expect(!damaged.reloadAdditionalEnergy())
            #expect(!damaged.saveAdditionalEnergy(nil, on: yesterday))
            #expect(try Data(contentsOf: file) == bad)
            try original.write(to: file)
            #expect(damaged.reloadAdditionalEnergy())
            #expect(!damaged.additionalEnergyUnavailable && damaged.additionalEnergy(on: yesterday) == 85)
        }
        #expect(reopened.saveAdditionalEnergy(6, on: now))
        #expect(!reopened.additionalEnergyUnavailable && reopened.additionalEnergy(on: yesterday) == 85)
    }

    @Test func watchEstimatesAndRouteMetricsReflectActualWorkouts() {
        let strength = workout(ending: now, seconds: 900, active: 0, sets: 2, reps: 14, meters: 35)
        let onlyStrength = FitnessReport(date: now, sets: [], watches: [strength])
        #expect(!onlyStrength.hasRoute && onlyStrength.steps == nil && onlyStrength.meters == nil)
        #expect(onlyStrength.duration == 0 && !onlyStrength.includesLegacyDuration)
        #expect(onlyStrength.watchEstimate == "2组 · 14次")
        #expect(onlyStrength.reps == 0 && onlyStrength.sets.isEmpty && onlyStrength.regions.isEmpty)
        let oldRun = watch(seconds: 120, kind: .route)
        let mixed = FitnessReport(date: now, sets: [], watches: [strength, oldRun])
        #expect(mixed.hasRoute && !mixed.runningOnly && mixed.steps == 68 && mixed.meters == 65)
        #expect(mixed.duration == 120 && mixed.includesLegacyDuration)
        #expect(mixed.watchEstimate == onlyStrength.watchEstimate)
        let confirmed = group("bodyweight-squat", sessionID: strength.id)
        let covered = FitnessReport(date: now, sets: [confirmed], watches: [strength])
        #expect(covered.watchEstimate == nil && covered.reps == 8)
        #expect(FitnessReport(date: now, sets: [], watches: []).duration == nil)
    }

    @Test func watchEstimatesPairCountsFromTheSameSource() {
        func estimate(sets: Int?, reps: Int, analysedSets: Int, analysedReps: Int) -> String? {
            let watch = workout(ending: now, sets: sets, reps: reps, analysedSets: analysedSets, analysedReps: analysedReps)
            return FitnessReport(date: now, sets: [], watches: [watch]).watchEstimate
        }
        #expect(estimate(sets: nil, reps: 350, analysedSets: 1, analysedReps: 8) == "累计 350 次")
        #expect(estimate(sets: nil, reps: 24, analysedSets: 1, analysedReps: 8) == "累计 24 次")
        #expect(estimate(sets: 3, reps: 24, analysedSets: 1, analysedReps: 8) == "3组 · 24次")
        #expect(estimate(sets: 1, reps: 0, analysedSets: 3, analysedReps: 24) == "3组 · 24次")
        #expect(estimate(sets: nil, reps: 24, analysedSets: 3, analysedReps: 24) == "3组 · 24次")
        #expect(estimate(sets: 1, reps: 350, analysedSets: 14, analysedReps: 350) == "14组 · 350次")
        #expect(estimate(sets: 1, reps: 350, analysedSets: 14, analysedReps: 340) == "累计 350 次")
        #expect(estimate(sets: nil, reps: 24, analysedSets: 3, analysedReps: 0) == "3组 · 24次")
        #expect(estimate(sets: 3, reps: 0, analysedSets: 0, analysedReps: 24) == "3组 · 24次")
        #expect(estimate(sets: nil, reps: 0, analysedSets: 1, analysedReps: 350) == "累计 350 次")
    }

    @Test func watchEstimatesPreserveTotalsWhenGroupingIsUncertain() {
        func estimate(_ sets: Int, _ reps: Int) -> String? {
            let watch = workout(ending: now, sets: sets, reps: reps)
            return FitnessReport(date: now, sets: [], watches: [watch]).watchEstimate
        }
        #expect(estimate(1, 350) == "累计 350 次")
        #expect(estimate(2, 200) == "2组 · 200次")
        #expect(estimate(2, 201) == "累计 201 次")
        #expect(estimate(3, 2) == "累计 2 次")
        #expect(estimate(14, 350) == "14组 · 350次")
        let unknown = workout(ending: now, sets: 1, reps: 350)
        let normal = workout(ending: now.addingTimeInterval(-120), sets: 3, reps: 24)
        for order in [[unknown, normal], [normal, unknown]] {
            let report = FitnessReport(date: now, sets: [], watches: order)
            #expect(report.watchCount?.sets == nil && report.watchEstimate == "累计 374 次")
            #expect(report.sets.isEmpty && report.reps == 0 && report.regions.isEmpty)
        }
        let draft = SetDraft(setID: UUID(), sessionID: unknown.id, exerciseID: "jump_rope", exerciseVersion: 1,
                             finishedAt: now, detectedReps: nil)
        let rope = SavedSet(draft: draft, confirmedReps: 350, revision: 1, restUntil: nil)
        let confirmed = FitnessReport(date: now, sets: [rope], watches: [unknown, normal])
        #expect(confirmed.movements.first?.reps == 350 && confirmed.sets.count == 1)
        #expect(confirmed.watchEstimate == "3组 · 24次")
    }

    @Test func watchMetricsUseActiveTimeRouteDistanceAndLabelledWatchCounts() {
        func summary(_ kind: WatchSessionKind, seconds: Double, active: Double? = nil, steps: Int = 0,
                     meters: Double = 0, route: Double? = nil, reps: Int = 0, sets: Int? = nil,
                     analysedSets: Int = 0) -> WatchStoredSessionSummary {
            let id = UUID()
            let meta = WatchSessionMeta(id: id, startDate: now.addingTimeInterval(-seconds), endDate: now,
                                        sampleRate: 15, sampleCount: 10, activityName: "合成训练", steps: steps,
                                        distanceMeters: meters, liveRepCount: reps, kind: kind,
                                        activeDuration: active, setCount: sets)
            return .init(id: id, meta: meta, totalSets: analysedSets, totalReps: 0, totalHandTravelMeters: 0,
                         peakExplosiveness: 0,
                         routeSummary: route.map { WatchRouteSummary(distance: $0, totalTime: seconds) },
                         isFinalFile: true, storedAt: now)
        }
        // 健身 30 分钟中暂停 5 分钟；跑步 20 分钟。健身的步数和距离不计入。
        let strength = summary(.motion, seconds: 1_800, active: 1_500, steps: 900, meters: 600, reps: 24, sets: 3)
        let run = summary(.route, seconds: 1_200, steps: 3_000, meters: 0, route: 3_100)
        let report = FitnessReport(date: now, sets: [], watches: [strength, run])
        #expect(report.duration == 2_700)
        #expect(report.steps == 3_000)
        #expect(report.meters == 3_100)
        #expect(report.watchCount?.sets == 3 && report.watchCount?.reps == 24)

        // 旧记录没有组数时用手机分析的组数；都没有时组数为空，次数为 0 时不显示。
        let legacy = summary(.motion, seconds: 600, reps: 10, analysedSets: 2)
        #expect(FitnessReport(date: now, sets: [], watches: [legacy]).watchCount?.sets == 2)
        let unknown = summary(.motion, seconds: 600, reps: 10)
        #expect(FitnessReport(date: now, sets: [], watches: [unknown]).watchCount?.sets == nil)
        #expect(FitnessReport(date: now, sets: [], watches: [summary(.motion, seconds: 600)]).watchCount == nil)
        let onlyStrength = FitnessReport(date: now, sets: [], watches: [strength])
        #expect(onlyStrength.steps == nil && onlyStrength.meters == nil && onlyStrength.duration == 1_500)
        #expect(run.preferredDistance == 3_100)
        #expect(summary(.route, seconds: 60, meters: 500, route: 900).preferredDistance == 500)
    }

    @Test func confirmedSetsAndOldDiaryAreCompatible() throws {
        let old = group("bodyweight-squat", secondsAgo: 70, review: false)
        let encoded = try JSONEncoder().encode(old)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("cameraReview"))
        let saved = try JSONDecoder().decode(SavedSet.self, from: encoded)
        let updated = SavedSet(draft: old.draft, confirmedReps: 6, revision: 2, restUntil: nil)
        let curl = group("dumbbell_bicep_curl")
        let live = try JSONDecoder().decode(SavedSet.self, from: JSONEncoder().encode(curl))
        let records = [updated, saved, live, group("dumbbell_bicep_curl", secondsAgo: 90_000)]
        let report = HealthDiary(today: now, session: FrontendSession(), records: records).report(now)
        #expect(report.reps == 14 && report.sets.count == 2)
        #expect(report.movements.first?.demo == .curl)
        #expect(report.movements.last?.reviews.isEmpty == true)
        #expect(report.regions.count == 2 && report.regions.allSatisfy { $0.count == 1 })
        let review = try #require(live.draft.cameraReview)
        #expect(review.clean == 7 && review.evaluated == 8)
        #expect(review.cueIDs == [CoachingCueID.curlElbowDrift.rawValue])
        #expect(report.duration == nil && report.meters == nil && report.steps == nil)
    }

    @Test func trainingSummaryGroupsConfirmedSetsIndependentlyOfMeals() {
        let session = FrontendSession()
        var meal = MealEntry(slot: .lunch)
        meal.name = "午餐"
        meal.recordedAt = now
        meal.base.kcal = 460
        session.food.save(meal)
        let workout = watch()
        session.healthWorkouts = [workout, workout]
        let curl = group("dumbbell_bicep_curl", secondsAgo: 40)
        let records = [curl, curl, group("dumbbell_bench_press", secondsAgo: 20),
                       group("dumbbell_bicep_curl", secondsAgo: 5)]
        let diary = HealthDiary(today: now, session: session, records: records)
        let report = diary.report(now)
        #expect(diary.day(now).intake == 460 && diary.day(now).hasMeal)
        #expect(report.watches.count == 1 && report.reps == 24)
        #expect(report.movements.map(\.id) == ["dumbbell_bicep_curl", "dumbbell_bench_press"])
        #expect(report.movements.map { $0.sets.count } == [2, 1])
        #expect(report.movements.map(\.reps) == [16, 8])
    }

    @Test func bundledVideosAreSilentAndReadable() async throws {
        let motions = Exercise.allCases.filter { $0.cameraExerciseID != nil }
        #expect(motions.count == 5)
        for motion in motions {
            let media = ExerciseMedia(exercise: motion)
            #expect(media.poster != nil && media.guide != nil)
            let asset = AVURLAsset(url: try #require(media.video))
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            #expect(tracks.isEmpty)
            let duration = try await asset.load(.duration)
            #expect(abs(duration.seconds - 4) < 0.01)
            let frame = try await AVAssetImageGenerator(asset: asset).image(at: CMTime(seconds: 2, preferredTimescale: 30))
            #expect(frame.image.width == 1292 && frame.image.height == 760)
        }
    }

    @Test func captureEstimatedStrengthAndMixedRouteMetrics() async throws {
        let strength = workout(ending: now.addingTimeInterval(-300), seconds: 900, active: 520, sets: 3, reps: 24)
        let run = watch(seconds: 120, kind: .route)
        for (name, sessions) in [("EstimatedStrength", [strength]), ("MixedRoute", [strength, run])] {
            let report = FitnessReport(date: now, sets: [], watches: sessions)
            try await capture(FitnessAnalysisView(report: report, journalAvailable: true), name, height: 1_480)
        }
    }

    @Test func captureNarrowWatchEstimates() async throws {
        for (name, sets, reps, value) in [("WatchTotal", 1, 350, "累计 350 次"), ("WatchGroups", 3, 24, "3组 · 24次")] {
            let session = FrontendSession()
            session.healthWorkouts = [workout(ending: now, seconds: 900, active: 520, sets: sets, reps: reps)]
            let report = HealthDiary(today: now, session: session, records: []).report(now)
            #expect(report.watchEstimate == value)
            let dashboard = NavigationStack {
                HealthDashboard(today: now, records: [], focus: nil, expanded: .constant(false))
                    .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
            }.environment(session)
            try await capture(dashboard, name + "Dashboard", width: 375, height: 1_660)
            try await capture(FitnessAnalysisView(report: report, journalAvailable: true), name + "Details",
                              width: 375, height: 1_660)
        }
    }

    @Test func captureDailyAndPerSessionWatchEstimates() async throws {
        let noon = try #require(SportDates.calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)))
        // 11:00 和 11:00:30 开始的两场保留各自的 UUID，后到的临时包不能取代完整记录。
        let recovered = workout(ending: noon.addingTimeInterval(-3_585), seconds: 15, sets: nil, reps: 0,
                                name: "训练（已恢复）")
        let grouped = workout(ending: noon.addingTimeInterval(-3_000), seconds: 570, active: 520, sets: 3, reps: 24,
                              bpm: 112, name: "力量训练")
        let provisional = workout(ending: noon.addingTimeInterval(-2_990), seconds: 580, sets: 1, reps: 8,
                                  name: "力量训练", id: grouped.id, final: false)
        let ungrouped = workout(ending: noon, seconds: 2_400, active: 2_100, sets: nil, reps: 340,
                                bpm: 120, name: "力量训练")
        let session = FrontendSession()
        session.healthWorkouts = [grouped, ungrouped, recovered, provisional, ungrouped]
        let report = HealthDiary(today: noon, session: session, records: []).report(noon)
        #expect(report.watches == [recovered, grouped, ungrouped])
        #expect(report.watchCount?.sets == nil && report.watchEstimate == "累计 364 次")
        #expect(report.watchEstimate(for: recovered) == nil)
        #expect(report.watchEstimate(for: grouped) == "3组 · 24次")
        #expect(report.watchEstimate(for: ungrouped) == "340 次")
        #expect(report.sets.isEmpty && report.reps == 0)
        for scheme in [ColorScheme.light, .dark] {
            let view = FitnessAnalysisView(report: report, journalAvailable: true).environment(\.colorScheme, scheme)
            try await capture(view, scheme == .dark ? "WatchSessionsDark" : "WatchSessionsLight",
                              width: 430, height: 1_660)
        }

        let run = workout(ending: noon.addingTimeInterval(-4_000), sets: 1, reps: 50, kind: .route,
                          meters: 650, name: "户外跑步")
        session.healthWorkouts.append(run)
        let confirmed = group("bodyweight-squat", secondsAgo: now.timeIntervalSince(grouped.meta.endDate),
                              sessionID: grouped.id)
        let mixed = HealthDiary(today: noon, session: session, records: [confirmed]).report(noon)
        #expect(mixed.watches.count == 4 && mixed.meters == 650)
        #expect(mixed.watchEstimate(for: run) == nil && mixed.watchEstimate(for: grouped) == nil)
        #expect(mixed.watchEstimate(for: ungrouped) == "340 次" && mixed.watchEstimate == "累计 340 次")
        #expect(mixed.sets.count == 1 && mixed.reps == 8)
    }

    @Test func captureCombinedEnergyAndAdditionalEditor() async throws {
        let session = FrontendSession()
        session.healthWorkouts = [watch(seconds: 1_200, kcal: 218)]
        try #require(session.saveAdditionalEnergy(65, on: now))
        let day = HealthDiary(today: now, session: session, records: []).day(now)
        #expect(day.energy == 283 && day.additionalEnergy == 65)
        let dashboard = NavigationStack {
            HealthDashboard(today: now, records: [], focus: nil, expanded: .constant(false))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await capture(dashboard, "CombinedEnergy", width: 430, height: 900)
        try await capture(EnergyEditor(day: day).environment(session), "AdditionalEditor", width: 430, height: 620)
    }

    @Test func reviewLayouts() async throws {
        #expect(MuscleDiagram.outlines["front"]?["biceps"]?.isEmpty == false)
        #expect(MuscleDiagram.outlines["back"]?["gluteal"]?.isEmpty == false)
        let session = FrontendSession()
        let dashboard = NavigationStack {
            HealthDashboard(today: now, records: [], focus: nil, expanded: .constant(false))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await capture(dashboard, "Dashboard", height: 840)
        let empty = HealthDiary(today: now, session: session, records: []).report(now)
        try await capture(FitnessAnalysisView(report: empty, journalAvailable: true), "Empty", height: 1560)
        session.healthWorkouts = [watch()]
        let sets = [group("dumbbell_bench_press", secondsAgo: 61, review: false),
                    group("dumbbell_bicep_curl", secondsAgo: 31), group("dumbbell_bicep_curl")]
        let report = HealthDiary(today: now, session: session, records: sets).report(now)
        for scheme in [ColorScheme.light, .dark] {
            try await capture(FitnessAnalysisView(report: report, journalAvailable: true).environment(\.colorScheme, scheme),
                        scheme == .dark ? "Dark" : "Light", height: 1730)
        }
    }

    // 离屏托管，保留 UIScrollView、原生菜单和滑块。只捕获合成用例，不截取应用窗口。
    private func capture<V: View>(_ view: V, _ name: String, width: CGFloat = 430, height: CGFloat) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let parent = UIViewController()
        window.rootViewController = parent
        window.windowLevel = .normal - 1
        window.isUserInteractionEnabled = false
        let dark = name.hasSuffix("Dark")
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.isHidden = false
        defer { window.isHidden = true }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let controller = UIHostingController(rootView: view.frame(width: width, height: height)
            .environment(\.locale, Locale(identifier: "zh_CN")).tint(dark ? Palette.sun : Palette.amber))
        controller.safeAreaRegions = []
        parent.addChild(controller)
        parent.view.addSubview(controller.view)
        controller.view.frame = frame
        controller.didMove(toParent: parent)
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
            controller.view.layer.render(in: context.cgContext)
        }
        let png = try #require(image.pngData())
        #expect(png.count > 20_000)
        Attachment.record(png, named: "Health-\(name).png")
    }
}
