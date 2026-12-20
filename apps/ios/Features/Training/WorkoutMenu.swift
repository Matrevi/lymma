import SwiftUI
import TrainingCore

enum PhoneWorkoutMode: CaseIterable {
    case training, running

    var title: String { self == .training ? "开始训练" : "开始跑步" }
    var icon: String { self == .training ? "dumbbell.fill" : "figure.run" }
    var watchKind: WorkoutActivityKind { self == .training ? .strength : .running }
    var usesCamera: Bool { self == .training }

    /// 仅接受整句即时指令，不能从疑问、否定、引文或训练计划中截取命令。
    static func command(_ input: String) -> Self? {
        let text = input.filter { !$0.isWhitespace }
            .trimmingCharacters(in: CharacterSet(charactersIn: "。！!."))
        let prefix = #"^(?:墨驰[,，]?)?(?:请|麻烦你?)?(?:现在|马上|立刻)?(?:帮我|给我|为我|我要|我想)?(?:现在|马上|立刻)?(?:开启|启动|开始)"#
        if text == "开练" || text == "开练吧" ||
            text.range(of: prefix + #"(?:室内)?(?:力量)?训练(?:模式)?吧?$"#, options: .regularExpression) != nil {
            return .training
        }
        if text.range(of: prefix + #"(?:户外)?跑步(?:模式)?吧?$"#, options: .regularExpression) != nil {
            return .running
        }
        return nil
    }

    @MainActor func send(to watch: (any PhoneWatchConnectivity)?, connection: WatchConnectionState? = nil,
                         onLaunch: () -> Void = {}) async -> String {
        do {
            guard let watch else { throw TrainingFailure.unavailable }
            try await watch.launchWatchWorkout(kind: watchKind)
            if !Task.isCancelled { onLaunch() }
            return "已请求手表开始\(watchKind.displayName)，请在手表上查看。"
        } catch TrainingFailure.unavailable {
            let check = WatchConnectionCheck(connection)
            if check == .reachable {
                return "未能唤起手表。请在手表上打开 Lymma，检查健康权限后重试。"
            }
            return "未能唤起手表。" + check.message
        } catch {
            return WatchLinkFormatter.message(for: error, fallback: "未能唤起手表，请稍后重试。")
        }
    }
}

struct WorkoutMenu<Label: View>: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.phoneRuntime) private var runtime
    @ViewBuilder let label: (String, String) -> Label

    var body: some View {
        if session.workoutEnding.showsEnd {
            WorkoutEndButton(ending: session.workoutEnding, bridge: runtime?.watchBridge) {
                label("结束", "pause.fill")
            }
        } else {
            Menu {
                ForEach(PhoneWorkoutMode.allCases, id: \.self) { mode in
                    Button(mode.title, systemImage: mode.icon) {
                        session.requestWorkout(mode)
                    }
                }
            } label: {
                label("开练", "play.fill")
            }
            .menuOrder(.fixed)
            .disabled(session.pendingWorkout != nil)
            .accessibilityLabel("开练")
            .accessibilityHint("开始训练会打开前置相机计次，跑步仅唤起手表")
        }
    }
}

/// 整场由手表收尾。只记当前会话和受理状态，不推断健康写入结果。
@MainActor @Observable final class PhoneWorkoutEnding {
    struct Target: Equatable {
        let id: UUID
        let kind: WatchSessionKind
    }

    struct Confirmation {
        fileprivate let original: Target?
        fileprivate let firstArrival: Int?
    }

    typealias Send = @MainActor (WatchLiveLink.Command, UUID?) async -> WatchLiveLink.WatchStatus?
    private(set) var target: Target?
    private(set) var waitingForStart = false
    private(set) var busy = false
    var showsEnd: Bool { target != nil || waitingForStart || busy }
    var notice: String?
    private var retired = Set<UUID>()
    private var verifiedID: UUID?
    private var pendingCandidate: UUID?
    private var revision = 0
    private var arrivals = 0

    var confirmation: Confirmation {
        Confirmation(original: target, firstArrival: waitingForStart ? arrivals + 1 : nil)
    }

    func confirmedTarget(for prompt: Confirmation) -> Target? {
        // 等待启动时只接受弹窗期间到达的第一场，期间换过场就不能沿用确认。
        prompt.original ?? (prompt.firstArrival == arrivals ? target : nil)
    }

