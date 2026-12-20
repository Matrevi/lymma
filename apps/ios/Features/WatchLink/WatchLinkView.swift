import SwiftUI
import TrainingCore

/// 统一的动作展示名映射，供日记、核对面板与手表联动控制台复用。
enum ExerciseDisplayName {
    static func label(for exerciseID: String) -> String {
        if exerciseID == "bodyweight-squat" {
            return "徒手深蹲"
        }
        if let watchExercise = SupportedWatchCandidateExercise(rawValue: exerciseID) {
            return watchExercise.displayName
        }
        return exerciseID
    }
}

// MARK: - Warm Semantic Tokens & Formatting Helpers

private enum WatchLinkPalette {
    static let heartRate = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.420, blue: 0.525, alpha: 1) // #FF6B86
            : UIColor(red: 0.847, green: 0.125, blue: 0.302, alpha: 1) // #D8204D
    })

    static let rest = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.471, green: 0.710, blue: 1.0, alpha: 1) // #78B5FF
            : UIColor(red: 0.094, green: 0.392, blue: 0.745, alpha: 1) // #1864BE
    })

    static let warning = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.667, blue: 0.400, alpha: 1) // #FFAA66
            : UIColor(red: 0.690, green: 0.278, blue: 0.051, alpha: 1) // #B0470D
    })

    static let error = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.510, blue: 0.478, alpha: 1) // #FF827A
            : UIColor(red: 0.706, green: 0.137, blue: 0.165, alpha: 1) // #B4232A
    })

    static let highlightFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.25, green: 0.20, blue: 0.08, alpha: 1)
            : UIColor(red: 1.0, green: 0.953, blue: 0.769, alpha: 1) // #FFF3C4
    })

    static let highlightAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.796, blue: 0.180, alpha: 1) // #FFCB2E
            : UIColor(red: 0.533, green: 0.282, blue: 0.0, alpha: 1) // #884800
    })

    static let waveformStroke = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.796, blue: 0.180, alpha: 1)
            : UIColor(red: 0.533, green: 0.282, blue: 0.0, alpha: 1)
    })
}

enum WatchLinkFormatter {
    static func shortSessionID(_ id: UUID) -> String {
        String(id.uuidString.prefix(8))
    }

    static func elapsedText(ms: Int64) -> String {
        let clampedSeconds = max(0, Int(ms / 1000))
        let hours = clampedSeconds / 3600
        let minutes = (clampedSeconds % 3600) / 60
        let seconds = clampedSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", locale: Locale(identifier: "en_US_POSIX"), hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", locale: Locale(identifier: "en_US_POSIX"), minutes, seconds)
    }

    static func heartRateDisplay(_ bpm: Double?) -> (value: String, unit: String) {
        guard let bpm, bpm.isFinite, bpm > 0 else {
            return ("—", "暂无读数")
        }
        return ("\(Int(bpm.rounded()))", "次/分")
    }

    static func activeKcalText(_ kcal: Double?) -> String {
        guard let kcal, kcal.isFinite, kcal >= 0 else { return "—" }
        return "\(Int(kcal.rounded())) 千卡"
    }

    static func phaseLabel(_ phaseRaw: String) -> String {
        switch phaseRaw {
        case "idle": return "空闲"
        case "requestingAccess": return "申请权限中"
        case "running": return "训练中"
        case "paused": return "已暂停"
        case "ending": return "正在保存"
        case "saved": return "已存至 Apple 健康"
        case "interrupted": return "已中断 · 请核对健康"
        case "failed": return "保存失败"
        default: return phaseRaw
        }
    }

    static func wearSideLabel(_ side: WearWristSide) -> String {
        switch side {
        case .left: return "左手腕"
        case .right: return "右手腕"
        case .unknown: return "佩戴侧未知"
        }
    }

    static func tempoText(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "—" }
        return String(format: "%.1f 秒/次", locale: Locale(identifier: "en_US_POSIX"), seconds)
    }

    static func rateHzText(_ hz: Double?) -> String {
        guard let hz, hz.isFinite, hz > 0 else { return "—" }
        return String(format: "%.1f Hz", locale: Locale(identifier: "en_US_POSIX"), hz)
    }

    static func isActivePhase(_ phaseRaw: String) -> Bool {
        phaseRaw == "running" || phaseRaw == "paused" || phaseRaw == "ending"
    }

    static func message(for error: any Error, fallback: String) -> String {
        guard let failure = error as? TrainingFailure else {
            return fallback
        }
        switch failure {
        case .denied:
            return "未获得 Apple 健康权限，请在系统设置中授权后重试。"
        case .unavailable:
            return "Apple Watch 当前不可用或不可达，本机记录已保留。"
        case .invalidInput:
            return "请求参数无效，未执行变更。"
        case .staleRevision:
            return "状态版本已更新，请刷新后重试。"
        case .interrupted:
            return "手表通信超时或被中断，请确认手表亮屏后重试。"
        case .saveFailed:
            return "本机同步状态写入失败，请检查存储空间后重试。"
        case .damagedStore:
            return "本机同步队列文件异常，原文件已保留。"
        }
    }

    static func replyErrorMessage(_ errorCode: String?) -> String {
        switch errorCode {
        case "unsupportedVersion":
            return "手表端协议版本较新，请升级 iPhone 端应用。"
        case "outboxBacklogged":
            return "待同步队列积压，请等待同步完成后再关联新会话。"
        case "unsolicitedLink":
            return "未找到匹配的关联提议，手表已拒绝本次绑定。"
        case let code? where !code.isEmpty:
            return "手表未接受该操作（\(code)）。"
        default:
            return "手表未能完成该请求，请稍后重试。"
        }
    }
}

