import AVFoundation
import Foundation
import os

struct MochiCurve: Decodable {
    let version: Int
    let duration: Double
    let keys: [[Double]]

    var valid: Bool {
        guard version == 1, duration.isFinite, duration > 0,
              keys.first == [0, 0], keys.last == [duration, 0] else { return false }
        var last = -1.0
        for key in keys {
            guard key.count == 2, key[0].isFinite, key[0] > last,
                  key[1].isFinite, (0...1).contains(key[1]) else { return false }
            last = key[0]
        }
        return true
    }

    func matches(_ seconds: Double) -> Bool {
        valid && abs(duration - seconds) <= 0.05
    }

    func open(at time: Double) -> Double {
        guard time.isFinite, time > 0, time < duration,
              let i = keys.firstIndex(where: { $0.first ?? 0 >= time }), i > 0,
              keys[i - 1].count == 2, keys[i].count == 2 else { return 0 }
        let a = keys[i - 1], b = keys[i]
        return a[1] + (b[1] - a[1]) * ((time - a[0]) / (b[0] - a[0]))
    }

    static func smooth(_ last: Double, target: Double, dt: Double) -> Double {
        let t90 = target > last ? 0.040 : 0.070
        return target + (last - target) * pow(0.1, max(0, dt) / t90)
    }

    static func fallback(at time: Double, duration: Double) -> Double {
        guard time > 0, time < duration else { return 0 }
        let cycle = Self(version: 1, duration: 0.6,
                         keys: [[0,0], [0.15,0.36], [0.30,0.12], [0.45,0.58], [0.60,0]])
        return cycle.open(at: time.truncatingRemainder(dividingBy: 0.6)) * min(1, time * 10, (duration - time) * 10)
    }

    /// 合成语音只分析本句的单声道样本。20 ms 均方根，静音有独立下限。
    static func envelope(_ samples: [Int16], rate: Int) -> Self? {
        guard rate > 0, !samples.isEmpty else { return nil }
        let window = max(1, rate / 50)
        let energy = stride(from: 0, to: samples.count, by: window).map { start in
            let part = samples[start..<min(samples.count, start + window)]
            return sqrt(part.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(part.count))
        }
        let sorted = energy.sorted()
        let peak = sorted[Int(Double(sorted.count - 1) * 0.95)]
        let floor = max(40, min(sorted[sorted.count / 10], peak * 0.08))
        guard peak > floor + 1 else { return nil }
        var keys = [[0.0, 0.0]]
        for (index, level) in energy.enumerated() {
            let start = index * window
            let end = min(samples.count, start + window)
            let time = Double(start + end) / (2 * Double(rate))
            keys.append([time, min(1, max(0, (level - floor) / (peak - floor)))])
        }
        let duration = Double(samples.count) / Double(rate)
        keys.append([duration, 0])
        return Self(version: 1, duration: duration, keys: keys)
    }
}

struct MochiGreetings {
    struct Line: Sendable {
        let text: String
        let rate: Float
    }

    static let lines: [Line] = [
        .init(text: "今天练点啥？", rate: 0.48),
        .init(text: "走，跑两圈？", rate: 0.49),
        .init(text: "我陪你热个身。", rate: 0.48),
        .init(text: "来，碰个拳！", rate: 0.50),
        .init(text: "慢慢来，别着急。", rate: 0.47),
        .init(text: "先活动下肩膀？", rate: 0.49),
        .init(text: "水带了吗？", rate: 0.47),
        .init(text: "要不，伸个懒腰？", rate: 0.49)
    ]

    private var order = lines.indices.shuffled()
    private var index = 0
    var current: Line { Self.lines[order[index]] }

    mutating func advance() {
        let last = order[index]
        index += 1
        if index == order.count {
            order.shuffle()
            index = 0
            if order[0] == last { order.swapAt(0, 1) }
        }
    }

    static func rank(language: String, gender: AVSpeechSynthesisVoiceGender,
                     quality: AVSpeechSynthesisVoiceQuality, traits: AVSpeechSynthesisVoice.Traits = []) -> Int? {
        guard language == "zh-CN" || language == "zh-TW",
              !traits.contains(.isPersonalVoice), !traits.contains(.isNoveltyVoice) else { return nil }
        return (gender == .male ? 100 : 0) + (language == "zh-CN" ? 10 : 0) + quality.rawValue
    }

