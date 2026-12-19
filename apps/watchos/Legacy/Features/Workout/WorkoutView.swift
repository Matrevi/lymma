import SwiftUI
import TrainingCore

/// Apple Watch 力量训练主界面。
/// 遵循纯黑 `#000000` 底色、抬腕先读状态、数码表冠纵向分页、腕落隐私降频及采心率期零触感规范。
/// 视图关闭或离开前台时绝不自动调用 `finishAndSave()`。
struct WorkoutView: View {
    let training: any WatchTraining

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var snapshot: WorkoutSnapshot?
    @State private var extras: WatchWorkoutExtras = .empty
    @State private var bufferedSnapshot: WorkoutSnapshot?
    @State private var bufferedExtras: WatchWorkoutExtras?
    @State private var selectedPage: ActivePage
    @State private var selectedActivity: WorkoutActivityKind = .strength
    @State private var selectedExercise: SupportedWatchCandidateExercise = .dumbbell_bicep_curl
    @State private var confirmingEnd = false
    @State private var showingDiagnostics = false
    @State private var ending = false
    @State private var isStarting = false
    @State private var isTogglingPause = false
    @State private var isSubmittingLink = false
    @State private var isDismissingTerminal = false
    @State private var isResettingCandidate = false
    @State private var isExportingMTrace = false
    @State private var mTraceStatusMessage: String?
    @State private var activeRestUntil: Date?
    @State private var completedRestDeadlines: Set<Date> = []
    @State private var announcedRestDeadlines: Set<Date> = []
    @State private var lastAnnouncedPhase: WorkoutPhase?

    enum ActivePage: Hashable {
        case main
        case telemetryAndLink
        case rest
    }

    private let sun = Color("Sun")
    private let heartRed = Color("HeartRed")
    private let savedGreen = Color("SavedGreen")
    private let restBlue = Color("RestBlue")
    private let adjustAmber = Color("AdjustAmber")
    private let failedRed = Color("FailedRed")

    private var strengthController: (any WatchStrengthControlling)? {
        training as? any WatchStrengthControlling
    }

    private var isLinked: Bool {
        if case .linked = extras.linkState {
            return true
        }
        return false
    }

    init(training: any WatchTraining, initialPage: ActivePage = .main) {
        self.training = training
        _selectedPage = State(initialValue: initialPage)
    }

    nonisolated static func duration(_ milliseconds: Int64) -> String {
        let seconds = max(0, milliseconds / 1000)
        let minutes = String(format: "%02lld:%02lld", seconds % 3600 / 60, seconds % 60)
        return seconds < 3600 ? minutes : "\(seconds / 3600):\(minutes)"
    }