/// 系统可达和 Lymma 已回复是两个不同的观察结果。只读检查不改变运动会话。
enum WatchConnectionCheck: Equatable, Sendable {
    case waiting, unsupported, unpaired, undetected, unreachable, reachable
    case responded, rejected, noReply

    init(_ state: WatchConnectionState?) {
        guard let state else { self = .waiting; return }
        if !state.isSupported { self = .unsupported }
        else if !state.isActivated { self = .waiting }
        else if !state.isPaired { self = .unpaired }
        else if !state.isWatchAppInstalled { self = .undetected }
        else if !state.isReachable { self = .unreachable }
        else { self = .reachable }
    }

    var message: String {
        switch self {
        case .waiting: "手表通信尚未就绪，请稍后重试。"
        case .unsupported: "当前设备不支持 Apple Watch 通信。"
        case .unpaired: "请在 iPhone 的 Watch App 中配对 Apple Watch。"
        case .undetected: "未检测到手表上的 Lymma。请在 iPhone 打开「Watch → 我的手表」，检查 Lymma 是否已安装。"
        case .unreachable: "已检测到 Lymma，暂时无法联系手表。请在手表上打开 Lymma，保持亮屏后重试。"
        case .reachable: "手表可达。点「检查连接」确认 Lymma 能否响应。"
        case .responded: "手表上的 Lymma 已响应，连接正常。"
        case .rejected: "手表已回复，但未能读取状态。请确认两端 Lymma 都已更新。"
        case .noReply: "未收到手表回复。请在手表上打开 Lymma，保持亮屏后重试。"
        }
    }

    static func run(using bridge: WatchLiveLinkAdapter?) async -> Self {
        guard let bridge else { return .waiting }
        let before = Self(await bridge.refreshConnectionState())
        guard before == .reachable, !Task.isCancelled else { return before }
        let reply = await bridge.sendCommand(.status, session: nil)
        let after = Self(await bridge.refreshConnectionState())
        guard after == .reachable else { return after }
        guard let reply else { return .noReply }
        return reply.ok ? .responded : .rejected
    }
}

private struct StatusBadge: View {
    let title: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

// MARK: - WatchLinkSummaryCard

/// 训练页中的紧凑 Apple Watch 联动卡片，置于 `SquatCard` 与动作要点下方，不挤压主入口。
struct WatchLinkSummaryCard: View {
    let snapshot: PhoneLinkSnapshot
    let watchLink: any PhoneWatchConnectivity
    let reviewedSegmentIDs: Set<UUID>
    let onReviewSegment: (MotionSegmentSummary) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.watchConnection) private var connection
    @State private var confirmingProposal = false
    @State private var quickError: String?

    init(
        snapshot: PhoneLinkSnapshot,
        watchLink: any PhoneWatchConnectivity,
        reviewedSegmentIDs: Set<UUID> = [],
        onReviewSegment: @escaping (MotionSegmentSummary) -> Void
    ) {
        self.snapshot = snapshot
        self.watchLink = watchLink
        self.reviewedSegmentIDs = reviewedSegmentIDs
        self.onReviewSegment = onReviewSegment
    }

    private var unreviewedCandidateCount: Int {
        snapshot.candidateSegments.reduce(into: 0) { count, segment in
            if !reviewedSegmentIDs.contains(segment.eventID) {
                count += 1
            }
        }
    }

