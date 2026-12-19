import Foundation
import TrainingCore
#if canImport(AVFoundation)
import AVFoundation
#endif

/// 可注入测试替身的端侧语音输出端口（无需联网与麦克风权限）。
protocol SpeechOutputPort: Sendable {
    func duckBackgroundAudio()
    func restoreBackgroundAudio()
    func speak(_ text: String, onFinished: @escaping @Sendable () -> Void)
    func stopSpeaking()
}

/// 端侧离线语音纠偏播报器（遵循 `docs/modules/coach.md`）：
/// - 发声期间短时压低背景音乐，结束、静音、阶段切换或停止时恢复；
/// - 发声期间合并/忽略低优先级消息，高优先级提示可抢占当前播报；
/// - 支持全局静音开关与用户不适自评一键熔断。
actor SpeechCueSpeaker: PhoneCoachingSpeaker {
    private let output: any SpeechOutputPort
    private(set) var isMuted: Bool = false
    private(set) var userReportedDiscomfort: Bool = false
    private(set) var isSpeaking: Bool = false
    private var activeCue: CoachingCue?
    private var utteranceGeneration: UInt64 = 0

    init(output: any SpeechOutputPort) {
        self.output = output
    }

    #if canImport(AVFoundation)
    init() {
        self.output = SystemAVSpeechOutputPort()
    }
    #endif

    func setMuted(_ muted: Bool) {
        isMuted = muted
        if muted {
            cancelActiveSpeech()
        }
    }

    func setUserReportedDiscomfort(_ discomfort: Bool) {
        userReportedDiscomfort = discomfort
        if discomfort {
            cancelActiveSpeech()
        }
    }

    func notifyPhaseChanged() {
        cancelActiveSpeech()
    }

    func stop() {
        cancelActiveSpeech()
    }

    @discardableResult
    func present(_ cue: CoachingCue) -> Bool {
        guard !isMuted, !userReportedDiscomfort else { return false }
        if isSpeaking, let current = activeCue, cue.priority <= current.priority {
            return false
        }
        if isSpeaking {
            output.stopSpeaking()
        }

        utteranceGeneration &+= 1
        let currentGen = utteranceGeneration
        activeCue = cue
        isSpeaking = true
        output.duckBackgroundAudio()
        output.speak(cue.spokenText) { [weak self] in
            Task { await self?.handleUtteranceFinished(generation: currentGen) }
        }
        return true
    }

    /// 播报简短的动作完成确认文案（如「姿势正确」），遵循静音与不适熔断开关。
    @discardableResult
    func announce(_ text: String) -> Bool {
        guard !isMuted, !userReportedDiscomfort, !text.isEmpty else { return false }
        if isSpeaking {
            output.stopSpeaking()
        }
        utteranceGeneration &+= 1
        let currentGen = utteranceGeneration
        activeCue = nil
        isSpeaking = true
        output.duckBackgroundAudio()
        output.speak(text) { [weak self] in
            Task { await self?.handleUtteranceFinished(generation: currentGen) }
        }
        return true
    }

    private func handleUtteranceFinished(generation finishedGen: UInt64) {
        guard finishedGen == utteranceGeneration else { return }
        isSpeaking = false
        activeCue = nil
        output.restoreBackgroundAudio()
    }

    private func cancelActiveSpeech() {
        utteranceGeneration &+= 1
        guard isSpeaking else { return }
        isSpeaking = false
        activeCue = nil
        output.stopSpeaking()
        output.restoreBackgroundAudio()
    }
}

#if canImport(AVFoundation)
final class SystemAVSpeechOutputPort: NSObject, SpeechOutputPort, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.lymma.coach.speech", qos: .userInitiated)
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinished: (@Sendable () -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func duckBackgroundAudio() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
        try? session.setActive(true)
        #endif
    }

    func restoreBackgroundAudio() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    func speak(_ text: String, onFinished: @escaping @Sendable () -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.onFinished = onFinished
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            self.synthesizer.speak(utterance)
        }
    }

    func stopSpeaking() {
        queue.async { [weak self] in
            self?.onFinished = nil
            self?.synthesizer.stopSpeaking(at: .immediate)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        queue.async { [weak self] in
            let callback = self?.onFinished
            self?.onFinished = nil
            callback?()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        queue.async { [weak self] in
            self?.onFinished = nil
        }
    }
}
#endif