    func requestedStart() {
        guard target == nil else { return }
        revision += 1
        waitingForStart = true
        notice = nil
    }

    func launchFailed() {
        if waitingForStart { update(nil) }
    }

    /// 返回 true 时需发起一次只读查询。补发的 lsStart 不能抢占已由 status 确认的会话。
    @discardableResult
    func receive(id: UUID, kind: WatchSessionKind, ended: Bool) -> Bool {
        if ended {
            retired.insert(id)
            if pendingCandidate == id { pendingCandidate = nil }
            guard target?.id == id else { return false }
            update(nil)
        } else {
            // lsStat 没有运动类型。已核实的场次及确认中的同场快照都以 status 为准。
            guard !retired.contains(id), verifiedID != id, pendingCandidate != id,
                  !busy || target?.id != id else { return false }
            if verifiedID != nil, !busy {
                pendingCandidate = id
                return true
            }
            let next = Target(id: id, kind: kind)
            guard next != target else { return false }
            update(next)
        }
        return false
    }

    private func update(_ next: Target?) {
        if target?.id != next?.id {
            pendingCandidate = nil
            if next != nil { arrivals += 1 }
            notice = nil
        }
        target = next
        verifiedID = nil
        revision += 1
        waitingForStart = false
    }

    /// 首次进入、回前台或重连都可补查。只发状态查询，绝不自动重发结束。
    func refresh(manual: Bool = false, send: Send) async {
        guard !busy else { return }
        let version = revision
        let reply = await send(.status, nil)
        guard !Task.isCancelled, version == revision, !busy else { return }
        guard let reply, reply.ok else {
            if manual {
                // 唤醒请求并不代表训练已开始。只有没拿到场次时才能退出等待。
                if waitingForStart && target == nil { update(nil) }
                notice = "未能连接手表，请在手表上核对运动状态。"
            }
            return
        }
        // 刚唤醒时可能仍处在上一场的总结页，不要让只读查询撤掉正在显示的确认框。
        if !manual && waitingForStart && reply.state != .running && reply.state != .paused { return }
        sync(reply)
        if manual && target == nil {
            notice = reply.state == .starting ? "手表正在启动，请稍后重试。" : "手表当前没有可结束的运动。"
        }
    }

    private func sync(_ status: WatchLiveLink.WatchStatus) {
        switch status.state {
        case .running, .paused:
            guard let id = status.session, let kind = status.kind, !retired.contains(id) else { return }
            update(Target(id: id, kind: kind))
            verifiedID = id
        case .summary, .finishing:
            if let id = status.session { retired.insert(id) }
            update(nil)
        case .idle:
            update(nil)
        case .starting:
            break
        }
    }

    /// 使用打开确认框时的目标。手机计次先收尾，手表断线不应让最后一组恢复计次。
    @discardableResult
    func finish(_ confirmed: Target?, stopCamera: (@MainActor () async -> Void)? = nil, send: Send) async -> Bool {
        guard !busy, !Task.isCancelled else { return false }
        busy = true
        revision += 1
        notice = nil
        defer { busy = false }
        await stopCamera?()

        let prefix = stopCamera == nil ? "" : "手机计次已停止。"
        let unconfirmed = prefix + "请在手表上确认运动是否结束。"
        let retry = prefix + "手表还在记录运动。请再点一次结束。"
        guard let confirmed else {
            // 未收到手表场次时只查状态。不能把旧确认用于查询时才出现的另一场运动。
            guard waitingForStart || target != nil else { return stopCamera != nil }
            let current = await send(.status, nil)
            if target == nil {
                if let current, current.ok { sync(current) }
                if waitingForStart && current?.state != .starting { update(nil) }
            }
            notice = confirmsRunning(current) ? retry : unconfirmed
            return false
        }

        switch await finishWatch(confirmed, send: send) {
        case .ended: return true
        case .running: notice = retry
        case .unknown: notice = unconfirmed
        }
        return false
    }

    private enum WatchOutcome { case ended, running, unknown }

    private func confirmsRunning(_ reply: WatchLiveLink.WatchStatus?) -> Bool {
        guard let reply, reply.ok, reply.state == .running, let target else { return false }
        return reply.session == target.id
    }

