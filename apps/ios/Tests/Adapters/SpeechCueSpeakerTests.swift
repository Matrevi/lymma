import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

private final class FakeSpeechOutput: SpeechOutputPort, @unchecked Sendable {
    private(set) var spokenTexts: [String] = []
    private(set) var duckCount = 0
    private(set) var restoreCount = 0
    private(set) var stopCount = 0
    private var lastCompletion: (@Sendable () -> Void)?

    func duckBackgroundAudio() { duckCount += 1 }
    func restoreBackgroundAudio() { restoreCount += 1 }

    func speak(_ text: String, onFinished: @escaping @Sendable () -> Void) {
        spokenTexts.append(text)
        lastCompletion = onFinished
    }

    func stopSpeaking() {
        stopCount += 1
        lastCompletion = nil
    }

    func finishCurrentSpeech() {
        let cb = lastCompletion
        lastCompletion = nil
        cb?()
    }
}

@Test func speechSpeakerDucksRestoresAudioRespectsMuteDiscomfortAndPriority() async {
    let output = FakeSpeechOutput()
    let speaker = SpeechCueSpeaker(output: output)

    let tempoCue = CoachingCue(
        cueID: .curlFastEcc,
        side: "right",
        repIndex: 1,
        evidence: "ecc=500ms",
        issuedAtMs: 1_000
    )
    let deviationCue = CoachingCue(
        cueID: .curlElbowDrift,
        side: "right",
        repIndex: 1,
        evidence: "drift=25deg",
        issuedAtMs: 1_200
    )

    // 正常播报并压低背景音
    #expect(await speaker.present(tempoCue))
    #expect(output.duckCount == 1)
    #expect(output.spokenTexts == [CoachingCueID.curlFastEcc.spokenText])

    // 发声期间同/低优提示被忽略，高优提示抢占播报
    #expect(await !speaker.present(tempoCue))
    #expect(await speaker.present(deviationCue))
    #expect(output.stopCount == 1)
    #expect(output.spokenTexts.last == CoachingCueID.curlElbowDrift.spokenText)

    // 播报完成后自动恢复背景音
    output.finishCurrentSpeech()
    try? await Task.sleep(for: .milliseconds(20))
    #expect(output.restoreCount == 1)

    // 静音后拒绝新播报
    await speaker.setMuted(true)
    #expect(await !speaker.present(deviationCue))

    // 取消静音但报告不适时同样阻断激励
    await speaker.setMuted(false)
    await speaker.setUserReportedDiscomfort(true)
    #expect(await !speaker.present(deviationCue))
    #expect(await !speaker.announce("姿势正确"))

    // 解除不适后允许播报动作完成确认文案
    await speaker.setUserReportedDiscomfort(false)
    #expect(await speaker.announce("姿势正确"))
    #expect(output.spokenTexts.last == "姿势正确")
}