    static func systemVoice() -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices().compactMap { voice -> (AVSpeechSynthesisVoice, Int)? in
            guard voice.identifier.hasPrefix("com.apple."),
                  let score = rank(language: voice.language, gender: voice.gender,
                                   quality: voice.quality, traits: voice.voiceTraits) else { return nil }
            return (voice, score)
        }.max(by: { $0.1 < $1.1 })?.0
    }

    static func faded(_ samples: [Int16], rate: Int) -> [Int16]? {
        guard rate > 0, let first = samples.firstIndex(where: { abs(Int($0)) > 100 }),
              let last = samples.lastIndex(where: { abs(Int($0)) > 100 }) else { return nil }
        var clip = Array(samples[max(0, first - rate / 40)..<min(samples.count, last + rate / 15)])
        // 只平滑首尾的几毫秒，保留句中停顿与原始语速。
        let ramp = min(clip.count / 2, rate / 100)
        for offset in 0..<ramp {
            let gain = (1 - cos(.pi * Double(offset) / Double(ramp))) / 2
            let tail = clip.count - 1 - offset
            clip[offset] = Int16(Double(clip[offset]) * gain)
            clip[tail] = Int16(Double(clip[tail]) * gain)
        }
        return clip
    }
}

@MainActor final class MochiSpeech {
    private static var greetings = MochiGreetings()
    typealias Receiver = @MainActor @Sendable ([Int16], Int) -> Void
    typealias StartSynthesis = @Sendable (MochiGreetings.Line, @escaping Receiver) async -> Bool

    private let startSynthesis: StartSynthesis
    private let timeout: Duration
    private var request: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    init(timeout: Duration = .seconds(5), startSynthesis: @escaping StartSynthesis = { line, receive in
        await MochiVoiceWriter.shared.start(line, receive)
    }) {
        self.timeout = timeout
        self.startSynthesis = startSynthesis
    }

    deinit {
        request?.cancel()
        deadline?.cancel()
    }

    private(set) var preparing = false
    private var samples: [Int16] = []
    private struct Clip {
        let line: String
        let curve: MochiCurve
        let player: MochiPlayback
    }
    private var next: Clip?
    private var current: Clip?
    var preparedDuration: Double? { next?.curve.duration }
    private var preparation = 0

