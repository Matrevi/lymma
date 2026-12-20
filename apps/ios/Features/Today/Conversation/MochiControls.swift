import AVFoundation
import SwiftUI

struct MochiControls: View {
    let chat: MochiConversation
    @Bindable var voice: MochiVoice
    let plan: DayPlan?
    let active: Bool

    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var window: Window?
    @State private var mayRead = false
    @State private var deferredWorkout: PhoneWorkoutMode?

    private enum Window: Int, Identifiable {
        case read, write
        var id: Int { rawValue }
    }

    private var status: String? {
        switch voice.state {
        case .listening:
            if !voice.transcript.text.isEmpty { return voice.transcript.text }
            return voice.handsFree ? "再点一次发送" : "松开发送，上滑取消"
        case .cancelling: return "松开取消"
        case .transcribing: return "正在转文字…"
        case .idle:
            return voice.notice ?? chat.replyStatus
        }
    }

    private var usable: Bool { active && phase == .active }
    private var shouldOpen: Bool { usable && chat.openRequested }

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16))
                                             : AnyLayout(HStackLayout(spacing: 4))
        VStack(spacing: 18) {
            preview
            layout {
                if voice.handsFree && voice.capturing {
                    Button { voice.reset() } label: { sideLabel("取消", icon: "xmark") }
                        .accessibilityIdentifier("mochi.cancel")
                } else {
                    Button { window = .write } label: {
                        sideLabel("写消息", icon: "text.bubble")
                    }
                    .disabled(voice.state != .idle)
                    .accessibilityIdentifier("mochi.write")
                }
                microphone
                WorkoutMenu { title, icon in
                    sideLabel(title, icon: icon)
                }
                .disabled(!active || (!session.workoutEnding.showsEnd && (voice.state != .idle || !usable)))
                .accessibilityValue(session.workoutEnding.showsEnd ? "" : (plan?.displayTitle ?? "未安排"))
                .accessibilityIdentifier(session.workoutEnding.showsEnd ? "endHomeWorkout" : "startWorkout")
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .buttonStyle(.plain)
        .onChange(of: shouldOpen, initial: true) {
            guard shouldOpen else { return }
            chat.openRequested = false
            window = .read
        }
        .sheet(item: $window, onDismiss: finishWindow) { mode in
            MochiChatWindow(chat: chat, voice: voice, composing: mode == .write) { workout in
                guard usable, window != nil, deferredWorkout == nil, session.pendingWorkout == nil,
                      !session.workoutEnding.showsEnd else { return false }
                deferredWorkout = workout
                window = nil
                return true
            }
        }
        .alert("无法使用语音", isPresented: Binding(
            get: { window == nil && voice.permissionDenied }, set: { if !$0 { voice.permissionDenied = false } }
        )) {
            Button("写消息") { window = .write }
            Button("打开设置") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            Button("取消", role: .cancel) {}
        } message: { Text("请允许使用麦克风和语音识别，或直接输入文字。") }
        .task(id: voice.notice) {
            guard voice.notice != nil else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            voice.notice = nil
        }
        .onChange(of: chat.error) {
            if usable, window == nil, chat.error != nil { window = .read }
        }
        .onChange(of: usable) { if !usable { silence() } }
        .onDisappear { silence() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                silence()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                silence()
            }
        }
    }

    private func sideLabel(_ text: String, icon: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 26, weight: .medium)).frame(height: 32)
            Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, minHeight: 76)
        .contentShape(Rectangle())
    }

    private var preview: some View {
        let unread = chat.unread
        return Button {
            window = chat.messages.isEmpty && !chat.busy ? .write : .read
        } label: {
            HStack(spacing: 9) {
                if let status {
                    Text(status).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.head)
                } else if let latest = unread.last {
                    if unread.count == 1 {
                        Circle().fill(Palette.honey).frame(width: 9, height: 9)
                    } else {
                        Text("\(unread.count)").font(.caption.bold())
                            .monospacedDigit().rollingNumber(unread.count)
                            .foregroundStyle(Palette.ink).padding(.horizontal, 6)
                            .frame(minHeight: 21).background(Palette.sun, in: Capsule())
                    }
                    Text("墨驰").font(.headline).fixedSize()
                    Text(latest.displayText).font(.body).lineLimit(type.isAccessibilitySize ? nil : 1)
                        .multilineTextAlignment(.leading)
                } else {
                    Image(systemName: "bubble.left.and.bubble.right")
                    Text(chat.messages.isEmpty ? "想聊点什么？" : "查看对话").font(.body.weight(.medium))
                }
                if voice.state == .idle {
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
            .contentTransition(reduced ? .identity : .opacity)
            .animation(reduced ? nil : .snappy(duration: 0.25), value: status)
            .animation(reduced ? nil : .snappy(duration: 0.25), value: unread.last?.id)
        }
        .disabled(voice.state != .idle)
        .accessibilityIdentifier("mochi.preview")
        .accessibilityValue(unread.isEmpty ? "" : "\(unread.count) 条未读")
    }

    private var symbol: some View {
        ZStack {
            if voice.state == .listening && !voice.handsFree && !reduced {
                HStack(spacing: 4) {
                    ForEach(0..<5) { i in
                        Capsule().frame(width: 5, height: CGFloat(9.0 + voice.levels[i] * 32.0))
                    }
                }
                .animation(.smooth(duration: 0.1), value: voice.levels)
                .transition(.scale.combined(with: .opacity))
            } else {
                Image(systemName: micSymbol)
                    .font(.system(size: 36, weight: .semibold))
                    .contentTransition(reduced ? .identity : .symbolEffect(.replace))
            }
        }
    }

    private var recordButton: some View {
        symbol
            .foregroundStyle(Palette.ink)
            .frame(width: 88, height: 88)
            .actionSurface(in: Circle(), tint: voice.capturing ? Palette.honey : Palette.sun, interactive: true)
            .scaleEffect(reduced ? 1 : voice.state == .cancelling ? 0.91 : voice.capturing ? 1.06 : 1)
            .animation(reduced ? nil : .spring(duration: 0.29, bounce: 0.27), value: voice.state)
            .contentShape(Circle())
            .reservesHorizontalDrag()
            .gesture(MochiHold(voice: voice, start: record))
    }

    private var microphone: some View {
        VStack(spacing: 10) {
            recordButton
            Text(voice.capturing ? (voice.state == .cancelling ? "取消" : (voice.handsFree ? "点按发送" : "松开发送")) : "按住说话")
                .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: voice.capturing) { _, live in
            live && session.preferences.haptics
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(voice.capturing ? "结束并发送" : "开始和墨驰说话")
        .accessibilityIdentifier("mochi.microphone")
        .accessibilityAction {
            if voice.capturing { voice.release() }
            else { record(); voice.continueHandsFree() }
        }
        .accessibilityAction(named: "取消录音") { voice.reset() }
    }

    private var micSymbol: String {
        switch voice.state {
        case .idle: "mic.fill"
        case .listening: voice.handsFree ? "stop.fill" : "waveform"
        case .cancelling: "xmark"
        case .transcribing: "text.bubble"
        }
    }

    private func finishWindow() {
        voice.reset()
        chat.save()
        let workout = deferredWorkout
        deferredWorkout = nil
        // 由系统的关闭回调交接，避免相机面板与对话窗口同时呈现。
        if usable, let workout { session.requestWorkout(workout) }
    }

    private func silence() {
        deferredWorkout = nil
        mayRead = false
        voice.reset()
    }

    private func record() {
        guard usable, window == nil, session.pendingWorkout == nil else { return }
        guard chat.canSubmit else { window = .read; return }
        voice.begin { text in
            guard usable, window == nil else { return }
            mayRead = chat.readAloud && !voiceOver
            chat.send(text, spoken: true, startWorkout: session.requestWorkout) { reply in
                if mayRead && window == nil && chat.readAloud { voice.speak(reply, messageID: chat.messages.last?.id) }
            }
        }
    }
}
