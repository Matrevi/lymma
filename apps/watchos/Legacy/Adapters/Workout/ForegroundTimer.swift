import Foundation

/// 仅维持当前进程的计时。后续 HealthKit 适配器负责系统训练与落盘。
actor ForegroundTimer: WatchTraining {
    private var id: UUID?
    private var start: ContinuousClock.Instant?
    private var accumulated: Duration = .zero
    private var observers: [UUID: AsyncStream<WorkoutSnapshot>.Continuation] = [:]
    private var ticker: Task<Void, Never>?

    func snapshots() -> AsyncStream<WorkoutSnapshot> {
        let key = UUID()
        let (stream, observer) = AsyncStream<WorkoutSnapshot>.makeStream(bufferingPolicy: .bufferingNewest(1))
        observers[key] = observer
        observer.onTermination = { [weak self] _ in Task { await self?.unsubscribe(key) } }
        observer.yield(snapshot())
        refreshTicker()
        return stream
    }

    private func unsubscribe(_ key: UUID) {
        observers[key] = nil
        refreshTicker()
    }

    func startStrength() {
        guard id == nil else { return }
        id = UUID()
        resume()
    }

    func pause() {
        guard let start else { return }
        accumulated += start.duration(to: .now)
        self.start = nil
        refreshTicker()
        publish()
    }

    func resume() {
        guard id != nil, start == nil else { return }
        start = .now
        refreshTicker()
        publish()
    }

    func finishAndSave() {
        guard id != nil else { return }
        id = nil
        start = nil
        accumulated = .zero
        refreshTicker()
        publish()
    }

    private func refreshTicker() {
        guard start != nil, !observers.isEmpty else {
            ticker?.cancel()
            ticker = nil
            return
        }
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                await self?.publish()
            }
        }
    }

    private func publish() {
        let current = snapshot()
        for observer in observers.values { observer.yield(current) }
    }

    private func snapshot() -> WorkoutSnapshot {
        let elapsed = (accumulated + (start?.duration(to: .now) ?? .zero)).components
        return WorkoutSnapshot(sessionID: id, phase: id == nil ? .idle : (start == nil ? .paused : .running),
                               elapsedMs: elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000,
                               heartRateBPM: nil, activeKcal: nil, lastConfirmedReps: nil, restUntil: nil)
    }
}
