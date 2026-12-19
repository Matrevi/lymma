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

    private func group(_ id: String, secondsAgo: Double = 1, review: Bool = true) -> SavedSet {
        let evaluation = (0..<8).map { index in
            RepEvaluationSummary(repIndex: index + 1, startMs: 0, peakMs: 1400, endMs: 3000,
                                 concentricMs: 1400, eccentricMs: 1600,
                                 triggeredCues: index == 1 ? [.curlElbowDrift] : [])
        }
        let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: id, exerciseVersion: 1,
                             finishedAt: now.addingTimeInterval(-secondsAgo), detectedReps: 8,
                             cameraReview: review ? CameraSetReview(evaluation) : nil)
        return SavedSet(draft: draft, confirmedReps: 8, revision: 1, restUntil: nil)
    }

    @Test func watchAndManualStaySeparateAcrossDays() throws {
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
        session.energy = .manual(day: now, calories: 0)
        #expect(diary().series(7, ending: now).last?.energy == 0)
        session.energySource = .watch
        #expect(diary().series(7, ending: now).last?.energy == 18)
        session.energySource = .manual
        #expect(diary().day(now).energy == 0)
        session.healthWorkouts = [watch(bpm: nil, kcal: 0, kind: .route)]
        let running = diary().report(now)
        #expect(running.runningOnly && running.heartRate == nil && running.watchEnergy == nil)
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
        window.overrideUserInterfaceStyle = name == "Dark" ? .dark : .light
        window.isHidden = false
        defer { window.isHidden = true }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let controller = UIHostingController(rootView: view.frame(width: width, height: height)
            .environment(\.locale, Locale(identifier: "zh_CN")).tint(name == "Dark" ? Palette.sun : Palette.amber))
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