    private var primaryBadge: (title: String, icon: String, tint: Color) {
        switch WatchConnectionCheck(connection) {
        case .waiting:
            return ("等待连接", "clock", Palette.muted)
        case .unsupported:
            return ("不支持", "applewatch.slash", Palette.muted)
        case .unpaired:
            return ("未配对", "applewatch.slash", Palette.muted)
        case .undetected:
            return ("未检测到应用", "applewatch.slash", WatchLinkPalette.warning)
        case .unreachable:
            return ("暂不可达", "applewatch", Palette.muted)
        default:
            if snapshot.linkedSessionID != nil { return ("已关联", "link.circle.fill", Palette.success) }
            return ("手表可达", "applewatch.radiowaves.left.and.right", WatchLinkPalette.rest)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink {
                WatchLinkDetailView(
                    initialSnapshot: snapshot,
                    watchLink: watchLink,
                    reviewedSegmentIDs: reviewedSegmentIDs,
                    onReviewSegment: onReviewSegment
                )
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    let headerLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                    headerLayout {
                        Label("Apple Watch 联动", systemImage: "applewatch")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        if !dynamicTypeSize.isAccessibilitySize {
                            Spacer(minLength: 8)
                        }
                        HStack(spacing: 6) {
                            let badge = primaryBadge
                            StatusBadge(title: badge.title, systemImage: badge.icon, tint: badge.tint)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.muted)
                                .accessibilityHidden(true)
                        }
                    }

                    if let mirror = snapshot.watchMirror,
                       WatchLinkFormatter.isActivePhase(mirror.phaseRaw) {
                        activeMirrorSummaryRow(mirror)
                    } else {
                        Text(summarySubtitle)
                            .font(.footnote)
                            .foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.leading)
                    }

                    if snapshot.pendingEventCount > 0 || unreviewedCandidateCount > 0 || snapshot.requiresUpgrade {
                        let metaLayout = dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                            : AnyLayout(HStackLayout(spacing: 12))
                        metaLayout {
                            if snapshot.pendingEventCount > 0 {
                                Label("待同步 \(snapshot.pendingEventCount) 条", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(snapshot.isBacklogged ? WatchLinkPalette.warning : Palette.muted)
                            }
                            if unreviewedCandidateCount > 0 {
                                Label("腕部候选 \(unreviewedCandidateCount) 组", systemImage: "waveform.path.ecg")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(WatchLinkPalette.highlightAccent)
                            }
                            if snapshot.requiresUpgrade {
                                Label("需升级应用", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(WatchLinkPalette.warning)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("打开 Apple Watch 联动控制台")

            if let proposal = snapshot.pendingWatchProposal {
                VStack(alignment: .leading, spacing: 10) {
                    Label("手表请求关联训练 · \(WatchLinkFormatter.shortSessionID(proposal.sessionID))",
                          systemImage: "hand.raised.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WatchLinkPalette.highlightAccent)
                    Text("确认后将在本次训练内同步已确认组数与正式休息倒计时。")
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                    Button {
                        confirmProposal(proposal)
                    } label: {
                        if confirmingProposal {
                            ProgressView().accessibilityLabel("正在确认关联")
                        } else {
                            Label("确认关联", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .buttonStyle(PrimaryAction())
                    .disabled(confirmingProposal)
                }
                .padding(14)
                .background(WatchLinkPalette.highlightFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(WatchLinkPalette.highlightAccent.opacity(0.45), lineWidth: 1)
                }
            }

            if let quickError {
                FailureNotice(message: quickError)
            }
        }
        .padding(16)
        .background(Palette.group, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var summarySubtitle: String {
        let check = WatchConnectionCheck(connection)
        guard check == .reachable else { return check.message }
        if let sessionID = snapshot.linkedSessionID {
            return "当前已关联会话 \(WatchLinkFormatter.shortSessionID(sessionID))，查看镜像、遥测与候选复核。"
        }
        return "点「开练」可唤起手表。进入详情可检查连接。"
    }

    @ViewBuilder
    private func activeMirrorSummaryRow(_ mirror: WatchContextSnapshot) -> some View {
        let hr = WatchLinkFormatter.heartRateDisplay(mirror.heartRateBPM)
        let metricsLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 16))
        metricsLayout {
            Label(WatchLinkFormatter.phaseLabel(mirror.phaseRaw),
                  systemImage: mirror.isPaused ? "pause.circle.fill" : "figure.strengthtraining.traditional")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(mirror.isPaused ? WatchLinkPalette.warning : Palette.success)

            Label(WatchLinkFormatter.elapsedText(ms: mirror.elapsedMs), systemImage: "stopwatch")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)

            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(WatchLinkPalette.heartRate)
                    .accessibilityHidden(true)
                Text(hr.value)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(hr.unit)
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("手表心率 \(hr.value) \(hr.unit)")
        }
    }

    private func confirmProposal(_ proposal: SessionHandshake) {
        guard !confirmingProposal else { return }
        confirmingProposal = true
        quickError = nil
        Task {
            defer { confirmingProposal = false }
            do {
                let reply = try await watchLink.confirmWatchProposal(proposal)
                if !reply.ok {
                    quickError = WatchLinkFormatter.replyErrorMessage(reply.errorCode)
                }
            } catch {
                quickError = WatchLinkFormatter.message(for: error, fallback: "未能确认关联，请重试。")
            }
        }
    }
}

// MARK: - WatchLinkDetailView

/// 完整的 Apple Watch 伴侣控制台：连接状态、显式握手、实时镜像与 50 Hz 示波器、候选复核与文件接收。
struct WatchLinkDetailView: View {
    let watchLink: any PhoneWatchConnectivity
    let onReviewSegment: (MotionSegmentSummary) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.watchConnection) private var connection
    @Environment(\.phoneRuntime) private var runtime
    @State private var checking = false
    @State private var checkResult: WatchConnectionCheck?

    @State private var snapshot: PhoneLinkSnapshot
    @State private var ignoredProposalID: UUID?


    @State private var linkBusy = false
    @State private var linkNotice: String?
    @State private var linkError: String?

    @State private var commandBusy = false
    @State private var commandError: String?
    @Environment(PhoneWorkoutEnding.self) private var liveEnding: PhoneWorkoutEnding?
    @State private var confirmingRemoteEnd = false
    @State private var confirmedSessionID: UUID?

    @State private var waveformPoints: [TelemetryPlotPoint] = []
    @State private var waveformSessionID: UUID?
    @State private var lastPacketSequence: UInt32?

    let reviewedSegmentIDs: Set<UUID>

    init(
        initialSnapshot: PhoneLinkSnapshot,
        watchLink: any PhoneWatchConnectivity,
        reviewedSegmentIDs: Set<UUID> = [],
        onReviewSegment: @escaping (MotionSegmentSummary) -> Void
    ) {
        self.watchLink = watchLink
        self.reviewedSegmentIDs = reviewedSegmentIDs
        self.onReviewSegment = onReviewSegment
        _snapshot = State(initialValue: initialSnapshot)
    }

    private var activeProposal: SessionHandshake? {
        guard let proposal = snapshot.pendingWatchProposal,
              proposal.sessionID != ignoredProposalID else {
            return nil
        }
        return proposal
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                connectionStatusSection
                if snapshot.linkedSessionID != nil || activeProposal != nil || linkNotice != nil || linkError != nil {
                    explicitSessionLinkSection
                }
                if let mirror = snapshot.watchMirror {
                    watchMirrorAndControlSection(mirror)
                }
                candidateSegmentsSection
                receivedFilesSection
            }
            .padding(20)
        }
        .background(Palette.canvas)
        .navigationTitle("Apple Watch 联动")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let stream = await watchLink.stateStream()
            for await next in stream {
                if Task.isCancelled { break }
                let previousLinkedID = snapshot.linkedSessionID
                snapshot = next
                if next.pendingWatchProposal == nil {
                    ignoredProposalID = nil
                }
                if (previousLinkedID != nil && next.linkedSessionID == nil) ||
                   (next.linkedSessionID == nil && next.watchMirror == nil) {
                    waveformPoints = []
                    waveformSessionID = nil
                    lastPacketSequence = nil
                }
            }
        }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            let stream = await watchLink.telemetryStream()
            for await packet in stream {
                if Task.isCancelled { break }
                ingestTelemetryPacket(packet)
            }
        }
        .confirmationDialog(
            "结束这次运动？",
            isPresented: $confirmingRemoteEnd,
            titleVisibility: .visible
        ) {
            Button("结束运动", role: .destructive) {
                guard let confirmedSessionID, let mirror = snapshot.watchMirror,
                      mirror.sessionID == confirmedSessionID,
                      mirror.phaseRaw == "running" || mirror.phaseRaw == "paused",
                      liveEnding?.target == nil else {
                    commandError = "运动状态已变化，请重新核对。"
                    return
                }
                sendCommand(.end)
            }
            Button("继续运动", role: .cancel) {}
        }
    }

    // MARK: 1. 连接状态区

    private var connectionStatusSection: some View {
        sectionCard(title: "连接与同步状态", systemImage: "applewatch.radiowaves.left.and.right") {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 136), spacing: 10)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    if let connection, connection.isSupported, connection.isActivated {
                        statusTile(
                            title: "手表配对",
                            value: connection.isPaired ? "已配对" : "未配对",
                            icon: connection.isPaired ? "checkmark.circle.fill" : "xmark.circle",
                            tint: connection.isPaired ? Palette.success : Palette.muted
                        )
                        if connection.isPaired {
                            statusTile(
                                title: "手表应用",
                                value: connection.isWatchAppInstalled ? "已安装" : "未检测到",
                                icon: connection.isWatchAppInstalled ? "applewatch" : "applewatch.slash",
                                tint: connection.isWatchAppInstalled ? Palette.success : WatchLinkPalette.warning
                            )
                            if connection.isWatchAppInstalled {
                                statusTile(
                                    title: "即时通信",
                                    value: connection.isReachable ? "可达" : "暂不可达",
                                    icon: connection.isReachable ? "wifi" : "wifi.slash",
                                    tint: connection.isReachable ? WatchLinkPalette.rest : Palette.muted
                                )
                            }
                        }
                    }
                    statusTile(
                        title: "待同步队列",
                        value: "\(snapshot.pendingEventCount) 条",
                        icon: "arrow.triangle.2.circlepath",
                        tint: snapshot.isBacklogged ? WatchLinkPalette.warning : (snapshot.pendingEventCount == 0 ? Palette.success : WatchLinkPalette.rest)
                    )
                }

                Text((checkResult ?? WatchConnectionCheck(connection)).message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    checking = true
                } label: {
                    if checking {
                        ProgressView().accessibilityLabel("正在检查连接")
                    } else {
                        Label("检查连接", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("checkWatchConnection")
                .disabled(checking)
                .onChange(of: connection) { checkResult = nil }
                .task(id: checking) {
                    guard checking else { return }
                    checkResult = nil
                    let result = await WatchConnectionCheck.run(using: runtime?.watchBridge)
                    guard !Task.isCancelled else { return }
                    checkResult = result
                    checking = false
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("三项独立保存与同步状态")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                    storageSeparationRow(
                        icon: "heart.text.square.fill",
                        tint: WatchLinkPalette.heartRate,
                        title: "Apple 健康保存",
                        detail: healthSaveStatusText
                    )
                    storageSeparationRow(
                        icon: "iphone",
                        tint: Palette.success,
                        title: "手机日记保存",
                        detail: "本人确认的组记录独立保存在本机，不受手表断连影响。"
                    )
                    storageSeparationRow(
                        icon: "arrow.triangle.2.circlepath.circle.fill",
                        tint: snapshot.isBacklogged ? WatchLinkPalette.warning : WatchLinkPalette.rest,
                        title: "跨端待同步状态",
                        detail: syncQueueStatusText
                    )
                }

                if snapshot.isBacklogged {
                    inlineWarningBanner(
                        icon: "exclamationmark.triangle.fill",
                        text: "待同步队列已达积压预警线（\(snapshot.pendingEventCount) 条）。当前已关联会话的改数与删除仍会保留，暂不发起新的联动会话。"
                    )
                }

                if snapshot.requiresUpgrade {
                    inlineWarningBanner(
                        icon: "arrow.up.circle.fill",
                        text: "检测到手表端协议版本较新，请升级 iPhone 端 Lymma。本机日记与待发队列已原样保留。"
                    )
                }

                if let error = snapshot.lastErrorMessage, !error.isEmpty {
                    FailureNotice(message: error)
                }
            }
        }
    }

    private var healthSaveStatusText: String {
        guard let mirror = snapshot.watchMirror else {
            return "由 Apple Watch 在训练结束时独立写入，手机断连不影响手表保存。"
        }
        switch mirror.phaseRaw {
        case "saved":
            return "最近一次手表镜像反馈：已存至 Apple 健康。"
        case "ending":
            return "手表正在向 Apple 健康收尾保存。"
        case "failed":
            return "手表反馈系统训练保存失败，请在手表核对重试。"
        case "interrupted":
            return "手表会话曾被中断，请在手表或 Apple 健康中核对。"
        default:
            return "当前为手表实时镜像（\(WatchLinkFormatter.phaseLabel(mirror.phaseRaw))），不构成保存凭证。"
        }
    }

    private var syncQueueStatusText: String {
        if snapshot.pendingEventCount == 0 {
            return snapshot.linkedSessionID == nil
                ? "没有待同步的组记录。"
                : "已关联会话的可靠组事件已全部收到手表持久化回执。"
        }
        return "共有 \(snapshot.pendingEventCount) 条组事件等待手表落盘回执，断连后将自动退避补传。"
    }

    // MARK: 3. 显式会话关联区

    private var explicitSessionLinkSection: some View {
        sectionCard(title: "显式会话关联", systemImage: "link") {
            VStack(alignment: .leading, spacing: 12) {
                if let proposal = activeProposal {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("收到手表关联提议", systemImage: "hand.raised.fill")
                            .font(.headline)
                            .foregroundStyle(WatchLinkPalette.highlightAccent)
                        Text("手表会话 \(WatchLinkFormatter.shortSessionID(proposal.sessionID)) 请求与本机关联。Lymma 仅在本人确认后建立绑定，不按时间相近自动认领。")
                            .font(.footnote)
                            .foregroundStyle(.primary)

                        Button {
                            confirmProposal(proposal)
                        } label: {
                            if linkBusy {
                                ProgressView().accessibilityLabel("正在确认关联")
                            } else {
                                Label("确认关联手表会话", systemImage: "checkmark.circle.fill")
                            }
                        }
                        .buttonStyle(PrimaryAction())
                        .disabled(linkBusy)

                        Button("忽略") {
                            ignoreProposal(proposal)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WatchLinkPalette.highlightAccent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(linkBusy)
                    }
                    .padding(14)
                    .background(WatchLinkPalette.highlightFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(WatchLinkPalette.highlightAccent.opacity(0.5), lineWidth: 1)
                    }
                }

                if let linkedSessionID = snapshot.linkedSessionID {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "link.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Palette.success)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已关联训练会话")
                                .font(.subheadline.weight(.semibold))
                            Text("会话 ID：\(WatchLinkFormatter.shortSessionID(linkedSessionID))")
                                .font(.footnote.monospaced())
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer()
                    }
                    .accessibilityElement(children: .combine)

                    Text("确认本机新组时会自动计算 60 秒正式休息并写入可靠同步队列；断开关联不会删除已保存日记。")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)

                    Button(role: .destructive) {
                        unlinkCurrentSession()
                    } label: {
                        if linkBusy {
                            ProgressView().accessibilityLabel("正在断开关联")
                        } else {
                            Label("断开关联", systemImage: "xmark.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(linkBusy)
                }

                if let linkNotice {
                    Label(linkNotice, systemImage: "info.circle.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(WatchLinkPalette.rest)
                }
                if let linkError {
                    FailureNotice(message: linkError)
                }
            }
        }
    }

    // MARK: 4. 手表实时镜像与远程控制区

    private func watchMirrorAndControlSection(_ mirror: WatchContextSnapshot) -> some View {
        sectionCard(title: "手表实时镜像与远程控制", systemImage: "waveform.path.ecg.rectangle") {
            VStack(alignment: .leading, spacing: 14) {
                let mirrorHeaderLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                mirrorHeaderLayout {
                    StatusBadge(
                        title: WatchLinkFormatter.phaseLabel(mirror.phaseRaw),
                        systemImage: mirror.isPaused ? "pause.circle.fill" : "bolt.heart.fill",
                        tint: mirror.isPaused ? WatchLinkPalette.warning : Palette.success
                    )
                    if let kind = mirror.activityKind {
                        StatusBadge(title: kind.displayName, systemImage: iconForActivity(kind), tint: WatchLinkPalette.rest)
                    }
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer()
                    }
                    Text("实时镜像")
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }

                // 经过时间、心率、活动能量
                let hr = WatchLinkFormatter.heartRateDisplay(mirror.heartRateBPM)
                let kcalValue = mirror.activeKcal.flatMap { ($0.isFinite && $0 >= 0) ? "\(Int($0.rounded()))" : nil }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 100), spacing: 10)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    mirrorMetricBlock(
                        title: "经过时间",
                        value: WatchLinkFormatter.elapsedText(ms: mirror.elapsedMs),
                        unit: "",
                        icon: "stopwatch",
                        iconTint: .primary
                    )
                    mirrorMetricBlock(
                        title: "心率",
                        value: hr.value,
                        unit: hr.unit,
                        icon: "heart.fill",
                        iconTint: WatchLinkPalette.heartRate
                    )
                    mirrorMetricBlock(
                        title: "活动能量",
                        value: kcalValue ?? "—",
                        unit: kcalValue != nil ? "千卡" : "",
                        icon: "flame.fill",
                        iconTint: WatchLinkPalette.warning
                    )
                }

                // 镜像中的上组确认与正式休息倒计时（如有）
                if mirror.lastConfirmedReps != nil || mirror.restUntilUTC != nil {
                    mirrorRestStrip(mirror)
                }

                // 有氧步行/跑步显示距离与配速；力量训练显示 50 Hz 腕部遥测实时示波器 Canvas
                if let kind = mirror.activityKind, kind.isCardio {
                    cardioMirrorMetricsView(mirror)
                } else {
                    telemetryOscilloscopeView(mirror: mirror)
                }

                // 远程控制按钮（暂停 / 继续 / 结束）
                if mirror.phaseRaw == "running" || mirror.phaseRaw == "paused" {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("远程控制（超时 5 秒，需手表可达）")
                            .font(.caption)
                            .foregroundStyle(Palette.muted)

                        let controlLayout = dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 10))
                            : AnyLayout(HStackLayout(spacing: 10))
                        controlLayout {
                            if mirror.isPaused || mirror.phaseRaw == "paused" {
                                Button {
                                    sendCommand(.resume)
                                } label: {
                                    Label("继续", systemImage: "play.fill")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(PrimaryAction())
                                .disabled(commandBusy || !snapshot.isReachable)
                            } else {
                                Button {
                                    sendCommand(.pause)
                                } label: {
                                    Label("暂停", systemImage: "pause.fill")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(WatchLinkPalette.warning)
                                .disabled(commandBusy || !snapshot.isReachable)
                            }

                            // 只有旧版镜像走旧控制通道。LiveLink 会话从原「开练」位置结束。
                            if liveEnding?.target == nil {
                                Button(role: .destructive) {
                                    guard snapshot.isReachable, let id = mirror.sessionID else {
                                        commandError = "未能连接当前运动，请在手表上结束。"
                                        return
                                    }
                                    confirmedSessionID = id
                                    confirmingRemoteEnd = true
                                } label: {
                                    Label("结束运动", systemImage: "stop.fill")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                }
                                .buttonStyle(.bordered)
                                .disabled(commandBusy)
                            }
                        }
                    }
                }

