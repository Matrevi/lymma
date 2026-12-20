import AVFoundation
import Foundation
import Testing
@testable import LymmaPhone

@Test func greetingSystemMandarinVoiceAvailability() {
    let entries = AVSpeechSynthesisVoice.speechVoices().compactMap { voice -> String? in
        guard !voice.voiceTraits.contains(.isPersonalVoice), !voice.voiceTraits.contains(.isNoveltyVoice),
              voice.identifier.hasPrefix("com.apple."), ["zh-CN", "zh-TW"].contains(voice.language) else { return nil }
        let gender = voice.gender == .male ? "male" : voice.gender == .female ? "female" : "unspecified"
        return "\(voice.language) \(gender) quality=\(voice.quality.rawValue)"
    }.sorted()
    let summary = entries.isEmpty ? "No system Mandarin voice" : entries.joined(separator: "\n")
    Attachment.record(Data(summary.utf8), named: "Mochi-Mandarin-Voices.txt")
    if entries.contains(where: { $0.contains(" male ") }) {
        #expect(MochiGreetings.systemVoice()?.gender == .male)
    }
}

@MainActor @Test func greetingSynthesizesShortAudioWithoutPlaying() async throws {
    let available = await Task.detached { MochiGreetings.systemVoice() != nil }.value
    guard available else { return }
    let voice = MochiSpeech()
    voice.prepare()
    while voice.preparing { try await Task.sleep(for: .milliseconds(25)) }
    let duration = try #require(voice.preparedDuration)
    #expect(duration > 0.25 && duration <= 3)
    #expect(voice.opening() == 0)
}

@Test func greetingRoundsRotateMandarinLinesWithoutRepeats() {
    var lines = MochiGreetings()
    var previous: String?
    #expect(MochiGreetings.lines.count >= 6)
    for _ in 0..<8 {
        var spoken = Set<String>()
        for _ in MochiGreetings.lines {
            let line = lines.current
            #expect(line.text != previous && !line.text.isEmpty)
            #expect((0.45...0.53).contains(line.rate))
            spoken.insert(line.text)
            previous = line.text
            lines.advance()
        }
        #expect(spoken.count == MochiGreetings.lines.count)
    }
}

@Test func greetingPrefersSystemMaleAndExcludesPersonalOrNonMandarinVoices() throws {
    let male = try #require(MochiGreetings.rank(language: "zh-CN", gender: .male, quality: .default))
    let high = try #require(MochiGreetings.rank(language: "zh-CN", gender: .male, quality: .enhanced))
    let other = try #require(MochiGreetings.rank(language: "zh-TW", gender: .male, quality: .default))
    let low = try #require(MochiGreetings.rank(language: "zh-CN", gender: .female, quality: .premium))
    #expect(high > male && male > other && other > low)
    #expect(MochiGreetings.rank(language: "zh-HK", gender: .male, quality: .premium) == nil)
    #expect(MochiGreetings.rank(language: "zh-CN", gender: .male, quality: .premium, traits: .isPersonalVoice) == nil)
    #expect(MochiGreetings.rank(language: "zh-CN", gender: .male, quality: .premium, traits: .isNoveltyVoice) == nil)
}

@Test func greetingFadeProtectsSpeechAndPauses() throws {
    let tone = [Int16](repeating: 9_000, count: 200)
    let pause = [Int16](repeating: 0, count: 100)
    let result = try #require(MochiGreetings.faded(tone + pause + tone, rate: 1_000))
    #expect(result.count == 500 && result.first == 0 && result.last == 0)
    #expect(result[1] > 0 && result[1] < result[5])
    #expect(result[100] == 9_000 && result[250] == 0 && result[400] == 9_000)
    #expect(MochiGreetings.faded(pause, rate: 1_000) == nil)
}

@Test func speechCanPauseAndClosesAfterInterrupt() {
    let curve = MochiCurve(version: 1, duration: 2.4,
        keys: [[0,0], [0.25,1], [0.5,0], [0.74,0], [1.48,0.92], [2.4,0]])
    #expect(curve.valid)
    #expect(curve.open(at: 0.125) == 0.5)
    #expect(curve.open(at: 0.62) == 0)
    #expect(curve.open(at: 2.5) == 0)
    #expect(curve.open(at: .nan) == 0)
    #expect(!MochiCurve(version: 2, duration: 1, keys: [[0,0],[1,0]]).valid)
    for bad in [[0,1], [0.2,2], [0.2,-1], [.infinity,0], [0.2,.nan], []] as [[Double]] {
        #expect(!MochiCurve(version: 1, duration: 1, keys: [[0,0],bad,[1,0]]).valid)
    }
    for hz in [30, 60, 120] {
        var amount = 1.0
        for _ in 0..<Int(ceil(0.15 * Double(hz))) {
            amount = MochiCurve.smooth(amount, target: 0, dt: 1 / Double(hz))
        }
        #expect(amount <= 0.1)
    }
}

@Test func speechEnergyKeepsPausesAndDoesNotAmplifySilence() throws {
    let quiet = [Int16](repeating: 0, count: 200)
    let sound = [Int16](repeating: 8000, count: 200)
    #expect(MochiCurve.envelope(quiet, rate: 1000) == nil)
    let curve = try #require(MochiCurve.envelope(sound + quiet + sound, rate: 1000))
    #expect(curve.valid)
    #expect(curve.open(at: 0.1) == 1)
    #expect(curve.open(at: 0.3) == 0)
    #expect(curve.open(at: 0.5) == 1)
    #expect(curve.matches(0.61))
    #expect(!curve.matches(0.7))
    #expect(MochiCurve.fallback(at: 0.45, duration: 2) > 0.57)
    #expect(MochiCurve.fallback(at: 2, duration: 2) == 0)
}

@Test func mouthPicturesFollowSpeechAndCloseAtRest() {
    #expect(MochiExpression.mouth(open: .nan) == nil)
    #expect(MochiExpression.mouth(open: 0.0) == nil)
    #expect(MochiExpression.mouth(open: 0.2) == .small)
    #expect(MochiExpression.mouth(open: 0.5) == .medium)
    #expect(MochiExpression.mouth(open: 0.9) == .wide)
}

@MainActor @Test func localGreetingWaveUsesTheEnvelopeClock() throws {
    let samples = [Int16](repeating: 4096, count: 22050)
    let curve = try #require(MochiCurve.envelope(samples, rate: 22050))
    let audio = try AVAudioPlayer(data: MochiSpeech.wave(samples, rate: 22050))
    #expect(curve.matches(audio.duration))
    #expect(audio.numberOfChannels == 1)
}
