import SwiftUI
import Testing
import TrainingCore
@testable import LymmaPhone

@MainActor struct HealthAnalysisNavigationTests {
    private let day = Date(timeIntervalSince1970: 1_797_739_200)

    private func group(_ id: String, daysAgo: Int = 0, secondsAgo: Double = 60) -> SavedSet {
        let date = SportDates.calendar.date(byAdding: .day, value: -daysAgo, to: day)!.addingTimeInterval(-secondsAgo)
        let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: id, exerciseVersion: 1,
                             finishedAt: date, detectedReps: 8)
        return SavedSet(draft: draft, confirmedReps: 8, revision: 1, restUntil: nil)
    }

    @Test func selectionTracksDayRegionAndMovement() throws {
        let press = group("dumbbell_bench_press")
        let history = group("dumbbell_bench_press", daysAgo: 2)
        let sets = [press, history, history, group("single_arm_dumbbell_row"), group("crunch")]
        let diary = HealthDiary(today: day, session: FrontendSession(), records: sets)
        let report = diary.report(day)
        let chest = FitnessSelection(report: report, focus: .region(.chest))
        #expect(chest.zone?.id == .chest && chest.movement?.reps == 8 && chest.demo == .press && chest.showsFormReview)
        #expect(chest.sources.map(\.sets) == [1, 1])
        let previous = try #require(chest.sources.last)
        let earlier = SportDates.calendar.startOfDay(for: history.draft.finishedAt)
        #expect(previous.route == PhoneRoute.fitnessAnalysis(earlier, focus: .movement("dumbbell_bench_press")))
        let earlierDay = FitnessSelection(report: diary.report(earlier), focus: previous.focus)
        #expect(earlierDay.movement?.sets.first?.draft.setID == history.draft.setID)
        let back = FitnessSelection(report: report, focus: .movement("single_arm_dumbbell_row"))
        #expect(back.zone?.id == .back && back.demo == .row)
        let abs = FitnessSelection(report: report, focus: .region(.abs))
        #expect(abs.zone?.id == .abs && abs.rule?.id == "crunch" && abs.demo == nil)
        let missing = FitnessSelection(report: report, focus: .movement("removed"))
        #expect(missing.movement == nil && missing.demo == nil && missing.zone == nil)
        #expect(report.sets.count == 3 && report.reps == 24)
    }

    @Test func referenceLinksHaveContentWithoutInventingSets() throws {
        let diary = HealthDiary(today: day, session: FrontendSession(), records: [])
        let report = diary.report(day)
        #expect(!report.hasTraining && report.muscleProgress.source == .reference)
        for id in AvatarMuscleZone.allCases {
            let selected = FitnessSelection(report: report, focus: .region(id))
            let zone = try #require(selected.zone)
            let counts: [AvatarMuscleZone: Int] = [.chest: 9, .shoulders: 6, .back: 4, .legs: 10, .abs: 2, .arms: 5]
            #expect(zone.id == id && zone.count == counts[id])
            #expect(zone.importedMovements.reduce(0) { $0 + $1.count } == counts[id])
            #expect(selected.rule?.id == zone.importedMovements.first?.id)
            for item in zone.importedMovements {
                let linked = FitnessSelection(report: report, focus: .guide(item.id))
                #expect(linked.rule?.id == item.id && linked.rule?.primaryZone == id)
                #expect(linked.movement == nil && linked.sources.isEmpty)
            }
            #expect(selected.movement == nil && selected.sources.isEmpty)
            #expect(selected.rule?.primaryZone == id && selected.rule?.cues.isEmpty == false)
        }
        let unavailable = HealthDiary(today: day, session: FrontendSession(), records: nil).report(day)
        #expect(unavailable.muscleProgress.zones.allSatisfy { $0.percent == nil && $0.level == nil })
        #expect(PhoneRoute.fitnessAnalysis(day, focus: .metrics).hidesSportTabs)
        #expect(PhoneRoute.fitnessAnalysis(day) != PhoneRoute.fitnessAnalysis(day, focus: .metrics))
    }

    @Test func outdoorMetricsStaySeparateFromTrainingReference() {
        let session = FrontendSession()
        let meta = WatchSessionMeta(id: UUID(), startDate: day.addingTimeInterval(-120), endDate: day,
                                    sampleRate: 1, sampleCount: 120, activityName: "户外跑步",
                                    steps: 360, distanceMeters: 500, kind: .route)
        session.healthWorkouts = [.init(id: meta.id, meta: meta, totalSets: 0, totalReps: 0,
                                        totalHandTravelMeters: 0, peakExplosiveness: 0,
                                        routeSummary: nil, isFinalFile: true, storedAt: day)]
        let report = HealthDiary(today: day, session: session, records: []).report(day)
        #expect(report.runningOnly && report.meters == 500 && report.steps == 360)
        #expect(report.muscleProgress.source == .reference)
        let metrics = FitnessSelection(report: report, focus: .metrics)
        #expect(metrics.movement == nil && metrics.rule == nil && metrics.demo == nil)
        let shoulder = FitnessSelection(report: report, focus: .region(.shoulders))
        #expect(shoulder.demo == .raise && shoulder.sources.isEmpty)
        #expect(shoulder.movement == nil && report.sets.isEmpty)
    }

    @Test func muscleDiagramHitTestingMatchesVisibleRegions() throws {
        let size = CGSize(width: 180, height: 320)
        for (back, part, expected) in [(false, "chest", AvatarMuscleZone.chest), (false, "abs", .abs),
                                        (true, "upperBack", .back), (true, "hamstring", .legs)] {
            let shape = try #require(MuscleDiagram.outlines[back ? "back" : "front"]?[part])
            let bounds = shape.boundingRect
            let point = try #require(stride(from: bounds.minX, through: bounds.maxX, by: 2).lazy.map {
                CGPoint(x: $0, y: bounds.midY)
            }.first { shape.contains($0) })
            let scale = min(size.width / 727, size.height / 1280)
            let viewPoint = CGPoint(x: point.x * scale + (size.width - 727 * scale) / 2,
                                    y: point.y * scale + (size.height - 1280 * scale) / 2)
            #expect(MuscleDiagram.hit(at: viewPoint, size: size, back: back) == expected)
        }
        #expect(MuscleDiagram.hit(at: .zero, size: size, back: false) == nil)
    }

    @Test func allExerciseGuidesResolveByID() async throws {
        let session = FrontendSession()
        let first = HealthDiary(today: day, session: session, records: []).report(day)
        for definition in ExerciseCatalog.all {
            let selected = FitnessSelection(report: first, focus: .guide(definition.id))
            #expect(selected.rule?.id == definition.id && selected.zone?.id == definition.primaryZone)
            #expect(selected.rule?.cues == definition.cues)
            #expect(selected.demo != nil || ExercisePoseGuide.supports(definition.id))
        }
        for record in FreeExerciseCatalog.all where record.hasGuidance {
            let guide = try #require(FitnessGuide.lookup(record.id))
            #expect(guide.id == record.effectiveID && !guide.cues.isEmpty)
            #expect(FitnessGuide.lookup(guide.id)?.id == guide.id)
        }
        let items = FitnessGuide.matches(region: .arms, query: "哑铃")
        #expect(items.contains { $0.id == "dumbbell_overhead_tricep_extension" })
        #expect(items.allSatisfy { $0.primaryZone == .arms && $0.equipment == .dumbbell })
        let record = try #require(FreeExerciseCatalog.all.first {
            $0.hasGuidance && $0.mappedInternalDefinition == nil && !$0.primaryZones.isEmpty
        })
        let report = HealthDiary(today: day, session: session, records: [group(record.id)]).report(day)
        let actual = FitnessSelection(report: report, focus: .movement(record.id))
        #expect(actual.movement?.reps == 8 && actual.demo == nil && !actual.showsFormReview)
        #expect(actual.rule?.cues == record.instructions && actual.zone?.id == record.primaryZones.first)
        let view = NavigationStack {
            FitnessAnalysisView(report: report, journalAvailable: true, focus: .movement(record.id))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await IsolatedPhoneLayout.capture(view, "Health-Exercise", height: 1250)
        let library = FitnessExerciseLibrary(region: .arms) { _ in }
        try await IsolatedPhoneLayout.capture(library, "Health-Library", height: 920)
    }

    @Test func plateauChartUsesAssessmentAndSharedSeries() async throws {
        let trend = FatLossTrend.imported(endingAt: SportDates.key(day))
        let session = FrontendSession()
        let card = PlateauCurveCard(today: day, trend: trend)
        #expect(trend.assessment.status == .suspectedPlateau)
        #expect(card.series.count == 28)
        #expect(card.series.first?.weight == 70.8 && card.series.last?.weight == 69.1)
        #expect(card.plateauStart == 15)
        let view = card.padding(16).background(Palette.homeCanvas).environment(session)
        try await IsolatedPhoneLayout.capture(view, "Health-Plateau", height: 580)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = day
        let store = LocalBodyMetricsStore(folder: folder.appending(path: "Body"), now: { now })
        let food = LocalNutritionStore(folder: folder.appending(path: "Food"))
        for offset in 0..<14 {
            let date = SportDates.calendar.date(byAdding: .day, value: -offset, to: day)!
            _ = try await store.saveWeight(70 + Double(offset) * 0.2, for: SportDates.key(date))
            if offset == 0 || offset == 13 {
                let loaded = await FatLossTrend.load(endingAt: SportDates.key(day), bodyMetricsStore: store,
                                                     nutritionStore: food, activeTrainingDaysLast14: 5)
                let measured = try #require(loaded)
                let chart = PlateauCurveCard(today: day, trend: measured)
                #expect(chart.series.count == 28 && chart.series.last?.weight == 70)
                if offset == 13 {
                    #expect(chart.plateauStart == nil && measured.assessment.status == .progressing)
                }
            }
        }
    }

    @Test func captureTrainingRegionLayouts() async throws {
        let session = FrontendSession()
        let empty = NavigationStack {
            HealthDashboard(today: day, records: [], focus: nil, expanded: .constant(false))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await IsolatedPhoneLayout.capture(empty, "Health-Reference", height: 1280)
        let imported = HealthDiary(today: day, session: session, records: []).report(day)
        let abdominal = NavigationStack {
            FitnessAnalysisView(report: imported, journalAvailable: true, focus: .region(.abs))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await IsolatedPhoneLayout.capture(abdominal, "Health-Imported", height: 1260)
        let records = [group("dumbbell_bench_press"), group("crunch"), group("dumbbell_bicep_curl")]
            + (0..<9).map { group("single_arm_dumbbell_row", daysAgo: $0 % 3) }
        let report = HealthDiary(today: day, session: session, records: records).report(day)
        session.healthRegion = .back
        let dashboard = NavigationStack {
            HealthDashboard(today: day, records: records, focus: nil, expanded: .constant(false))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await IsolatedPhoneLayout.capture(dashboard.environment(\.colorScheme, .dark), "Health-DarkBack", height: 1450)
        let detail = NavigationStack {
            FitnessAnalysisView(report: report, journalAvailable: true, focus: .region(.back))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }.environment(session)
        try await IsolatedPhoneLayout.capture(detail, "Health-BackSource", height: 1620)
        let large = TrainingRegions(progress: report.muscleProgress, selected: .chest) { _ in }
            .healthGroup().padding(16).background(Palette.homeCanvas)
            .environment(\.dynamicTypeSize, .accessibility2)
        try await IsolatedPhoneLayout.capture(large, "Health-LargeText", width: 375, height: 1150)
    }
}

@MainActor enum IsolatedPhoneLayout {
    // 离屏托管，保留 UIScrollView、原生菜单和滑块。只捕获合成用例，不截取应用窗口。
    @discardableResult static func capture<V: View>(_ view: V, _ name: String, width: CGFloat = 430, height: CGFloat,
                                          waitForComposition: Bool = false) async throws -> UIImage {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let parent = UIViewController()
        window.rootViewController = parent
        window.windowLevel = .normal - 1
        window.isUserInteractionEnabled = false
        window.overrideUserInterfaceStyle = name.contains("Dark") ? .dark : .light
        window.isHidden = false
        defer { window.isHidden = true }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let controller = UIHostingController(rootView: view.frame(width: width, height: height)
            .environment(\.locale, Locale(identifier: "zh_CN")).tint(name.contains("Dark") ? Palette.sun : Palette.amber))
        controller.safeAreaRegions = []
        parent.addChild(controller)
        parent.view.addSubview(controller.view)
        controller.view.frame = frame
        controller.didMove(toParent: parent)
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: frame.size, format: format)
        var image = renderer.image { context in
            controller.view.layer.render(in: context.cgContext)
        }
        // Swift Charts、滚动数字及材质首次合成可能晚于布局，包含这些元素的页面等待完整刷新。
        if waitForComposition || (image.pngData()?.count ?? 0) <= 20_000 {
            try await Task.sleep(for: .milliseconds(waitForComposition ? 550 : 300))
            controller.view.layoutIfNeeded()
            image = renderer.image { _ in
                controller.view.drawHierarchy(in: frame, afterScreenUpdates: true)
            }
        }
        let png = try #require(image.pngData())
        #expect(png.count > 20_000)
        if waitForComposition {
            let top = try #require(image.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: width, height: height / 2)))
            let firstHalf = try #require(UIImage(cgImage: top).pngData())
            #expect(firstHalf.count > 20_000)
        }
        Attachment.record(png, named: "Layout-\(name).png")
        return image
    }
}
