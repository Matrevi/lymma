import AVFoundation
import Foundation
import Testing
@testable import LymmaPhone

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
