import Foundation

public struct Joint: Sendable {
    public let x, y, confidence: Double

    /// Coordinates must have equal scale on both axes (e.g. pixels).
    public init(x: Double, y: Double, confidence: Double) {
        self.x = x
        self.y = y
        self.confidence = confidence
    }
}

public struct Leg: Sendable {
    public let hip, knee, ankle: Joint

    public init(hip: Joint, knee: Joint, ankle: Joint) {
        self.hip = hip
        self.knee = knee
        self.ankle = ankle
    }

    public var kneeAngle: Double? {
        guard [hip, knee, ankle].allSatisfy({ (0.55...1).contains($0.confidence) }) else { return nil }
        let a = (hip.x - knee.x, hip.y - knee.y)
        let b = (ankle.x - knee.x, ankle.y - knee.y)
        let divisor = hypot(a.0, a.1) * hypot(b.0, b.1)
        guard divisor > 0 else { return nil }
        let cosine = (a.0 * b.0 + a.1 * b.1) / divisor
        guard cosine.isFinite else { return nil }
        return acos(min(1, max(-1, cosine))) * 180 / .pi
    }
}

/// A side-view movement heuristic. Thresholds are for segmentation only.
public struct SquatCounter: Sendable {
    public enum Phase: Sendable { case waiting, standing, bent }

    public private(set) var phase = Phase.waiting
    public private(set) var count = 0
    private var candidateSince: Double?
    private var lastTime: Double?
    private var lastStanding: Double?

    public init() {}

    public mutating func interrupt() {
        phase = .waiting
        lastTime = nil
        candidateSince = nil
        lastStanding = nil
    }

    /// Pass nil for occlusion, multiple people, or a failed observation.
    public mutating func observe(angle: Double?, at time: TimeInterval) {
        guard let angle, (0...180).contains(angle), time.isFinite else {
            interrupt()
            return
        }
        if let lastTime {
            guard time > lastTime else { return }
            if time - lastTime > 0.6 { interrupt() }
        }
        lastTime = time
        if phase == .standing && angle >= 155 { lastStanding = time }
        let reached = phase == .standing ? angle <= 105 : angle >= 155
        guard reached else { candidateSince = nil; return }
        guard let since = candidateSince else { candidateSince = time; return }
        guard time - since >= 0.12 else { return }
        candidateSince = nil
        switch phase {
        case .standing:
            phase = .bent
        case .waiting, .bent:
            if phase == .bent, let lastStanding, time - lastStanding >= 0.55 {
                count += 1
            }
            lastStanding = time
            phase = .standing
        }
    }
}
