import Foundation

/// 使用单调时间做防连点和收势保护。转向和选图不改变问候时钟。
struct MochiPerformance {
    enum Cue: Equatable { case center, start(Int), speak, settle(Int), ignore }

    private(set) var active: Int?
    private var serial = 0
    private var acceptAfter = 0.0
    private var speechPending = false

    mutating func tap(yaw: Float, now: Double) -> Cue {
        guard yaw.isFinite, now.isFinite else { return .ignore }
        guard abs(yaw.remainder(dividingBy: 2 * .pi)) <= .pi / 36 else { return .center }
        guard now >= acceptAfter else { return .ignore }
        if let active {
            finish(active, now: now)
            return .settle(active)
        }
        serial += 1
        active = serial
        speechPending = true
        acceptAfter = now + 0.25
        return .start(serial)
    }

    mutating func advance(elapsed: Double, now: Double) -> Cue {
        guard let active else { return .ignore }
        if elapsed >= 3.70 {
            finish(active, now: now)
            return .settle(active)
        }
        if speechPending, elapsed >= 0.60 {
            speechPending = false
            return elapsed < 1 ? .speak : .ignore
        }
        return .ignore
    }

    mutating func finish(_ id: Int, now: Double) {
        guard active == id else { return }
        active = nil
        speechPending = false
        acceptAfter = now + 0.30
    }

    mutating func hide() {
        active = nil
        speechPending = false
        acceptAfter = 0
    }
}
