#if DEBUG
import Foundation
import TrainingCore

/// 纯合成数据的 Apple Watch 力量训练桩，供 SwiftUI Preview 与 WatchUITests 使用。
/// 严禁在此处调用任何 HealthKit、CoreMotion 或 WatchConnectivity 系统接口。
actor WorkoutStub: WatchStrengthControlling {
    enum Scenario: Sendable, Equatable {
        case interactive
        case saved
        case interrupted
        case denied
        case restActive
        case linkProposed
        case runningCardio
        case strengthCandidate
    }

    private let scenario: Scenario
    private var sessionID: UUID?
    private var phase: WorkoutPhase
    private var baseElapsedMs: Int64
    private var runningSince: ContinuousClock.Instant?
    private var heartRateBPM: Double?
    private var activeKcal: Double?
    private var lastConfirmedReps: Int?
    private var restUntil: Date?
    private var activeCardioPaceSecondsPerKm: Double?
    private var exportedFileCount = 0
    private var extras: WatchWorkoutExtras

    private var snapshotObservers: [UUID: AsyncStream<WorkoutSnapshot>.Continuation] = [:]
    private var extrasObservers: [UUID: AsyncStream<WatchWorkoutExtras>.Continuation] = [:]
    private var ticker: Task<Void, Never>?

    init(scenario: Scenario = .interactive, initialPhase: WorkoutPhase? = nil) {
        self.scenario = scenario

        let now = Date()
        let syntheticSessionID = UUID(uuidString: "11111111-2222-3333-4444-555555555555") ?? UUID()
        let activeTelemetry = WristTelemetrySummary(
            requestedRateHz: 50,
            actualRateHz: 49.8,
            sampleCount: 1_200,
            maxGapMs: 24,
            droppedPackets: 0,
            currentAngularVelocityDegPerSec: 22.5,
            peakAngularVelocityDegPerSec: 172.0,
            hasGap: false
        )

        switch scenario {
        case .interactive:
            let resolvedPhase = initialPhase ?? .idle
            self.phase = resolvedPhase
            if resolvedPhase == .running || resolvedPhase == .paused {
                self.sessionID = syntheticSessionID
                self.baseElapsedMs = resolvedPhase == .paused ? 3_599_000 : 125_000
                self.runningSince = resolvedPhase == .running ? .now : nil
                self.heartRateBPM = 128
                self.activeKcal = 86
                self.lastConfirmedReps = 8
                self.restUntil = nil
                self.activeCardioPaceSecondsPerKm = nil
                self.extras = WatchWorkoutExtras(
                    linkState: .unlinked,
                    wearSide: .left,
                    telemetrySummary: activeTelemetry,
                    lastConfirmedExerciseID: "dumbbell_bicep_curl",
                    requiresUpgrade: false,
                    isRecoveringReceipt: false,
                    healthSaveMessage: nil
                )
            } else {
                self.sessionID = nil
                self.baseElapsedMs = 0
                self.runningSince = nil
                self.heartRateBPM = nil
                self.activeKcal = nil
                self.lastConfirmedReps = nil
                self.restUntil = nil
                self.activeCardioPaceSecondsPerKm = nil
                self.extras = .empty
            }

        case .saved:
            self.sessionID = syntheticSessionID
            self.phase = initialPhase ?? .saved
            self.baseElapsedMs = 2_145_000
            self.runningSince = nil
            self.heartRateBPM = 132
            self.activeKcal = 188
            self.lastConfirmedReps = 10
            self.restUntil = nil
            self.activeCardioPaceSecondsPerKm = nil
            self.extras = WatchWorkoutExtras(
                linkState: .linked(sessionID: syntheticSessionID, clockOffsetMs: 120),
                wearSide: .left,
                telemetrySummary: activeTelemetry,
                lastConfirmedExerciseID: "dumbbell_bicep_curl",
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: "共 35 分 45 秒力量训练"
            )

        case .interrupted:
            self.sessionID = syntheticSessionID
            self.phase = initialPhase ?? .interrupted
            self.baseElapsedMs = 960_000
            self.runningSince = nil
            self.heartRateBPM = nil
            self.activeKcal = nil
            self.lastConfirmedReps = nil
            self.restUntil = nil
            self.activeCardioPaceSecondsPerKm = nil
            self.extras = WatchWorkoutExtras(
                linkState: .unlinked,
                wearSide: .left,
                telemetrySummary: .unavailable,
                lastConfirmedExerciseID: nil,
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: "检测到未收尾的本机收据，未自动重开第二场训练"
            )

        case .denied:
            self.sessionID = nil
            self.phase = initialPhase ?? .idle
            self.baseElapsedMs = 0
            self.runningSince = nil
            self.heartRateBPM = nil
            self.activeKcal = nil
            self.lastConfirmedReps = nil
            self.restUntil = nil
            self.activeCardioPaceSecondsPerKm = nil
            self.extras = .empty

        case .restActive:
            self.sessionID = syntheticSessionID
            self.phase = initialPhase ?? .running
            self.baseElapsedMs = 845_000
            self.runningSince = (initialPhase ?? .running) == .running ? .now : nil
            self.heartRateBPM = 134
            self.activeKcal = 96
            self.lastConfirmedReps = 10
            self.restUntil = now.addingTimeInterval(75)
            self.activeCardioPaceSecondsPerKm = nil
            self.extras = WatchWorkoutExtras(
                linkState: .linked(sessionID: syntheticSessionID, clockOffsetMs: 120),
                wearSide: .left,
                telemetrySummary: activeTelemetry,
                lastConfirmedExerciseID: "dumbbell_bicep_curl",
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: nil
            )

        case .linkProposed:
            let proposedID = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee") ?? UUID()
            let handshake = SessionHandshake(
                sessionID: proposedID,
                initiator: .phone,
                issuedAtUTC: now,
                senderClockUnixMs: Int64(now.timeIntervalSince1970 * 1000)
            )
            self.sessionID = syntheticSessionID
            self.phase = initialPhase ?? .running
            self.baseElapsedMs = 420_000
            self.runningSince = (initialPhase ?? .running) == .running ? .now : nil
            self.heartRateBPM = 126
            self.activeKcal = 54
            self.lastConfirmedReps = nil
            self.restUntil = nil
            self.activeCardioPaceSecondsPerKm = nil
            self.extras = WatchWorkoutExtras(
                linkState: .pendingConfirmation(handshake),
                wearSide: .left,
                telemetrySummary: activeTelemetry,
                lastConfirmedExerciseID: nil,
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: nil
            )

        case .runningCardio:
            let resolvedPhase = initialPhase ?? .running
            self.sessionID = syntheticSessionID
            self.phase = resolvedPhase
            self.baseElapsedMs = 395_000
            self.runningSince = resolvedPhase == .running ? .now : nil
            self.heartRateBPM = 152
            self.activeKcal = 112
            self.lastConfirmedReps = nil
            self.restUntil = nil
            self.activeCardioPaceSecondsPerKm = 318
            self.extras = WatchWorkoutExtras(
                linkState: .unlinked,
                wearSide: .left,
                telemetrySummary: .unavailable,
                lastConfirmedExerciseID: nil,
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: nil,
                activityKind: .running,
                cardioMetrics: CardioMetrics(
                    distanceMeters: 1_240,
                    paceSecondsPerKm: resolvedPhase == .paused ? nil : 318,
                    stepCount: 1_480,
                    cadenceStepsPerMinute: 168,
                    gpsPointCount: 42,
                    isLocationAvailable: true
                ),
                repCandidate: nil
            )

        case .strengthCandidate:
            let resolvedPhase = initialPhase ?? .running
            self.sessionID = syntheticSessionID
            self.phase = resolvedPhase
            self.baseElapsedMs = 265_000
            self.runningSince = resolvedPhase == .running ? .now : nil
            self.heartRateBPM = 130
            self.activeKcal = 64
            self.lastConfirmedReps = nil
            self.restUntil = nil
            self.activeCardioPaceSecondsPerKm = nil
            self.extras = WatchWorkoutExtras(
                linkState: .unlinked,
                wearSide: .left,
                telemetrySummary: activeTelemetry,
                lastConfirmedExerciseID: nil,
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: nil,
                activityKind: .strength,
                cardioMetrics: nil,
                repCandidate: WatchRepCandidateSummary(
                    exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
                    candidateReps: 7,
                    isCalibrated: true,
                    isPendingReview: true,
                    stillnessSeconds: 4.6,
                    cadenceSecondsPerRep: 2.3,
                    wearSide: .left,
                    hasGaps: false
                )
            )
        }
    }

    // MARK: - WatchTraining

    func snapshots() -> AsyncStream<WorkoutSnapshot> {
        let key = UUID()
        let (stream, continuation) = AsyncStream<WorkoutSnapshot>.makeStream(bufferingPolicy: .bufferingNewest(1))
        snapshotObservers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.unsubscribeSnapshot(key) }
        }
        continuation.yield(currentSnapshot())
        refreshTicker()
        return stream
    }

    func startStrength() {
        startWorkout(kind: .strength, exerciseID: nil)
    }

    func startWorkout(kind: WorkoutActivityKind, exerciseID: String?) {
        guard phase == .idle else { return }

        if scenario == .denied {
            phase = .failed(.denied)
            activeCardioPaceSecondsPerKm = nil
            extras = .empty
            refreshTicker()
            publishSnapshot()
            publishExtras()
            return
        }

        sessionID = UUID()
        phase = .running
        baseElapsedMs = 0
        runningSince = .now
        lastConfirmedReps = nil
        restUntil = nil
        exportedFileCount = 0

        if kind.isCardio {
            heartRateBPM = kind == .running ? 148 : 112
            activeKcal = kind == .running ? 92 : 48
            activeCardioPaceSecondsPerKm = 318
            extras = WatchWorkoutExtras(
                linkState: .unlinked,
                wearSide: .left,
                telemetrySummary: .unavailable,
                lastConfirmedExerciseID: nil,
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: nil,
                activityKind: kind,
                cardioMetrics: CardioMetrics(
                    distanceMeters: 1_240,
                    paceSecondsPerKm: 318,
                    stepCount: 1_480,
                    cadenceStepsPerMinute: 168,
                    gpsPointCount: 36,
                    isLocationAvailable: true
                ),
                repCandidate: nil
            )
        } else {
            heartRateBPM = 128
            activeKcal = 42
            activeCardioPaceSecondsPerKm = nil
            let candidate: WatchRepCandidateSummary? = scenario == .strengthCandidate
                ? WatchRepCandidateSummary(
                    exerciseID: exerciseID ?? SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
                    candidateReps: 7,
                    isCalibrated: true,
                    isPendingReview: true,
                    stillnessSeconds: 4.6,
                    cadenceSecondsPerRep: 2.3,
                    wearSide: .left,
                    hasGaps: false
                )
                : nil
            extras = WatchWorkoutExtras(
                linkState: .unlinked,
                wearSide: .left,
                telemetrySummary: WristTelemetrySummary(
                    requestedRateHz: 50,
                    actualRateHz: 49.9,
                    sampleCount: 500,
                    maxGapMs: 22,
                    droppedPackets: 0,
                    currentAngularVelocityDegPerSec: 18.0,
                    peakAngularVelocityDegPerSec: 142.0,
                    hasGap: false
                ),
                lastConfirmedExerciseID: nil,
                requiresUpgrade: false,
                isRecoveringReceipt: false,
                healthSaveMessage: nil,
                activityKind: .strength,
                cardioMetrics: nil,
                repCandidate: candidate
            )
        }

        refreshTicker()
        publishExtras()
        publishSnapshot()
    }

    func pause() {
        guard phase == .running else { return }
        freezeElapsed()
        phase = .paused
        if extras.activityKind.isCardio, let cardio = extras.cardioMetrics {
            if let existingPace = cardio.paceSecondsPerKm {
                activeCardioPaceSecondsPerKm = existingPace
            }
            extras = WatchWorkoutExtras(
                linkState: extras.linkState,
                wearSide: extras.wearSide,
                telemetrySummary: extras.telemetrySummary,
                lastConfirmedExerciseID: extras.lastConfirmedExerciseID,
                requiresUpgrade: extras.requiresUpgrade,
                isRecoveringReceipt: extras.isRecoveringReceipt,
                healthSaveMessage: extras.healthSaveMessage,
                activityKind: extras.activityKind,
                cardioMetrics: CardioMetrics(
                    distanceMeters: cardio.distanceMeters,
                    paceSecondsPerKm: nil,
                    stepCount: cardio.stepCount,
                    cadenceStepsPerMinute: cardio.cadenceStepsPerMinute,
                    gpsPointCount: cardio.gpsPointCount,
                    isLocationAvailable: cardio.isLocationAvailable
                ),
                repCandidate: extras.repCandidate
            )
            publishExtras()
        }
        refreshTicker()
        publishSnapshot()
    }

    func resume() {
        guard phase == .paused else { return }
        runningSince = .now
        phase = .running
        if extras.activityKind.isCardio, let cardio = extras.cardioMetrics {
            extras = WatchWorkoutExtras(
                linkState: extras.linkState,
                wearSide: extras.wearSide,
                telemetrySummary: extras.telemetrySummary,
                lastConfirmedExerciseID: extras.lastConfirmedExerciseID,
                requiresUpgrade: extras.requiresUpgrade,
                isRecoveringReceipt: extras.isRecoveringReceipt,
                healthSaveMessage: extras.healthSaveMessage,
                activityKind: extras.activityKind,
                cardioMetrics: CardioMetrics(
                    distanceMeters: cardio.distanceMeters,
                    paceSecondsPerKm: activeCardioPaceSecondsPerKm ?? 318,
                    stepCount: cardio.stepCount,
                    cadenceStepsPerMinute: cardio.cadenceStepsPerMinute,
                    gpsPointCount: cardio.gpsPointCount,
                    isLocationAvailable: cardio.isLocationAvailable
                ),
                repCandidate: extras.repCandidate
            )
            publishExtras()
        }
        refreshTicker()
        publishSnapshot()
    }

    func finishAndSave() {
        guard phase == .running || phase == .paused else { return }
        freezeElapsed()
        restUntil = nil
        phase = .saved
        let finalizedCardio: CardioMetrics? = extras.cardioMetrics.map { cardio in
            CardioMetrics(
                distanceMeters: cardio.distanceMeters,
                paceSecondsPerKm: nil,
                stepCount: cardio.stepCount,
                cadenceStepsPerMinute: cardio.cadenceStepsPerMinute,
                gpsPointCount: cardio.gpsPointCount,
                isLocationAvailable: cardio.isLocationAvailable
            )
        }
        extras = WatchWorkoutExtras(
            linkState: extras.linkState,
            wearSide: extras.wearSide,
            telemetrySummary: extras.telemetrySummary,
            lastConfirmedExerciseID: extras.lastConfirmedExerciseID,
            requiresUpgrade: extras.requiresUpgrade,
            isRecoveringReceipt: false,
            healthSaveMessage: nil,
            activityKind: extras.activityKind,
            cardioMetrics: finalizedCardio,
            repCandidate: extras.repCandidate
        )
        refreshTicker()
        publishExtras()
        publishSnapshot()
    }

    // MARK: - WatchStrengthControlling

    func extrasSnapshots() -> AsyncStream<WatchWorkoutExtras> {
        let key = UUID()
        let (stream, continuation) = AsyncStream<WatchWorkoutExtras>.makeStream(bufferingPolicy: .bufferingNewest(1))
        extrasObservers[key] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.unsubscribeExtras(key) }
        }
        continuation.yield(extras)
        return stream
    }

    func acceptLinkProposal(_ handshake: SessionHandshake) {
        extras = WatchWorkoutExtras(
            linkState: .linked(sessionID: handshake.sessionID, clockOffsetMs: 80),
            wearSide: extras.wearSide,
            telemetrySummary: extras.telemetrySummary,
            lastConfirmedExerciseID: extras.lastConfirmedExerciseID,
            requiresUpgrade: extras.requiresUpgrade,
            isRecoveringReceipt: extras.isRecoveringReceipt,
            healthSaveMessage: extras.healthSaveMessage,
            activityKind: extras.activityKind,
            cardioMetrics: extras.cardioMetrics,
            repCandidate: extras.repCandidate
        )
        publishExtras()
    }

    func declineLinkProposal(_ handshake: SessionHandshake) {
        extras = WatchWorkoutExtras(
            linkState: .unlinked,
            wearSide: extras.wearSide,
            telemetrySummary: extras.telemetrySummary,
            lastConfirmedExerciseID: extras.lastConfirmedExerciseID,
            requiresUpgrade: extras.requiresUpgrade,
            isRecoveringReceipt: extras.isRecoveringReceipt,
            healthSaveMessage: extras.healthSaveMessage,
            activityKind: extras.activityKind,
            cardioMetrics: extras.cardioMetrics,
            repCandidate: extras.repCandidate
        )
        publishExtras()
    }

    func skipRest() {
        guard restUntil != nil else { return }
        restUntil = nil
        publishSnapshot()
    }

    func extendRest(by seconds: TimeInterval) {
        guard seconds > 0 else { return }
        let anchor = max(restUntil ?? Date(), Date())
        restUntil = anchor.addingTimeInterval(seconds)
        publishSnapshot()
    }

    func dismissTerminalState() {
        switch phase {
        case .saved, .interrupted, .failed:
            sessionID = nil
            phase = .idle
            baseElapsedMs = 0
            runningSince = nil
            heartRateBPM = nil
            activeKcal = nil
            lastConfirmedReps = nil
            restUntil = nil
            activeCardioPaceSecondsPerKm = nil
            exportedFileCount = 0
            extras = .empty
            refreshTicker()
            publishExtras()
            publishSnapshot()
        default:
            break
        }
    }

    func recoverIfNeeded() {
        // 合成桩默认无待恢复磁盘收据；各场景通过 `Scenario` 直接配置。
    }

    func resetCandidateForNextSet() {
        guard let existing = extras.repCandidate else { return }
        let cleared = WatchRepCandidateSummary(
            exerciseID: existing.exerciseID,
            candidateReps: 0,
            isCalibrated: existing.isCalibrated,
            isPendingReview: false,
            stillnessSeconds: 0,
            cadenceSecondsPerRep: nil,
            wearSide: existing.wearSide,
            hasGaps: false
        )
        extras = WatchWorkoutExtras(
            linkState: extras.linkState,
            wearSide: extras.wearSide,
            telemetrySummary: extras.telemetrySummary,
            lastConfirmedExerciseID: extras.lastConfirmedExerciseID,
            requiresUpgrade: extras.requiresUpgrade,
            isRecoveringReceipt: extras.isRecoveringReceipt,
            healthSaveMessage: extras.healthSaveMessage,
            activityKind: extras.activityKind,
            cardioMetrics: extras.cardioMetrics,
            repCandidate: cleared
        )
        publishExtras()
    }

    func exportMTraceFile() -> URL? {
        guard let sessionID,
              extras.activityKind == .strength,
              let candidate = extras.repCandidate else {
            return nil
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lymma-stub-\(sessionID.uuidString).mtrace.jsonl")
        guard let payload = try? MTraceExporter.encodeJSONL(
            sessionID: sessionID,
            exerciseID: candidate.exerciseID,
            wearSide: candidate.wearSide,
            samples: [],
            summary: candidate
        ) else {
            return nil
        }
        guard (try? payload.write(to: url, options: .atomic)) != nil else {
            return nil
        }
        exportedFileCount += 1
        return url
    }

    func diagnosticsSnapshot() -> WatchDiagnosticsSnapshot {
        let linkedID: UUID?
        let isPendingLink: Bool
        switch extras.linkState {
        case .linked(let sessionID, _):
            linkedID = sessionID
            isPendingLink = false
        case .pendingConfirmation:
            linkedID = nil
            isPendingLink = true
        case .unlinked:
            linkedID = nil
            isPendingLink = false
        }

        let wcReachable: Bool
        if linkedID != nil || isPendingLink {
            wcReachable = true
        } else if scenario == .interrupted {
            wcReachable = false
        } else {
            wcReachable = true
        }

        let pendingAckCount: Int = scenario == .interrupted ? 1 : 0
        let pendingSegmentCount: Int = (scenario == .strengthCandidate || scenario == .interrupted) ? 1 : 0
        let pendingFileCount: Int = exportedFileCount + ((scenario == .runningCardio && (phase == .paused || phase == .saved)) ? 1 : 0)

        let receiptStatus: String
        switch phase {
        case .idle:
            receiptStatus = "无活跃收据"
        case .requestingAccess:
            receiptStatus = "请求授权中（未建收据）"
        case .running:
            receiptStatus = "活跃收据（训练中）"
        case .paused:
            receiptStatus = "活跃收据（已暂停）"
        case .ending:
            receiptStatus = "收尾核销中"
        case .saved:
            receiptStatus = "已核销（已存 Apple 健康）"
        case .interrupted:
            receiptStatus = "存在未收尾收据（待核对）"
        case .failed(.denied):
            receiptStatus = "无收据（未获健康授权）"
        case .failed:
            receiptStatus = "异常保留（待核对）"
        }

        return WatchDiagnosticsSnapshot(
            wcSupported: true,
            wcActivated: true,
            wcReachable: wcReachable,
            linkedSessionID: linkedID,
            pendingAckCount: pendingAckCount,
            pendingSegmentCount: pendingSegmentCount,
            pendingFileCount: pendingFileCount,
            droppedTelemetryPackets: extras.telemetrySummary.droppedPackets,
            requestedTelemetryHz: extras.telemetrySummary.requestedRateHz,
            actualTelemetryHz: extras.telemetrySummary.actualRateHz,
            wearSide: extras.wearSide,
            receiptStatus: receiptStatus,
            hapticsDisabledDuringHR: true
        )
    }

    // MARK: - Internal Helpers

    private func unsubscribeSnapshot(_ key: UUID) {
        snapshotObservers[key] = nil
        refreshTicker()
    }

    private func unsubscribeExtras(_ key: UUID) {
        extrasObservers[key] = nil
    }

    private func freezeElapsed() {
        guard let since = runningSince else { return }
        let delta = since.duration(to: .now).components
        let deltaMs = delta.seconds * 1_000 + delta.attoseconds / 1_000_000_000_000_000
        baseElapsedMs += max(0, deltaMs)
        runningSince = nil
    }

    private func currentElapsedMs() -> Int64 {
        guard let since = runningSince else { return baseElapsedMs }
        let delta = since.duration(to: .now).components
        let deltaMs = delta.seconds * 1_000 + delta.attoseconds / 1_000_000_000_000_000
        return baseElapsedMs + max(0, deltaMs)
    }

    private func currentSnapshot() -> WorkoutSnapshot {
        WorkoutSnapshot(
            sessionID: sessionID,
            phase: phase,
            elapsedMs: currentElapsedMs(),
            heartRateBPM: heartRateBPM,
            activeKcal: activeKcal,
            lastConfirmedReps: lastConfirmedReps,
            restUntil: restUntil
        )
    }

    private func publishSnapshot() {
        let value = currentSnapshot()
        for continuation in snapshotObservers.values {
            continuation.yield(value)
        }
    }

    private func publishExtras() {
        for continuation in extrasObservers.values {
            continuation.yield(extras)
        }
    }

    private func refreshTicker() {
        guard phase == .running, runningSince != nil, !snapshotObservers.isEmpty else {
            ticker?.cancel()
            ticker = nil
            return
        }
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                await self?.publishSnapshot()
            }
        }
    }
}
#endif