                if let commandError {
                    FailureNotice(message: commandError)
                }
            }
        }
    }

    @ViewBuilder
    private func mirrorRestStrip(_ mirror: WatchContextSnapshot) -> some View {
        HStack(spacing: 12) {
            if let reps = mirror.lastConfirmedReps {
                Label("表端已同步上组 \(reps) 次", systemImage: "checkmark.circle")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.success)
            }
            if let restUntil = mirror.restUntilUTC, restUntil > Date.now {
                MirrorRestCountdownLabel(restUntil: restUntil)
            }
        }
    }

    private func cardioMirrorMetricsView(_ mirror: WatchContextSnapshot) -> some View {
        let metrics = CardioMetrics(
            distanceMeters: mirror.distanceMeters,
            paceSecondsPerKm: mirror.isPaused ? nil : mirror.paceSecondsPerKm
        )
        let hasDistance = metrics.formattedDistanceKm != "—"
        let hasPace = metrics.formattedPaceMinPerKm != "—"
        return VStack(alignment: .leading, spacing: 8) {
            Text("室外有氧指标（缺测或暂停不填零）")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.muted)
            HStack(spacing: 12) {
                mirrorMetricBlock(
                    title: "距离",
                    value: metrics.formattedDistanceKm,
                    unit: hasDistance ? "公里" : "",
                    icon: "map.fill",
                    iconTint: WatchLinkPalette.rest
                )
                mirrorMetricBlock(
                    title: "配速",
                    value: metrics.formattedPaceMinPerKm,
                    unit: hasPace ? "/公里" : "",
                    icon: "speedometer",
                    iconTint: WatchLinkPalette.rest
                )
            }
        }
    }

    private func telemetryOscilloscopeView(mirror: WatchContextSnapshot) -> some View {
        let summary = snapshot.telemetrySummary
        let effectiveActualHz = summary.actualRateHz ?? mirror.actualTelemetryHz
        let requestedHz = max(summary.requestedRateHz, mirror.requestedTelemetryHz)
        let peakDegText: String = {
            guard let peak = summary.peakAngularVelocityDegPerSec, peak.isFinite, peak >= 0 else {
                return "—"
            }
            return "\(Int(peak.rounded())) °/s"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("50 Hz 腕部角速度示波器", systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(WatchLinkFormatter.wearSideLabel(mirror.wearSide))
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }

            // F08 并列指标：请求 50 Hz / 实测 Hz / 丢包数
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 92), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                telemetryStatPill(title: "请求频率", value: "\(requestedHz) Hz", tint: Palette.muted)
                telemetryStatPill(title: "实测频率", value: WatchLinkFormatter.rateHzText(effectiveActualHz), tint: WatchLinkPalette.rest)
                telemetryStatPill(
                    title: "丢包数",
                    value: "\(summary.droppedPackets)",
                    tint: summary.droppedPackets > 0 ? WatchLinkPalette.warning : Palette.success
                )
                telemetryStatPill(title: "峰值角速度", value: peakDegText, tint: WatchLinkPalette.highlightAccent)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.canvas)

                WristTelemetryCanvas(points: waveformPoints)
                    .padding(10)

                if waveformPoints.isEmpty {
                    Text(scenePhase == .active ? "等待手表前台 50 Hz 腕部角速度信号…" : "后台已暂停遥测绘制")
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 12)
                }
            }
            .frame(height: 112)
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Palette.muted.opacity(0.22), lineWidth: 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("50 Hz 腕部角速度实时示波器")
            .accessibilityValue(
                "请求 \(requestedHz) 赫兹，实测 \(WatchLinkFormatter.rateHzText(effectiveActualHz))，丢包 \(summary.droppedPackets) 个，峰值角速度 \(peakDegText)"
            )

            if summary.hasGap {
                Label("检测到采样缺口，示波器保持断点且不跨缺口插值。", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(WatchLinkPalette.warning)
            }
        }
    }

    private func telemetryStatPill(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Palette.muted)
            Text(value)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: 5. 表端腕部候选复核区

    private var candidateSegmentsSection: some View {
        sectionCard(title: "表端腕部候选复核", systemImage: "checklist") {
            VStack(alignment: .leading, spacing: 12) {
                Text("手表独练上报的腕部候选片段与正式日记严格隔离，仅在本人核对并点击保存后才会入账并同步。")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)

                if snapshot.candidateSegments.isEmpty {
                    Label("暂无待复核的表端腕部候选片段。", systemImage: "tray")
                        .font(.callout)
                        .foregroundStyle(Palette.muted)
                        .padding(.vertical, 6)
                } else {
                    ForEach(Array(snapshot.candidateSegments.reversed()), id: \.eventID) { segment in
                        candidateSegmentRow(segment)
                    }
                }
            }
        }
    }

    private func candidateSegmentRow(_ segment: MotionSegmentSummary) -> some View {
        let isReviewed = reviewedSegmentIDs.contains(segment.eventID)
        let metaLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ExerciseDisplayName.label(for: segment.exerciseID))
                        .font(.headline)
                    Text(isReviewed ? "已核对 · 已记入本机日记" : "腕部候选 · 尚未入账")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isReviewed ? Palette.success : WatchLinkPalette.warning)
                }
                Spacer()
                Text("\(segment.candidateReps) 次")
                    .font(.title3.bold())
                    .monospacedDigit()
            }

            metaLayout {
                Label(WatchLinkFormatter.wearSideLabel(segment.wearSide), systemImage: "applewatch")
                Label("节奏 \(WatchLinkFormatter.tempoText(segment.meanTempoSeconds))", systemImage: "metronome")
            }
            .font(.caption)
            .foregroundStyle(Palette.muted)

            if segment.hasGaps {
                Label("本段存在传感器缺口，请以实际感受核对次数。", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(WatchLinkPalette.warning)
            }

            if isReviewed {
                Label("已核对并记入日记", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.success)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                Button {
                    onReviewSegment(segment)
                } label: {
                    Label("核对并记入日记", systemImage: "square.and.pencil")
                }
                .buttonStyle(PrimaryAction())
                .accessibilityLabel("核对\(ExerciseDisplayName.label(for: segment.exerciseID))候选 \(segment.candidateReps) 次并记入日记")
            }
        }
        .padding(14)
        .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: 6. 已接收文件区

    private var receivedFilesSection: some View {
        let filesLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return sectionCard(title: "已接收手表辅助文件", systemImage: "doc.zipper") {
            VStack(alignment: .leading, spacing: 10) {
                filesLayout {
                    statusTile(
                        title: "LWR1 压缩路线",
                        value: "\(snapshot.receivedRouteFiles.count) 个",
                        icon: "map",
                        tint: WatchLinkPalette.rest
                    )
                    statusTile(
                        title: "MTrace 轨迹导出",
                        value: "\(snapshot.receivedMTraceFiles.count) 个",
                        icon: "waveform.path.ecg",
                        tint: WatchLinkPalette.highlightAccent
                    )
                }

                if let latestRoute = snapshot.receivedRouteFiles.last {
                    Text("最新路线：\(latestRoute.lastPathComponent)")
                        .font(.caption.monospaced())
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let latestTrace = snapshot.receivedMTraceFiles.last {
                    Text("最新轨迹：\(latestTrace.lastPathComponent)")
                        .font(.caption.monospaced())
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Text("文件均保留在本机受保护目录且排除云端备份。")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    // MARK: - Reusable Layout Helpers

    private func sectionCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(.primary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.group, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func statusTile(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(tint)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func mirrorMetricBlock(
        title: String,
        value: String,
        unit: String,
        icon: String,
        iconTint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(iconTint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.title3.bold())
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func storageSeparationRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func inlineWarningBanner(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(WatchLinkPalette.warning)
                .accessibilityHidden(true)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchLinkPalette.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func iconForActivity(_ kind: WorkoutActivityKind) -> String {
        switch kind {
        case .strength: return "figure.strengthtraining.traditional"
        case .walking: return "figure.walk"
        case .running: return "figure.run"
        }
    }

    // MARK: - Actions

    private func confirmProposal(_ proposal: SessionHandshake) {
        guard !linkBusy else { return }
        linkBusy = true
        linkNotice = nil
        linkError = nil
        Task {
            defer { linkBusy = false }
            do {
                let reply = try await watchLink.confirmWatchProposal(proposal)
                if reply.ok {
                    ignoredProposalID = nil
                    linkNotice = "已确认并关联手表训练会话。"
                } else {
                    linkError = WatchLinkFormatter.replyErrorMessage(reply.errorCode)
                }
            } catch {
                linkError = WatchLinkFormatter.message(for: error, fallback: "未能确认手表关联，请重试。")
            }
        }
    }

    private func ignoreProposal(_ proposal: SessionHandshake) {
        ignoredProposalID = proposal.sessionID
        linkNotice = "已忽略该次手表关联提议。"
        linkError = nil
        // 仅在当前未关联其他会话时通知适配器清理挂起提议，避免误断已有会话。
        if snapshot.linkedSessionID == nil {
            Task {
                await watchLink.unlinkSession()
            }
        }
    }

    private func unlinkCurrentSession() {
        guard !linkBusy else { return }
        linkBusy = true
        linkNotice = nil
        linkError = nil
        Task {
            defer { linkBusy = false }
            await watchLink.unlinkSession()
            waveformPoints = []
            waveformSessionID = nil
            lastPacketSequence = nil
            linkNotice = "已断开当前训练会话关联。"
        }
    }

    private func sendCommand(_ command: WatchControlCommand) {
        guard !commandBusy else { return }
        commandBusy = true
        commandError = nil
        Task {
            defer { commandBusy = false }
            do {
                if command == .end {
                    let current = try await watchLink.sendWatchCommand(.status)
                    guard current.ok, let id = confirmedSessionID, current.sessionID == id,
                          current.phaseRaw == "running" || current.phaseRaw == "paused",
                          scenePhase == .active, liveEnding?.target == nil else {
                        commandError = "运动状态已变化，请在手表上核对。"
                        return
                    }
                }
                let reply = try await watchLink.sendWatchCommand(command)
                if !reply.ok {
                    commandError = WatchLinkFormatter.replyErrorMessage(reply.errorCode)
                }
            } catch {
                commandError = WatchLinkFormatter.message(for: error, fallback: "远程控制发送失败，请重试。")
            }
        }
    }

    private func ingestTelemetryPacket(_ packet: WristTelemetryPacket) {
        if let existing = waveformSessionID, existing != packet.sessionID {
            waveformPoints.removeAll(keepingCapacity: true)
            lastPacketSequence = nil
        }
        waveformSessionID = packet.sessionID

        var hasSequenceGap = false
        if let prevSeq = lastPacketSequence {
            if packet.sequence <= prevSeq {
                return
            }
            if packet.sequence > prevSeq &+ 1 {
                hasSequenceGap = true
            }
        }
        lastPacketSequence = packet.sequence

        let maxPlotPoints = 100
        let gapThresholdMs: Int64 = 100
        let resetSpanMs: Int64 = 3_000
        var pendingGap = packet.flags.contains(.hasGapBefore) || hasSequenceGap

        for sample in packet.samples {
            let speed = sample.angularSpeedDegPerSec
            guard sample.monotonicMs >= 0, speed.isFinite else { continue }

            var startsNewSegment = pendingGap
            if let last = waveformPoints.last {
                let delta = sample.monotonicMs - last.monotonicMs
                if delta <= 0 {
                    continue
                }
                if delta > resetSpanMs {
                    waveformPoints.removeAll(keepingCapacity: true)
                    startsNewSegment = true
                } else if delta > gapThresholdMs {
                    startsNewSegment = true
                }
            } else {
                startsNewSegment = true
            }

            waveformPoints.append(
                TelemetryPlotPoint(
                    monotonicMs: sample.monotonicMs,
                    angularSpeed: max(0, speed),
                    startsNewSegment: startsNewSegment
                )
            )
            pendingGap = false
        }

        if waveformPoints.count > maxPlotPoints {
            waveformPoints.removeFirst(waveformPoints.count - maxPlotPoints)
        }
    }
}

private struct MirrorRestCountdownLabel: View {
    let restUntil: Date
    @State private var expired = false

    var body: some View {
        Group {
            if !expired {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, Int(restUntil.timeIntervalSince(context.date).rounded(.up)))
                    if remaining > 0 {
                        Label("正式休息剩余 \(remaining) 秒", systemImage: "timer")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(WatchLinkPalette.rest)
                    }
                }
            }
        }
        .task(id: restUntil) {
            expired = false
            let delay = restUntil.timeIntervalSinceNow
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            if !Task.isCancelled {
                expired = true
            }
        }
    }
}

// MARK: - 50 Hz Wrist Telemetry Oscilloscope Canvas

private struct TelemetryPlotPoint: Sendable {
    let monotonicMs: Int64
    let angularSpeed: Double
    let startsNewSegment: Bool
}

private struct WristTelemetryCanvas: View {
    let points: [TelemetryPlotPoint]

    var body: some View {
        Canvas { context, size in
            guard size.width > 4, size.height > 4 else { return }

            let gridColor = Color.primary.opacity(0.08)
            for fraction in [0.0, 0.5, 1.0] {
                let y = size.height * fraction
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(grid, with: .color(gridColor), lineWidth: 1)
            }

            guard let lastPoint = points.last else { return }

            let windowMs: Double = 2_000.0
            let originMs = lastPoint.monotonicMs - Int64(windowMs)
            let visible = points.filter { $0.monotonicMs >= originMs }
            guard !visible.isEmpty else { return }

            let maxObserved = visible.map(\.angularSpeed).max() ?? 0
            let yMax = max(120.0, maxObserved * 1.15)
            let padY: CGFloat = 4
            let plotHeight = max(1, size.height - padY * 2)

            var path = Path()
            var isolatedDots: [CGPoint] = []
            var segmentLength = 0
            var previousPoint: CGPoint?

            for point in visible {
                let xRatio = min(1.0, max(0.0, Double(point.monotonicMs - originMs) / windowMs))
                let yRatio = min(1.0, max(0.0, point.angularSpeed / yMax))
                let cgPoint = CGPoint(
                    x: CGFloat(xRatio) * size.width,
                    y: padY + (1.0 - CGFloat(yRatio)) * plotHeight
                )

                if point.startsNewSegment || previousPoint == nil {
                    if segmentLength == 1, let lone = previousPoint {
                        isolatedDots.append(lone)
                    }
                    path.move(to: cgPoint)
                    segmentLength = 1
                } else {
                    path.addLine(to: cgPoint)
                    segmentLength += 1
                }
                previousPoint = cgPoint
            }
            if segmentLength == 1, let lone = previousPoint {
                isolatedDots.append(lone)
            }

            context.stroke(
                path,
                with: .color(WatchLinkPalette.waveformStroke),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )

            for dot in isolatedDots {
                let rect = CGRect(x: dot.x - 2, y: dot.y - 2, width: 4, height: 4)
                context.fill(Path(ellipseIn: rect), with: .color(WatchLinkPalette.waveformStroke))
            }
        }
    }
}