    func prepare() {
        let line = Self.greetings.current
        guard next?.line != line.text && !preparing else { return }
        next = nil
        preparing = true
        preparation += 1
        let token = preparation
        deadline = Task { [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            if self?.preparation == token { self?.cancelPreparation() }
        }
        request = Task { [weak self, startSynthesis] in
            guard !Task.isCancelled else { return }
            let started = await startSynthesis(line) { [weak self] chunk, rate in
                guard let self, self.preparation == token else { return }
                if chunk.isEmpty {
                    self.finishPreparation(line: line, rate: rate)
                } else if self.samples.count + chunk.count <= rate * 6 {
                    self.samples.append(contentsOf: chunk)
                } else {
                    self.cancelPreparation()
                }
            }
            if !started, self?.preparation == token { self?.cancelPreparation() }
        }
    }

    /// 系统可以在后台复用 buffer。返回回调前复制样本，只把值传给主线程。
    fileprivate nonisolated static func collect(_ receive: @escaping @MainActor @Sendable ([Int16], Int) -> Void)
        -> @Sendable (AVAudioBuffer) -> Void {
        { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            let rate = Int(pcm.format.sampleRate)
            let count = Int(pcm.frameLength)
            let chunk: [Int16]
            // 部分系统音色用单帧静音标记结束。
            if count <= 1 {
                chunk = []
            } else if let channel = pcm.int16ChannelData?[0] {
                chunk = Array(UnsafeBufferPointer(start: channel, count: count))
            } else if let channel = pcm.floatChannelData?[0] {
                chunk = (0..<count).map { Int16(max(-1, min(1, channel[$0])) * 32767) }
            } else { return }
            DispatchQueue.main.async { receive(chunk, rate) }
        }
    }

    private func finishPreparation(line: MochiGreetings.Line, rate: Int) {
        defer { cancelPreparation() }
        guard let trimmed = MochiGreetings.faded(samples, rate: rate),
              let envelope = MochiCurve.envelope(trimmed, rate: rate), envelope.duration <= 3,
              let audio = try? AVAudioPlayer(data: Self.wave(trimmed, rate: rate)),
              envelope.matches(audio.duration) else { return }
        next = Clip(line: line.text, curve: envelope, player: MochiPlayback(audio))
    }

    // 本机内存里的单声道 PCM16 数据加上 WAVE 文件头，复用正式配音播放器及其时钟。
    static func wave(_ samples: [Int16], rate: Int) -> Data {
        var data = Data("RIFF".utf8)
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        write(bytes + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1))
        write(UInt16(1))
        write(UInt32(rate))
        write(UInt32(rate * 2))
        write(UInt16(2))
        write(UInt16(16))
        data.append(contentsOf: "data".utf8)
        write(bytes)
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    func announce() -> String {
        let line = Self.greetings.current.text
        Self.greetings.advance()
        return line
    }

    func play() {
        guard let clip = next, clip.line == Self.greetings.current.text else { prepare(); return }
        current?.player.stop()
        current = clip
        next = nil
        Self.greetings.advance()
        clip.player.play()
        prepare()
    }

    func opening() -> Double {
        guard let current, let (time, _) = current.player.position else { return 0 }
        return current.curve.open(at: time)
    }

    func stop() {
        current?.player.stop()
        current = nil
    }

    func cancelPreparation() {
        request?.cancel()
        request = nil
        deadline?.cancel()
        deadline = nil
        preparation += 1
        preparing = false
        samples.removeAll()
    }
}

/// 首次查找音色可能阻塞。独立队列串行持有合成器，跨可见期复用，仅回传内存样本。
private actor MochiVoiceWriter {
    static let shared = MochiVoiceWriter()
    private let queue = DispatchSerialQueue(label: "lymma.mochi.synthesis", qos: .utility)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private lazy var writer = AVSpeechSynthesizer()

    func start(_ line: MochiGreetings.Line, _ receive: @escaping MochiSpeech.Receiver) async -> Bool {
        guard !Task.isCancelled, let voice = MochiGreetings.systemVoice(), !Task.isCancelled else { return false }
        let utterance = AVSpeechUtterance(string: line.text)
        utterance.voice = voice
        utterance.rate = line.rate
        utterance.pitchMultiplier = voice.gender == .male ? 1 : 0.84
        guard !writer.isSpeaking, !Task.isCancelled else { return false }
        writer.write(utterance, toBufferCallback: MochiSpeech.collect(receive))
        return true
    }
}

/// 串行处理音频会话。场景回调只尝试读取播放位置，不等待蓝牙和硬件启动。
private final class MochiPlayback: Sendable {
    private static let queue = DispatchQueue(label: "lymma.mochi.playback", qos: .userInitiated)
    private let requested = OSAllocatedUnfairLock(initialState: false)
    private let state: OSAllocatedUnfairLock<State>

    private struct State {
        let player: AVAudioPlayer
        var changedCategory = false

        mutating func stop() {
            player.stop()
            guard changedCategory else { return }
            changedCategory = false
            let session = AVAudioSession.sharedInstance()
            if session.category == .ambient && session.mode == .default {
                try? session.setCategory(.soloAmbient)
            }
        }
    }

    init(_ player: sending AVAudioPlayer) {
        state = OSAllocatedUnfairLock(uncheckedState: State(player: player))
    }

    func play() {
        requested.withLock { $0 = true }
        Self.queue.async { [self] in
            state.withLock { audio in
                let session = AVAudioSession.sharedInstance()
                guard requested.withLock({ $0 }), session.mode == .default,
                      session.category == .ambient || session.category == .soloAmbient else { return }
                if session.category == .soloAmbient {
                    do { try session.setCategory(.ambient) } catch { return }
                    audio.changedCategory = true
                }
                audio.player.currentTime = 0
                guard audio.player.prepareToPlay(), requested.withLock({ $0 }),
                      session.category == .ambient, audio.player.play() else {
                    audio.stop()
                    return
                }
            }
        }
    }

    var position: (Double, Double)? {
        guard requested.withLock({ $0 }) else { return nil }
        return state.withLockIfAvailable { audio -> (Double, Double)? in
            guard audio.player.isPlaying else { return nil }
            return (audio.player.currentTime, audio.player.duration)
        } ?? nil
    }

    func stop() {
        let wasRequested = requested.withLock { flag in
            defer { flag = false }
            return flag
        }
        if wasRequested {
            Self.queue.async { [self] in state.withLock { $0.stop() } }
        }
    }
}
