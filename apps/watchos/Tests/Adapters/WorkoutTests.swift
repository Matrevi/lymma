import Testing
@testable import LymmaWatch

@Test func timerTransitions() async throws {
    let timer = ForegroundTimer()
    var stream = await timer.snapshots().makeAsyncIterator()
    let initial = await stream.next()
    #expect(initial?.phase == .idle)
    await timer.startStrength()
    let first = try #require(await stream.next())
    #expect(first.phase == .running)
    #expect(first.heartRateBPM == nil && first.activeKcal == nil)
    await timer.startStrength()
    await timer.pause()
    let paused = try #require(await stream.next())
    #expect(paused.phase == .paused)
    #expect(paused.sessionID == first.sessionID)
    await timer.resume()
    #expect(await stream.next()?.phase == .running)
    await timer.finishAndSave()
    #expect(await stream.next()?.phase == .idle)
}

@Test func hourBoundary() {
    #expect(WorkoutView.duration(3_599_999) == "59:59")
    #expect(WorkoutView.duration(3_600_000) == "1:00:00")
}