    private func finishWatch(_ confirmed: Target, send: Send) async -> WatchOutcome {
        let id = confirmed.id
        guard target?.id == id, !Task.isCancelled else { return retired.contains(id) ? .ended : .unknown }
        let current = await send(.status, nil)
        guard target?.id == id, !Task.isCancelled else { return retired.contains(id) ? .ended : .unknown }
        guard let current, current.ok else { return .unknown }
        guard current.session == id,
              current.state == .running || current.state == .paused else {
            sync(current)
            if retired.contains(id) { return .ended }
            return confirmsRunning(current) ? .running : .unknown
        }
        // lsStat 不含类型，跑步可能暂显为力量。只要 UUID 相同就以手表回复校正。
        if let kind = current.kind { target = Target(id: id, kind: kind) }
        verifiedID = id
        var reply = await send(.end, id)
        if reply == nil, target?.id == id, !Task.isCancelled {
            // 只补查一次，绝不补发结束。lsEnd 或文件也可能在等待期间已到达。
            reply = await send(.status, nil)
        }
        if retired.contains(id) { return .ended }
        guard let reply, reply.ok, reply.session == id,
              reply.state == .finishing || reply.state == .summary else {
            if let reply, reply.ok, target?.id == id { sync(reply) }
            return confirmsRunning(reply) ? .running : .unknown
        }
        receive(id: id, kind: confirmed.kind, ended: true)
        return .ended
    }
}

struct CameraWorkoutEndButton: View {
    let ending: PhoneWorkoutEnding
    let bridge: (any PhoneWatchBridge)?
    let camera: VisionPhoneCounter
    let finishCamera: @MainActor () async -> Void
    var onConfirmationChange: ((Bool) -> Void)? = nil

    var body: some View {
        WorkoutEndButton(ending: ending, bridge: bridge, camera: camera, finishCamera: finishCamera,
                         onConfirmationChange: onConfirmationChange) {
            Image(systemName: "pause.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.72), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("endWorkout")
    }
}

private struct WorkoutEndButton<Label: View>: View {
    let ending: PhoneWorkoutEnding
    let bridge: (any PhoneWatchBridge)?
    var camera: VisionPhoneCounter? = nil
    var finishCamera: (@MainActor () async -> Void)? = nil
    var onConfirmationChange: ((Bool) -> Void)? = nil
    @ViewBuilder let label: () -> Label

    @Environment(\.scenePhase) private var phase
    @State private var confirming = false
    @State private var selected: PhoneWorkoutEnding.Confirmation?

    var body: some View {
        Button {
            guard !ending.busy else { return }
            selected = ending.confirmation
            confirming = true
            onConfirmationChange?(true)
        } label: {
            label()
                .opacity(ending.busy ? 0 : 1)
                .overlay { if ending.busy { ProgressView() } }
        }
        .disabled(ending.busy)
        .accessibilityLabel(ending.busy ? "正在确认运动状态" : "结束运动")
        .accessibilityHint("打开结束确认")
        .confirmationDialog("结束这次运动？", isPresented: $confirming, titleVisibility: .visible) {
            Button("结束运动", role: .destructive) { confirm() }
                .accessibilityIdentifier("confirmEndWorkout")
            Button("继续运动", role: .cancel) {}
        }
        .onChange(of: confirming) { if !confirming { onConfirmationChange?(false) } }
        .onChange(of: phase) { if phase == .background { confirming = false } }
        .task(id: confirming) {
            if confirming && ending.waitingForStart {
                await ending.refresh { await bridge?.sendCommand($0, session: $1) }
            }
        }
    }

    private func confirm() {
        guard let selected else { return }
        let target = ending.confirmedTarget(for: selected)
        let confirmedAt = Date.now
        // 相机可以先退出。已确认的手表请求不依附于按钮是否仍在屏幕上。
        Task {
            let stopCamera: (@MainActor () async -> Void)?
            if let camera, let finishCamera {
                stopCamera = {
                    await camera.beginWorkoutEnd(at: confirmedAt)
                    await finishCamera()
                }
            } else {
                stopCamera = nil
            }
            await ending.finish(target, stopCamera: stopCamera) { await bridge?.sendCommand($0, session: $1) }
        }
    }
}
