import Foundation
import Testing
import TrainingCore

@Test func restTimerSubtractsConfirmationDelayFromFinishedAt() {
    let finishedAt = Date(timeIntervalSince1970: 1_766_044_800) // 2026-12-18T08:00:00Z
    let confirmedAt = finishedAt.addingTimeInterval(9)
    let deadline = RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: confirmedAt,
        targetSeconds: 60
    )
    #expect(deadline == finishedAt.addingTimeInterval(60))
    #expect(deadline?.timeIntervalSince(confirmedAt) == 51)
}

@Test func restTimerSuppressesExpiredEditsBackfillsAndInterruptions() {
    let finishedAt = Date(timeIntervalSince1970: 1_766_044_800)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(60),
        targetSeconds: 60
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(75),
        targetSeconds: 60
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(5),
        targetSeconds: 60,
        isRevisionEdit: true
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(5),
        targetSeconds: 60,
        isBackfill: true
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(5),
        targetSeconds: 60,
        hasNextSetStarted: true
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(5),
        targetSeconds: 60,
        sessionEnded: true
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(5),
        targetSeconds: 60,
        clockStable: false
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt.addingTimeInterval(-1),
        targetSeconds: 60
    ) == nil)
    #expect(RestTimerPolicy.restUntil(
        finishedAt: finishedAt,
        confirmedAt: finishedAt,
        targetSeconds: 0
    ) == nil)
}
