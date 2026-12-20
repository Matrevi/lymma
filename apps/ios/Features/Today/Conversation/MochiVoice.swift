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

/// 用户结束和识别最终结果可能先后到达。部分结果只用于显示，每段录音只交付一次。
struct MochiTranscript {
    private(set) var text = ""
    private(set) var isFinal = false
    private var ended = false
    private var closed = false

    mutating func update(_ value: String, final: Bool) -> String? {
        guard !closed, !isFinal else { return nil }
        text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        isFinal = final
        return take()
    }

    mutating func end() -> String? {
        ended = true
        return take()
    }

    mutating func cancel() {
        closed = true
        text = ""
    }

    private mutating func take() -> String? {
        guard !closed, ended, isFinal else { return nil }
        closed = true
        return text.isEmpty ? nil : text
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
    private(set) var transcript = MochiTranscript()
    private(set) var handsFree = false
    @ObservationIgnored private var completion: ((String) -> Void)?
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

    func begin(completion: @escaping (String) -> Void) {
        guard state == .idle, !requesting else { return }
        notice = nil
        transcript = MochiTranscript()
        handsFree = false
        #if DEBUG
        // 仅隔离日记的 UI 用例注入转写，自动化运行绝不采集周围声音。
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-journal") && args.contains("-test-mochi-voice") {
            self.completion = completion
            _ = transcript.update("在家，只有一对哑铃", final: true)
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
                let final = result?.isFinal == true
                let failed = error != nil
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    if failed {
                        self.fail("未能完成转写，请再试一次")
                        return
                    }
                    let value = self.transcript.update(text ?? "", final: final)
                    if final && self.state == .transcribing { self.finish(value) }
                }
            }
            try audio.start()
            state = .listening
            timer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard let self, self.generation == id else { return }
                self.fail("已达到 60 秒上限，本次语音未发送")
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
            if mic && speech == .authorized { notice = "已就绪，请再点麦克风说话" }
            else { permissionDenied = true }
        }
    }

    func slide(_ y: CGFloat) {
        guard capturing else { return }
        if y < -56 { state = .cancelling }
        else if y > -36 { state = .listening }
    }

    func continueHandsFree() {
        if state == .listening { handsFree = true }
    }

    func release() {
        guard capturing else { return }
        guard state == .listening else { reset(); return }
        state = .transcribing
        stopInput()
        timer?.cancel()
        let value = transcript.end()
        if transcript.isFinal {
            finish(value)
            return
        }
        let id = generation
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self, self.generation == id else { return }
            self.fail("未收到完整转写，本次语音未发送")
        }
    }

    private func fail(_ reason: String) {
        let cancelled = state == .cancelling
        reset()
        if !cancelled { notice = reason }
    }

    private func finish(_ text: String?) {
        guard let text else { fail("没有听清，请重试或写消息"); return }
        let action = completion
        reset()
        action?(text)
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
        transcript.cancel()
        handsFree = false
        levels = [Double](repeating: 0, count: 5)
        state = .idle
        notice = nil
    }
}

/// 同一个识别器处理点按与按住，避免松手后再触发一遍点按。
struct MochiHold: UIGestureRecognizerRepresentable {
    let voice: MochiVoice
    let start: () -> Void

    final class Coordinator {
        var y: CGFloat = 0
        var began = ContinuousClock.now
        var stopping = false
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0
        return hold
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        let y = hold.location(in: nil).y
        let gesture = context.coordinator
        switch hold.state {
        case .began:
            gesture.y = y
            gesture.began = .now
            gesture.stopping = voice.capturing
            if !gesture.stopping { start() }
        case .changed:
            voice.slide(y - gesture.y)
        case .ended:
            voice.slide(y - gesture.y)
            if gesture.stopping || voice.state == .cancelling ||
                gesture.began.duration(to: .now) >= .milliseconds(250) {
                voice.release()
            } else {
                voice.continueHandsFree()
            }
        case .cancelled:
            voice.reset()
        default: break
        }
    }
}
