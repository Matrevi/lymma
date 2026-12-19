import AVFoundation
import Speech
import SwiftUI

/// 音频线程只追加本机识别缓冲，不访问 UI 或账号。
private final class MochiInput: @unchecked Sendable {
    let request = SFSpeechAudioBufferRecognitionRequest()

    func receive(_ buffer: AVAudioPCMBuffer) -> Double {
        request.append(buffer)
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var power: Float = 0
        for i in stride(from: 0, to: Int(buffer.frameLength), by: 4) { power += channel[i] * channel[i] }
        return min(1, Double(sqrt(power * 4 / Float(buffer.frameLength))) * 11)
    }
}

@MainActor @Observable final class MochiVoice: NSObject, AVSpeechSynthesizerDelegate {
    static let willSpeak = Notification.Name("lymma.mochi.willSpeak")
    enum State { case idle, listening, cancelling, transcribing }
    private(set) var state = State.idle
    private(set) var levels = [Double](repeating: 0, count: 5)
    var notice: String?
    var permissionDenied = false
    private(set) var reading: UUID?
    @ObservationIgnored private var currentLine: ObjectIdentifier?
    var capturing: Bool { state == .listening || state == .cancelling }
    @ObservationIgnored private var player: AVSpeechSynthesizer?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var input: MochiInput?
    @ObservationIgnored private var job: SFSpeechRecognitionTask?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var recognized = ""
    @ObservationIgnored private var completion: ((String, Bool) -> Void)?
    @ObservationIgnored private var requesting = false

    func speak(_ text: String, messageID: UUID? = nil) {
        guard state == .idle else { return }
        NotificationCenter.default.post(name: Self.willSpeak, object: nil)
        if player == nil { player = AVSpeechSynthesizer() }
        player?.delegate = self
        player?.stopSpeaking(at: .immediate)
        let line = AVSpeechUtterance(string: text)
        line.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        currentLine = ObjectIdentifier(line)
        reading = messageID
        player?.speak(line)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let line = ObjectIdentifier(utterance)
        Task { @MainActor in
            if currentLine == line { reading = nil; currentLine = nil }
        }
    }

    func begin(completion: @escaping (String, Bool) -> Void) {
        guard state == .idle, !requesting else { return }
        notice = nil
        #if DEBUG
        // 仅隔离日记的 UI 用例注入转写，自动化运行绝不采集周围声音。
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-journal") && args.contains("-test-mochi-voice") {
            self.completion = completion
            recognized = "在家，只有一对哑铃"
            state = .listening
            return
        }
        #endif
        guard AVAudioApplication.shared.recordPermission == .granted,
              SFSpeechRecognizer.authorizationStatus() == .authorized else {
            requestAccess()
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            notice = "本机中文识别暂不可用，请写消息"
            return
        }
        player?.stopSpeaking(at: .immediate)
        NotificationCenter.default.post(name: Self.willSpeak, object: nil)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let audio = AVAudioEngine()
            let node = audio.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            let stream = MochiInput()
            stream.request.requiresOnDeviceRecognition = true
            stream.request.shouldReportPartialResults = true
            let id = UUID()
            generation = id
            self.completion = completion
            engine = audio
            input = stream
            node.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable [weak self] buffer, _ in
                let level = stream.receive(buffer)
                Task { @MainActor in
                    guard let self, self.generation == id, self.capturing else { return }
                    self.levels = Array(self.levels.suffix(4)) + [level]
                }
            }
            job = recognizer.recognitionTask(with: stream.request) { @Sendable [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let finished = result?.isFinal == true || error != nil
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    if let text { self.recognized = text }
                    if finished && self.state == .transcribing { self.finish(draft: false) }
                    else if finished && self.capturing { self.finish(draft: true) }
                }
            }
            try audio.start()
            state = .listening
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                self?.finish(draft: true)
            }
        } catch {
            reset()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(.soloAmbient)
            notice = "麦克风暂不可用，请写消息"
        }
    }

    private func requestAccess() {
        requesting = true
        Task {
            let mic = await AVAudioApplication.requestRecordPermission()
            let speech: SFSpeechRecognizerAuthorizationStatus = mic ? await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            } : .denied
            requesting = false
            // 系统弹窗会中断原来的按压。即便授权成功也需要用户重新触发。
            if mic && speech == .authorized { notice = "已就绪，请再按住说话" }
            else { permissionDenied = true }
        }
    }

    func slide(_ y: CGFloat) {
        guard capturing else { return }
        if y < -56 { state = .cancelling }
        else if y > -36 { state = .listening }
    }

    func release() {
        guard capturing else { return }
        guard state == .listening else { reset(); return }
        state = .transcribing
        stopInput()
        timer?.cancel()
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.finish(draft: false)
        }
    }

    private func finish(draft: Bool) {
        let text = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = completion
        let cancelled = state == .cancelling
        reset()
        guard !cancelled else { return }
        if text.isEmpty { notice = "没有听清，请重试或写消息" }
        else { action?(text, draft) }
    }

    private func stopInput() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        input?.request.endAudio()
        input = nil
        self.engine = nil
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.soloAmbient)
    }

    func reset() {
        generation = UUID()
        currentLine = nil
        reading = nil
        timer?.cancel()
        player?.stopSpeaking(at: .immediate)
        stopInput()
        job?.cancel()
        job = nil
        completion = nil
        recognized = ""
        levels = [Double](repeating: 0, count: 5)
        state = .idle
        notice = nil
    }
}

/// 系统取消手势时清掉本次输入，不能按正常松手发送。
struct MochiHold: UIGestureRecognizerRepresentable {
    let start: () -> Void
    let move: (CGFloat) -> Void
    let release: () -> Void
    let cancel: () -> Void

    final class Coordinator { var y: CGFloat = 0 }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.25
        return hold
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        let y = hold.location(in: nil).y
        switch hold.state {
        case .began:
            context.coordinator.y = y
            start()
        case .changed: move(y - context.coordinator.y)
        case .ended:
            move(y - context.coordinator.y)
            release()
        case .cancelled, .failed: cancel()
        default: break
        }
    }
}
