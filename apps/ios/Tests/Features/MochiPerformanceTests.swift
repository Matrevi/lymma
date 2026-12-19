import Foundation
import Testing
@testable import LymmaPhone

@Test func turnAndInterruptDoNotReplayASentence() {
    var state = MochiPerformance()
    #expect(state.tap(yaw: .nan, now: 0) == .ignore)
    #expect(state.tap(yaw: .pi, now: 0) == .center)
    #expect(state.tap(yaw: 2 * .pi, now: 1) == .start(1))
    #expect(state.tap(yaw: 0, now: 1.1) == .ignore)
    #expect(state.tap(yaw: .pi / 2, now: 1.3) == .center)
    #expect(state.active == 1)
    #expect(state.tap(yaw: 0, now: 1.8) == .settle(1))
    #expect(state.tap(yaw: 0, now: 1.9) == .ignore)
    #expect(state.tap(yaw: 0, now: 2.2) == .start(2))
    state.finish(1, now: 2.3)
    #expect(state.active == 2)
    state.hide()
    #expect(state.active == nil)
    #expect(state.tap(yaw: .pi / 36, now: 2.4) == .start(3))
}

@Test func greetingUsesOneVoiceCueAndSettlesEvenIfFramesWereSkipped() {
    var state = MochiPerformance()
    #expect(state.tap(yaw: -.pi / 35, now: 0) == .center)
    #expect(state.tap(yaw: 0, now: 1) == .start(1))
    #expect(state.advance(elapsed: 0.59, now: 1.59) == .ignore)
    #expect(state.advance(elapsed: 0.61, now: 1.61) == .speak)
    #expect(state.advance(elapsed: 1, now: 2) == .ignore)
    #expect(state.advance(elapsed: 3.71, now: 4.71) == .settle(1))
    #expect(state.active == nil)
    #expect(state.tap(yaw: 0, now: 5.1) == .start(2))
    #expect(state.advance(elapsed: 4.2, now: 9.3) == .settle(2))
    #expect(state.advance(elapsed: 4.3, now: 9.4) == .ignore)
}