    nonisolated static func coarseDuration(_ milliseconds: Int64) -> String {
        let seconds = max(0, milliseconds / 1000)
        let minutes = String(format: "%02lld:--", seconds % 3600 / 60)
        return seconds < 3600 ? minutes : "\(seconds / 3600):\(minutes)"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            contentView
                .sheet(isPresented: $showingDiagnostics) {
                    DiagnosticsSheetView { [training] in
                        if let controller = training as? any WatchStrengthControlling {
                            return await controller.diagnosticsSnapshot()
                        }
                        return .unavailable
                    }
                }
        }
        .preferredColorScheme(.dark)
        .transaction { transaction in
            if reduceMotion || isLuminanceReduced {
                transaction.animation = nil
            }
        }
        .task {
            for await value in await training.snapshots() {
                handleSnapshot(value)
            }
        }
        .task {
            guard let controller = strengthController else { return }
            for await value in await controller.extrasSnapshots() {
                handleExtras(value)
            }
        }
        .task {
            guard let controller = strengthController else { return }
            await controller.recoverIfNeeded()
        }
        .onChange(of: isLuminanceReduced) { _, reduced in
            guard !reduced else { return }
            if let bufferedSnapshot {
                handleSnapshot(bufferedSnapshot, forceCommit: true)
            }
            if let bufferedExtras {
                handleExtras(bufferedExtras, forceCommit: true)
            }
        }
        .task(id: activeRestUntil) {
            guard let deadline = activeRestUntil else { return }
            let remaining = deadline.timeIntervalSinceNow
            if remaining > 0 {
                do {
                    try await Task.sleep(for: .seconds(remaining))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            announceRestExpiredIfNeeded(for: deadline)
            if selectedPage == .rest {
                do {
                    try await Task.sleep(for: .seconds(2.5))
                } catch {
                    return
                }
            }
            dismissRest(deadline)
        }
        .sheet(isPresented: $confirmingEnd) {
            endConfirmationSheet
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if let snapshot {
            switch snapshot.phase {
            case .idle:
                idleView
            case .requestingAccess:
                requestingAccessView
            case .running, .paused:
                activeWorkoutView(snapshot)
            case .ending:
                endingView
            case .saved:
                savedView
            case .interrupted:
                interruptedView
            case .failed(let failure):
                failedView(failure)
            }
        } else {
            ProgressView()
                .tint(sun)
                .accessibilityLabel("正在加载训练状态")
        }
    }

    // MARK: - Idle & Access States

    private var idleView: some View {
        let supportsModes = strengthController != nil
        let headerTitle = supportsModes ? selectedActivity.displayName : "力量训练"
        let headerIcon = supportsModes ? activityIconName(for: selectedActivity) : "stopwatch.fill"
        let subtitle: String
        if !supportsModes {
            subtitle = "仅计时，不写入健康"
        } else if selectedActivity.isCardio {
            subtitle = "室外定位记录距离与配速"
        } else {
            subtitle = "写入 Apple 健康 · 支持离线"
        }

        return ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: headerIcon)
                        .font(.title3)
                        .foregroundStyle(sun)
                        .accessibilityHidden(true)

                    Text(headerTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Button {
                    guard !isStarting, !extras.isRecoveringReceipt else { return }
                    isStarting = true
                    let chosenKind = selectedActivity
                    let chosenExerciseID = chosenKind == .strength ? selectedExercise.rawValue : nil
                    Task {
                        if let controller = strengthController {
                            await controller.startWorkout(kind: chosenKind, exerciseID: chosenExerciseID)
                        } else {
                            await training.startStrength()
                        }
                        isStarting = false
                    }
                } label: {
                    Label("开始训练", systemImage: "play.fill")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(sun)
                .disabled(isStarting || extras.isRecoveringReceipt)
                .accessibilityIdentifier("startTimer")
                .accessibilityLabel(
                    supportsModes
                        ? (selectedActivity == .strength ? "开始力量训练，\(selectedExercise.displayName)" : "开始\(selectedActivity.displayName)")
                        : "开始力量训练"
                )

                if supportsModes {
                    activityModeSelector

                    if selectedActivity == .strength {
                        strengthExerciseSelector
                    }
                }

                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if extras.isRecoveringReceipt {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(adjustAmber)
                            .accessibilityHidden(true)
                        Text("正在核对上次训练记录…")
                            .font(.caption2)
                            .foregroundStyle(adjustAmber)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if supportsModes {
                    diagnosticsEntryButton
                }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var activityModeSelector: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 4))

        layout {
            ForEach(WorkoutActivityKind.allCases, id: \.self) { kind in
                let isSelected = selectedActivity == kind
                Button {
                    selectedActivity = kind
                } label: {
                    Text(shortActivityLabel(for: kind))
                        .font(.caption2.weight(isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? .white : .white.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 38
                        )
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white.opacity(0.22) : Color.white.opacity(0.10))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? sun : Color.clear, lineWidth: 1.5)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isStarting || extras.isRecoveringReceipt)
                .accessibilityIdentifier(activityIdentifier(for: kind))
                .accessibilityLabel("训练模式：\(kind.displayName)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var strengthExerciseSelector: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "dumbbell.fill")
                    .font(.caption2)
                    .foregroundStyle(sun)
                    .accessibilityHidden(true)
                Text("训练动作")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                ForEach(SupportedWatchCandidateExercise.allCases, id: \.self) { exercise in
                    let isSelected = selectedExercise == exercise
                    Button {
                        selectedExercise = exercise
                    } label: {
                        HStack(spacing: 6) {
                            Text(exercise.displayName)
                                .font(.caption2.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .white : .white.opacity(0.82))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(sun)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 38,
                            alignment: .leading
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? Color.white.opacity(0.20) : Color.white.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? sun : Color.clear, lineWidth: 1.5)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isStarting || extras.isRecoveringReceipt)
                    .accessibilityIdentifier("exercise_\(exercise.rawValue)")
                    .accessibilityLabel("训练动作：\(exercise.displayName)")
                    .accessibilityValue(isSelected ? "已选中" : "未选中")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var diagnosticsEntryButton: some View {
        Button {
            guard !confirmingEnd else { return }
            showingDiagnostics = true
        } label: {
            Label("连接与传感器诊断", systemImage: "stethoscope")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(Color.white.opacity(0.20))
        .accessibilityIdentifier("openDiagnostics")
        .accessibilityLabel("打开连接与传感器诊断")
    }

    private var requestingAccessView: some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(sun)
            Text("正在请求健康与运动授权")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(
                selectedActivity.isCardio
                    ? "用于记录\(selectedActivity.displayName)、心率、距离与路线"
                    : "用于记录力量训练、心率与活动能量"
            )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Active Workout (Digital Crown Vertical Pagination)

    private func activeWorkoutView(_ current: WorkoutSnapshot) -> some View {
        TabView(selection: $selectedPage) {
            primaryPage(current)
                .tag(ActivePage.main)

            telemetryAndLinkPage(current)
                .tag(ActivePage.telemetryAndLink)

            if let restUntil = activeRestUntil {
                RestView(
                    restUntil: restUntil,
                    lastConfirmedReps: current.lastConfirmedReps,
                    canControlRest: strengthController != nil && isLinked,
                    onSkip: { [training] in
                        if let controller = training as? any WatchStrengthControlling {
                            await controller.skipRest()
                        }
                    },
                    onExtend: { [training] in
                        if let controller = training as? any WatchStrengthControlling {
                            await controller.extendRest(by: 30)
                        }
                    },
                    onExpired: { deadline in
                        announceRestExpiredIfNeeded(for: deadline)
                    },
                    onReturnToWorkout: {
                        dismissRest(restUntil)
                    }
                )
                .tag(ActivePage.rest)
            }
        }
        .tabViewStyle(.verticalPage)
    }

    // MARK: - Page 1: Primary Workout Screen

    private func primaryPage(_ current: WorkoutSnapshot) -> some View {
        let paused = current.phase == .paused

        return ScrollView {
            VStack(spacing: 6) {
                if extras.requiresUpgrade {
                    compactBanner(
                        icon: "exclamationmark.triangle.fill",
                        color: adjustAmber,
                        text: "协议版本较新，请升级手表端"
                    )
                }

                // Explicit text + SF Symbol status (never color-only)
                HStack(spacing: 5) {
                    Image(systemName: paused ? "pause.circle.fill" : "play.circle.fill")
                        .foregroundStyle(paused ? adjustAmber : sun)
                        .accessibilityHidden(true)
                    Text(paused ? "已暂停" : "训练中")
                        .font(.headline)
                        .foregroundStyle(paused ? adjustAmber : sun)
                }
                .frame(minHeight: 20)

                // Monospaced tabular elapsed time (59:59 -> 1:00:00 via ViewThatFits, zero truncation, zero jump)
                let timerText = isLuminanceReduced
                    ? Self.coarseDuration(current.elapsedMs)
                    : Self.duration(current.elapsedMs)

                ViewThatFits(in: .horizontal) {
                    Text(timerText)
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .fixedSize()
                    Text(timerText)
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .fixedSize()
                    Text(timerText)
                        .font(.system(.body, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .monospacedDigit()
                .foregroundStyle(isLuminanceReduced ? .white.opacity(0.8) : .white)
                .frame(maxWidth: .infinity, minHeight: 42)
                .accessibilityLabel("已用时间")
                .accessibilityValue(accessibleDuration(current.elapsedMs))

                // Heart Rate row (HeartRed icon, never 0, privacy-masked on AOD)
                heartRateRow(current.heartRateBPM)

                // Subtle status pill for active rest, link request, pending candidate, or last confirmed reps
                if !isLuminanceReduced {
                    primaryContextPill(current)
                }

                // Primary control (Pause / Resume in shared stable slot, >= 44 pt, pending guard, watchOS 26+ glass w/ solid fallback)
                Button {
                    guard !isTogglingPause, !ending else { return }
                    let requestedFromPhase = current.phase
                    isTogglingPause = true
                    Task {
                        if paused {
                            await training.resume()
                        } else {
                            await training.pause()
                        }
                        if isTogglingPause && snapshot?.phase == requestedFromPhase {
                            isTogglingPause = false
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isTogglingPause {
                            ProgressView()
                                .controlSize(.mini)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: paused ? "play.fill" : "pause.fill")
                                .accessibilityHidden(true)
                        }
                        Text(paused ? "继续" : "暂停")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .modifier(WatchStandaloneControlStyle(paused: paused))
                .opacity(isTogglingPause ? 0.72 : 1.0)
                .disabled(ending || isTogglingPause)
                .accessibilityIdentifier(paused ? "resumeTimer" : "pauseTimer")
                .accessibilityLabel(paused ? "继续训练" : "暂停训练")
                .accessibilityValue(isTogglingPause ? "请求处理中" : "")

                // Separate End button (opens explicit confirmation sheet)
                Button(role: .destructive) {
                    showingDiagnostics = false
                    confirmingEnd = true
                } label: {
                    Label("结束", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(failedRed)
                .accessibilityIdentifier("endTimer")
                .accessibilityLabel("结束训练")
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .opacity(isLuminanceReduced ? 0.85 : 1.0)
            .disabled(ending)
        }
    }

    private func heartRateRow(_ heartRateBPM: Double?) -> some View {
        let displayText: String
        let voiceOverText: String
        if isLuminanceReduced {
            displayText = "—"
            voiceOverText = "腕落已隐藏心率读数"
        } else if let bpm = heartRateBPM, bpm.isFinite, bpm > 0 {
            let rounded = Int(bpm.rounded())
            displayText = "\(rounded) 次/分"
            voiceOverText = "心率 \(rounded) 次每分"
        } else {
            displayText = "— 暂无读数"
            voiceOverText = "心率暂无读数"
        }

        return HStack(spacing: 5) {
            Image(systemName: "heart.fill")
                .foregroundStyle(isLuminanceReduced ? heartRed.opacity(0.55) : heartRed)
                .accessibilityHidden(true)
            Text(displayText)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle((heartRateBPM ?? 0) > 0 && !isLuminanceReduced ? .white : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minHeight: 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(voiceOverText)
    }

    @ViewBuilder
    private func primaryContextPill(_ current: WorkoutSnapshot) -> some View {
        if activeRestUntil != nil {
            Button {
                selectedPage = .rest
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stopwatch.fill")
                        .foregroundStyle(restBlue)
                        .accessibilityHidden(true)
                    if let reps = current.lastConfirmedReps, reps > 0 {
                        Text("组间休息 · 上组 \(reps) 次")
                    } else {
                        Text("组间休息中")
                    }
                }
                .font(.caption2)
                .foregroundStyle(restBlue)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(restBlue.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openRestBanner")
            .accessibilityLabel("查看组间休息倒计时")
        } else if case .pendingConfirmation = extras.linkState {
            Button {
                selectedPage = .telemetryAndLink
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "link.badge.plus")
                        .foregroundStyle(adjustAmber)
                        .accessibilityHidden(true)
                    Text("手机请求关联 · 查看")
                        .font(.caption2)
                        .foregroundStyle(adjustAmber)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(adjustAmber.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openLinkProposal")
            .accessibilityLabel("有手机会话关联请求，前往确认")
        } else if extras.activityKind == .strength,
                  let candidate = extras.repCandidate,
                  candidate.isPendingReview {
            Button {
                selectedPage = .telemetryAndLink
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(adjustAmber)
                        .accessibilityHidden(true)
                    Text("候选 \(candidate.candidateReps) 次 · 待核对")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(adjustAmber)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(adjustAmber.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openCandidatePreview")
            .accessibilityLabel("腕部候选 \(candidate.candidateReps) 次，待手机核对，前往查看")
        } else if let reps = current.lastConfirmedReps, reps > 0 {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(restBlue)
                    .accessibilityHidden(true)
                Text("上组已确认 \(reps) 次")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.10), in: Capsule())
        }
    }

    // MARK: - Page 2: Adaptive Secondary Metrics (Strength Candidate / Cardio GPS) & Phone Link

    private func telemetryAndLinkPage(_ current: WorkoutSnapshot) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if extras.requiresUpgrade {
                    upgradeNoticeCard
                }

                activeEnergyCard(current.activeKcal)

                if extras.activityKind.isCardio {
                    cardioMetricsCard(extras.cardioMetrics ?? .empty, phase: current.phase)
                } else {
                    if let candidate = extras.repCandidate {
                        candidateRepsCard(candidate)
                    }
                    wristTelemetryCard(current.phase)
                }

                phoneLinkCard(current)

                if strengthController != nil {
                    diagnosticsEntryButton
                        .opacity(isLuminanceReduced ? 0.5 : 1.0)
                }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func candidateRepsCard(_ candidate: WatchRepCandidateSummary) -> some View {
        let exerciseName = SupportedWatchCandidateExercise(rawValue: candidate.exerciseID)?.displayName

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "gyroscope")
                    .foregroundStyle(adjustAmber)
                    .accessibilityHidden(true)
                Text("腕部候选 · 待手机核对")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if isLuminanceReduced {
                Text("—")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("腕落已隐藏腕部候选次数")
            } else {
                if let exerciseName {
                    HStack(spacing: 4) {
                        Text(exerciseName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 2)
                        Text(wearSideLabel(candidate.wearSide))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(candidate.candidateReps) 次")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("仅供参考")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("腕部候选 \(candidate.candidateReps) 次，待手机核对，不自动记入日记")

                if let cadence = candidate.cadenceSecondsPerRep, cadence.isFinite, cadence > 0 {
                    Text(String(format: "节奏 %.1f 秒/次", cadence))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if !candidate.isCalibrated {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(adjustAmber)
                            .accessibilityHidden(true)
                        Text("校准中")
                            .font(.caption2)
                            .foregroundStyle(adjustAmber)
                    }
                }

                if candidate.hasGaps {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(adjustAmber)
                            .accessibilityHidden(true)
                        Text("存在采样缺口")
                            .font(.caption2)
                            .foregroundStyle(adjustAmber)
                    }
                }

                if candidate.isPendingReview {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(adjustAmber)
                            .accessibilityHidden(true)
                        Text("待核对预览")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(adjustAmber)
                        if candidate.stillnessSeconds.isFinite && candidate.stillnessSeconds > 0 {
                            Text(String(format: "· %.1f 秒", candidate.stillnessSeconds))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(adjustAmber.opacity(0.9))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(adjustAmber.opacity(0.16), in: Capsule())

                    Text("不自动入账，也不启动正式休息")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let controller = strengthController {
                        Button {
                            guard !isResettingCandidate else { return }
                            isResettingCandidate = true
                            Task {
                                await controller.resetCandidateForNextSet()
                                isResettingCandidate = false
                            }
                        } label: {
                            Text("下一组（重置候选）")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(adjustAmber)
                        .disabled(isResettingCandidate)
                        .accessibilityIdentifier("resetCandidate")
                        .accessibilityLabel("下一组，重置腕部候选次数")
                    }
                }

                if let controller = strengthController {
                    Button {
                        guard !isExportingMTrace else { return }
                        isExportingMTrace = true
                        mTraceStatusMessage = nil
                        Task {
                            let exportedURL = await controller.exportMTraceFile()
                            mTraceStatusMessage = exportedURL != nil ? "轨迹文件已准备发送" : "暂无可导出轨迹"
                            isExportingMTrace = false
                        }
                    } label: {
                        Label("导出腕部轨迹", systemImage: "square.and.arrow.up")
                            .font(.caption2)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isExportingMTrace)
                    .accessibilityIdentifier("exportMTrace")
                    .accessibilityLabel("主动导出腕部运动轨迹文件")

                    if let status = mTraceStatusMessage {
                        Text(status)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func cardioMetricsCard(_ metrics: CardioMetrics, phase: WorkoutPhase) -> some View {
        let isDistanceAvailable = metrics.formattedDistanceKm != "—"
        let distanceDisplay = isDistanceAvailable ? "\(metrics.formattedDistanceKm) 公里" : "—"
        let isPaceAvailable = phase != .paused && metrics.formattedPaceMinPerKm != "—"
        let paceDisplay = isPaceAvailable ? "\(metrics.formattedPaceMinPerKm) 分/公里" : "—"

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: activityIconName(for: extras.activityKind))
                    .foregroundStyle(sun)
                    .accessibilityHidden(true)
                Text("\(extras.activityKind.displayName) · 距离与配速")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if isLuminanceReduced {
                Text("—")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("腕落已隐藏距离、配速与定位数据")
            } else {
                HStack {
                    Text("距离")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(distanceDisplay)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(isDistanceAvailable ? .white : .secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("距离 \(isDistanceAvailable ? distanceDisplay : "暂无读数")")

                HStack {
                    Text("配速")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(paceDisplay)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(isPaceAvailable ? .white : .secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("配速 \(isPaceAvailable ? paceDisplay : "暂无读数")")

                if phase == .paused {
                    Text("暂停期间不计算实时配速")
                        .font(.caption2)
                        .foregroundStyle(adjustAmber)
                }

                if let steps = metrics.stepCount, steps >= 0 {
                    HStack {
                        Text("步数")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(steps) 步")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                }

                if let cadence = metrics.cadenceStepsPerMinute, cadence.isFinite, cadence > 0 {
                    HStack {
                        Text("步频")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(cadence.rounded())) 步/分")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                }

                cardioGPSStatusRow(metrics)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func cardioGPSStatusRow(_ metrics: CardioMetrics) -> some View {
        if !metrics.isLocationAvailable {
            HStack(alignment: .top, spacing: 4) {
                Image(systemName: "location.slash.fill")
                    .foregroundStyle(adjustAmber)
                    .accessibilityHidden(true)
                Text("定位未授权 · 仅记时长与心率")
                    .font(.caption2)
                    .foregroundStyle(adjustAmber)
            }
        } else if metrics.gpsPointCount > 0 {
            HStack(spacing: 4) {
                Image(systemName: "location.fill")
                    .foregroundStyle(restBlue)
                    .accessibilityHidden(true)
                Text("GPS 已锁定 · \(metrics.gpsPointCount) 点")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 4) {
                Image(systemName: "location")
                    .foregroundStyle(adjustAmber)
                    .accessibilityHidden(true)
                Text("定位中")
                    .font(.caption2)
                    .foregroundStyle(adjustAmber)
            }
        }
    }

    private func activeEnergyCard(_ activeKcal: Double?) -> some View {
        let validKcal: Double? = activeKcal.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
        let valueText: String
        let accessibilityText: String
        if isLuminanceReduced {
            valueText = "—"
            accessibilityText = "活动能量已隐藏"
        } else if let kcal = validKcal {
            let rounded = Int(kcal.rounded())
            valueText = "\(rounded) 千卡"
            accessibilityText = "活动能量 \(rounded) 千卡"
        } else {
            valueText = "— 暂无读数"
            accessibilityText = "活动能量暂无读数"
        }

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(adjustAmber)
                    .accessibilityHidden(true)
                Text("活动能量")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(valueText)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(validKcal != nil && !isLuminanceReduced ? .white : .secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private func wristTelemetryCard(_ phase: WorkoutPhase) -> some View {
        let summary = extras.telemetrySummary
        let signalAvailable = isTelemetryAvailable(summary)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(restBlue)
                    .accessibilityHidden(true)
                Text("50 Hz 腕部趋势")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                if !isLuminanceReduced {
                    Text(wearSideLabel(extras.wearSide))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if isLuminanceReduced {
                Text("—")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("腕落已隐藏腕部趋势数据")
            } else if !signalAvailable {
                Text("— 腕部信号不可用")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("请求 \(summary.requestedRateHz) Hz · \(phase == .paused ? "暂停停采" : "等待采样")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                let currentText = summary.currentAngularVelocityDegPerSec
                    .flatMap { $0.isFinite ? "\(Int($0.rounded())) 度/秒" : nil } ?? "—"
                let peakText = summary.peakAngularVelocityDegPerSec
                    .flatMap { $0.isFinite ? "\(Int($0.rounded())) 度/秒" : nil } ?? "—"
                let actualRateText = summary.actualRateHz
                    .flatMap { $0.isFinite ? String(format: "%.1f", $0) : nil } ?? "—"

                HStack {
                    Text("当前")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(currentText)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                HStack {
                    Text("峰值")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(peakText)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                HStack {
                    Text("采样")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(actualRateText) / \(summary.requestedRateHz) Hz")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 4) {
                    if summary.droppedPackets > 0 || summary.hasGap {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(adjustAmber)
                            .accessibilityHidden(true)
                    }
                    Text(summary.hasGap ? "丢包 \(summary.droppedPackets) · 存在缺口" : "丢包 \(summary.droppedPackets)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle((summary.droppedPackets > 0 || summary.hasGap) ? adjustAmber : .secondary)
                }

                if phase == .paused {
                    Text("暂停期间已停止腕部采样")
                        .font(.caption2)
                        .foregroundStyle(adjustAmber)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func phoneLinkCard(_ current: WorkoutSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "iphone")
                    .foregroundStyle(restBlue)
                    .accessibilityHidden(true)
                Text("手机关联")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if isLuminanceReduced {
                Text("—")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("腕落已隐藏手机关联详情")
            } else {
                switch extras.linkState {
                case .pendingConfirmation(let handshake):
                    HStack(spacing: 5) {
                        Image(systemName: "link.badge.plus")
                            .foregroundStyle(adjustAmber)
                            .accessibilityHidden(true)
                        Text("手机请求关联当前训练")
                            .font(.footnote)
                            .foregroundStyle(adjustAmber)
                    }

                    Text("仅在您确认后同步已保存组次与休息")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Button {
                        guard !isSubmittingLink, let controller = strengthController else { return }
                        isSubmittingLink = true
                        Task {
                            await controller.acceptLinkProposal(handshake)
                            isSubmittingLink = false
                        }
                    } label: {
                        Text("关联手机会话")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(sun)
                    .disabled(isSubmittingLink)
                    .accessibilityIdentifier("acceptLink")
                    .accessibilityLabel("确认关联手机会话")

                    Button {
                        guard !isSubmittingLink, let controller = strengthController else { return }
                        isSubmittingLink = true
                        Task {
                            await controller.declineLinkProposal(handshake)
                            isSubmittingLink = false
                        }
                    } label: {
                        Text("忽略")
                            .font(.footnote)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isSubmittingLink)
                    .accessibilityIdentifier("declineLink")
                    .accessibilityLabel("忽略此次手机会话关联请求")

                case .linked(_, let clockOffsetMs):
                    HStack(spacing: 5) {
                        Image(systemName: "link.circle.fill")
                            .foregroundStyle(restBlue)
                            .accessibilityHidden(true)
                        Text("已关联手机")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(restBlue)
                    }

                    Text("组次同步与 Apple 健康保存相互独立")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let reps = current.lastConfirmedReps, reps > 0 {
                        Text("上一组已确认 \(reps) 次")
                            .font(.caption2)
                            .foregroundStyle(.white)
                    }

                    if abs(clockOffsetMs) > 15_000 {
                        HStack(alignment: .top, spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(adjustAmber)
                                .accessibilityHidden(true)
                            Text("双端时钟偏差较大，组间休息请以本机核对")
                                .font(.caption2)
                                .foregroundStyle(adjustAmber)
                        }
                    }

                case .unlinked:
                    HStack(spacing: 5) {
                        Image(systemName: "applewatch")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("独立训练中 · 未连手机")
                            .font(.footnote)
                            .foregroundStyle(.white)
                    }

                    Text("离线记录仍会独立保存到 Apple 健康")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var upgradeNoticeCard: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(adjustAmber)
                .accessibilityHidden(true)
            Text("协议版本较新，请升级手表端，已保留本机记录")
                .font(.caption2)
                .foregroundStyle(adjustAmber)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(adjustAmber.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func compactBanner(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption2)
                .foregroundStyle(color)
                .lineLimit(2)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - End Confirmation Sheet

    private var endConfirmationSheet: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 8) {
                    Text(strengthController != nil ? "结束训练？" : "结束计时？")
                        .font(.headline)
                        .foregroundStyle(.white)

                    Text(Self.duration(snapshot?.elapsedMs ?? 0))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel("本次训练总时长 \(accessibleDuration(snapshot?.elapsedMs ?? 0))")

                    Text(strengthController != nil ? "结束后将本次\(extras.activityKind.displayName)写入 Apple 健康" : "结束当前前台计时")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button(role: .destructive) {
                        guard !ending else { return }
                        ending = true
                        confirmingEnd = false
                        Task {
                            await training.finishAndSave()
                        }
                    } label: {
                        Text(strengthController != nil ? "结束并保存" : "结束计时")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(ending)
                    .accessibilityIdentifier("confirmEnd")
                    .accessibilityLabel(strengthController != nil ? "确认结束并保存到 Apple 健康" : "确认结束计时")

                    Button {
                        confirmingEnd = false
                    } label: {
                        Text("取消")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("cancelEnd")
                    .accessibilityLabel("取消结束，返回当前训练")
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Terminal States

    private var endingView: some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(sun)
            Text("正在存到 Apple 健康")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("请稍候，避免重复提交")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var savedView: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(savedGreen)
                    .accessibilityHidden(true)

                Text("已存到 Apple 健康")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text("手机端稍后同步 · 不含云备份")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let message = extras.healthSaveMessage, !message.isEmpty {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    dismissTerminal()
                } label: {
                    Text("完成")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(sun)
                .disabled(isDismissingTerminal)
                .accessibilityIdentifier("doneSaved")
                .accessibilityLabel("完成并返回开始页面")
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
    }

    private var interruptedView: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(adjustAmber)
                    .accessibilityHidden(true)

                Text("训练已中断，请核对 Apple 健康")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(extras.healthSaveMessage?.isEmpty == false
                     ? (extras.healthSaveMessage ?? "")
                     : "为避免重复写入，未自动重开训练")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    dismissTerminal()
                } label: {
                    Text("返回开始")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(adjustAmber)
                .disabled(isDismissingTerminal)
                .accessibilityIdentifier("dismissInterrupted")
                .accessibilityLabel("已知晓中断，返回开始页面")
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
    }

    private func failedView(_ failure: TrainingFailure) -> some View {
        let primaryMessage = failureMessage(for: failure)

        return ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "xmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(failedRed)
                    .accessibilityHidden(true)

                Text(primaryMessage)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                if let message = extras.healthSaveMessage,
                   !message.isEmpty,
                   message != primaryMessage {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    dismissTerminal()
                } label: {
                    Text("返回")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(failedRed)
                .disabled(isDismissingTerminal)
                .accessibilityIdentifier("dismissFailed")
                .accessibilityLabel("返回开始页面")
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - State Handling & Helpers

    private func handleSnapshot(_ value: WorkoutSnapshot, forceCommit: Bool = false) {
        bufferedSnapshot = value

        if !forceCommit, isLuminanceReduced, let current = snapshot {
            let hasStructuralChange =
                value.phase != current.phase ||
                value.restUntil != current.restUntil ||
                value.lastConfirmedReps != current.lastConfirmedReps ||
                max(0, value.elapsedMs) / 60_000 != max(0, current.elapsedMs) / 60_000
            guard hasStructuralChange else { return }
        }

        let previousPhase = snapshot?.phase
        snapshot = value

        if value.phase != previousPhase, isTogglingPause {
            isTogglingPause = false
        }
        if value.phase != .ending, ending {
            ending = false
        }
        if value.phase != .idle, isStarting {
            isStarting = false
        }

        if value.phase == .idle {
            if isTogglingPause { isTogglingPause = false }
            if isDismissingTerminal { isDismissingTerminal = false }
            if isResettingCandidate { isResettingCandidate = false }
            if isExportingMTrace { isExportingMTrace = false }
            if mTraceStatusMessage != nil { mTraceStatusMessage = nil }
            if confirmingEnd { confirmingEnd = false }
            if selectedPage != .main { selectedPage = .main }
            if activeRestUntil != nil { activeRestUntil = nil }
            if !completedRestDeadlines.isEmpty { completedRestDeadlines.removeAll() }
            if !announcedRestDeadlines.isEmpty { announcedRestDeadlines.removeAll() }
        } else if value.phase != .running && value.phase != .paused {
            if isTogglingPause { isTogglingPause = false }
            if confirmingEnd { confirmingEnd = false }
            if activeRestUntil != nil { activeRestUntil = nil }
            if selectedPage != .main { selectedPage = .main }
        } else {
            reconcileRest(restUntil: value.restUntil, phase: value.phase)
        }

        if value.phase != .saved && value.phase != .interrupted {
            if case .failed = value.phase {
                // Keep dismissal guard until returning to .idle
            } else if isDismissingTerminal {
                isDismissingTerminal = false
            }
        }

        announcePhaseTransitionIfNeeded(from: previousPhase, to: value.phase)
    }

    private func handleExtras(_ value: WatchWorkoutExtras, forceCommit: Bool = false) {
        bufferedExtras = value

        if !forceCommit, isLuminanceReduced, snapshot != nil {
            let hasStructuralChange =
                value.linkState != extras.linkState ||
                value.requiresUpgrade != extras.requiresUpgrade ||
                value.healthSaveMessage != extras.healthSaveMessage ||
                value.isRecoveringReceipt != extras.isRecoveringReceipt ||
                value.activityKind != extras.activityKind
            guard hasStructuralChange else { return }
        }

        if extras != value {
            extras = value
        }
        if isSubmittingLink {
            isSubmittingLink = false
        }
    }

    private func announceRestExpiredIfNeeded(for deadline: Date) {
        guard !announcedRestDeadlines.contains(deadline) else { return }
        announcedRestDeadlines.insert(deadline)
        AccessibilityNotification.Announcement("休息结束").post()
    }

    private func reconcileRest(restUntil: Date?, phase: WorkoutPhase) {
        guard let incoming = restUntil else {
            activeRestUntil = nil
            if selectedPage == .rest {
                selectedPage = .main
            }
            return
        }

        if completedRestDeadlines.contains(incoming) {
            if activeRestUntil == incoming {
                activeRestUntil = nil
                if selectedPage == .rest {
                    selectedPage = .main
                }
            }
            return
        }

        if activeRestUntil == incoming {
            return
        }

        if incoming > Date() {
            activeRestUntil = incoming
            if phase == .running && !confirmingEnd && selectedPage == .main {
                selectedPage = .rest
            }
        } else {
            completedRestDeadlines.insert(incoming)
        }
    }

    private func dismissRest(_ deadline: Date) {
        completedRestDeadlines.insert(deadline)
        if activeRestUntil == deadline {
            activeRestUntil = nil
        }
        if selectedPage == .rest {
            selectedPage = .main
        }
    }

    private func dismissTerminal() {
        guard !isDismissingTerminal else { return }
        isDismissingTerminal = true
        Task {
            if let controller = strengthController {
                await controller.dismissTerminalState()
            }
            isDismissingTerminal = false
        }
    }

    private func announcePhaseTransitionIfNeeded(from previous: WorkoutPhase?, to next: WorkoutPhase) {
        guard previous != nil, previous != next, lastAnnouncedPhase != next else { return }
        lastAnnouncedPhase = next

        let announcement: String?
        switch next {
        case .paused:
            announcement = "训练已暂停"
        case .running where previous == .paused:
            announcement = "训练已继续"
        case .saved:
            announcement = "已存到 Apple 健康"
        case .interrupted:
            announcement = "训练已中断，请核对 Apple 健康"
        case .failed(let failure):
            announcement = failureMessage(for: failure)
        default:
            announcement = nil
        }

        if let announcement {
            AccessibilityNotification.Announcement(announcement).post()
        }
    }

    private func failureMessage(for failure: TrainingFailure) -> String {
        switch failure {
        case .denied:
            return "未获健康写入权限，可在 iPhone 手记一组"
        case .saveFailed:
            return "保存 Apple 健康失败，请核对记录"
        case .damagedStore:
            return "本机收据文件异常，已保留原件"
        default:
            return "训练未能完成，请核对记录"
        }
    }

    private func isTelemetryAvailable(_ summary: WristTelemetrySummary) -> Bool {
        summary.sampleCount > 0 && (
            summary.currentAngularVelocityDegPerSec != nil ||
            summary.peakAngularVelocityDegPerSec != nil ||
            summary.actualRateHz != nil
        )
    }

    private func wearSideLabel(_ side: WearWristSide) -> String {
        switch side {
        case .left:
            return "左手"
        case .right:
            return "右手"
        case .unknown:
            return "佩戴未知"
        }
    }

    private func activityIconName(for kind: WorkoutActivityKind) -> String {
        switch kind {
        case .strength:
            return "dumbbell.fill"
        case .walking:
            return "figure.walk"
        case .running:
            return "figure.run"
        }
    }

    private func shortActivityLabel(for kind: WorkoutActivityKind) -> String {
        switch kind {
        case .strength:
            return "力量"
        case .walking:
            return "步行"
        case .running:
            return "跑步"
        }
    }

    private func activityIdentifier(for kind: WorkoutActivityKind) -> String {
        switch kind {
        case .strength:
            return "activity_strength"
        case .walking:
            return "activity_walking"
        case .running:
            return "activity_running"
        }
    }

    private func accessibleDuration(_ milliseconds: Int64) -> String {
        let totalSeconds = max(0, milliseconds / 1000)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分 \(seconds) 秒"
        } else if minutes > 0 {
            return "\(minutes) 分 \(seconds) 秒"
        } else {
            return "\(seconds) 秒"
        }
    }
}

/// 独立交互操作控件材质修饰器（对齐 `DESIGN.md` 与 `LymmaControls.StandaloneControl`）。
/// 仅用于独立可交互按钮（如暂停/继续），绝不用于计时数字、心率读数或错误提示；
/// 在 watchOS 26+ 标准对比与常亮态下启用 `.buttonStyle(.glass)`，其余场景或腕落/降低透明度/增强对比下回退至高对比实底。
private struct WatchStandaloneControlStyle: ViewModifier {
    let paused: Bool
    var forceSolid: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    private let sun = Color("Sun")
    private let runningSolidFill = Color(red: 0.18, green: 0.19, blue: 0.21)

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(watchOS 26, *),
           !forceSolid,
           !reduceTransparency,
           contrast == .standard,
           !isLuminanceReduced {
            content
                .buttonStyle(.glass)
                .foregroundStyle(paused ? sun : .white)
                .tint(paused ? sun : nil)
        } else {
            solidFallback(content)
        }
        #else
        solidFallback(content)
        #endif
    }

    private func solidFallback(_ content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .foregroundStyle(paused ? Color.black : Color.white)
            .background(paused ? sun : runningSolidFill, in: Capsule())
            .contentShape(Capsule())
    }
}
