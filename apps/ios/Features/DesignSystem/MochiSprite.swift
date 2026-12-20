import SwiftUI

/// 小屋负责时钟和位置。墨驰仅发布需要换图的状态，语音与显示方向彼此独立。
@MainActor @Observable
final class MochiSprite {
    private let speech = MochiSpeech()
    let canGreet: Bool
    private(set) var frame: MochiFrame = .front
    private(set) var expression: MochiExpression?
    private(set) var greetingNow = false
    private(set) var ready = false
    @ObservationIgnored private(set) var yaw: Float = 0
    @ObservationIgnored private var performance = MochiPerformance()
    @ObservationIgnored private var started = 0.0
    @ObservationIgnored private var blinkAt = 0.0
    @ObservationIgnored private var opening = 0.0
    @ObservationIgnored private var reduced = false
    @ObservationIgnored private var voiceOver = false
    @ObservationIgnored private var onMat = false

    init(frames: MochiFrames = .bundled) throws {
        guard frames.canTurn else { throw CocoaError(.fileReadCorruptFile) }
        canGreet = frames.canGreet
    }

    var direction: String { frame.direction }

    func start(yaw: Float, reduced: Bool, voiceOver: Bool) {
        self.reduced = reduced
        self.voiceOver = voiceOver
        ready = true
        blinkAt = CACurrentMediaTime() + 1.8
        rotate(to: yaw)
        if onMat && canGreet && !voiceOver { speech.prepare() }
    }

    func preferences(reduced: Bool, voiceOver: Bool) {
        guard self.reduced != reduced || self.voiceOver != voiceOver else { return }
        self.reduced = reduced
        self.voiceOver = voiceOver
        reset()
        if voiceOver { speech.cancelPreparation() }
        else if ready && onMat && canGreet { speech.prepare() }
    }

    func hide() {
        ready = false
        speech.cancelPreparation()
        reset()
    }

    private func reset() {
        performance.hide()
        settle()
    }

    func interrupt() {
        guard let id = performance.active else { return }
        performance.finish(id, now: CACurrentMediaTime())
        settle()
    }

    private func settle() {
        speech.stop()
        greetingNow = false
        opening = 0
        expression = nil
        if onMat { frame = MochiFrame.view(yaw) }
    }

    func place(_ pose: MochiFrame?) {
        let free = pose == nil
        if free != onMat {
            onMat = free
            reset()
            yaw = 0
            if !free { speech.cancelPreparation() }
            else if ready && canGreet && !voiceOver { speech.prepare() }
        }
        if let pose {
            if frame != pose { frame = pose }
        } else if !greetingNow { frame = MochiFrame.view(yaw) }
    }

    func tap(accessible: Bool = false) {
        guard ready, onMat else { return }
        if accessible && greetingNow { interrupt(); return }
        if accessible { rotate(to: 0) }
        guard canGreet else { rotate(to: 0); return }
        let now = CACurrentMediaTime()
        let front = MochiFrame.view(yaw) == .front
        switch performance.tap(yaw: front ? 0 : yaw, now: now) {
        case .center: rotate(to: 0)
        case .start:
            greetingNow = true
            started = now
            expression = nil
            if reduced { frame = .wave }
            if voiceOver { UIAccessibility.post(notification: .announcement, argument: speech.announce()) }
            else { speech.prepare() }
        case .settle: settle()
        default: break
        }
    }

    func rotate(to target: Float) {
        guard onMat, target.isFinite else { return }
        yaw = target.remainder(dividingBy: 2 * .pi)
        frame = .pose(yaw: yaw, elapsed: greetingNow ? CACurrentMediaTime() - started : nil, reduced: reduced)
        expression = nil
    }

    func update(dt: Double) {
        guard ready, onMat else { return }
        let now = CACurrentMediaTime()
        if greetingNow {
            let elapsed = now - started
            switch performance.advance(elapsed: elapsed, now: now) {
            case .speak: if !voiceOver { speech.play() }
            case .settle: settle(); return
            default: break
            }
            let pose = MochiFrame.pose(yaw: yaw, elapsed: elapsed, reduced: reduced)
            if frame != pose { frame = pose }
            if !reduced && !voiceOver {
                opening = MochiCurve.smooth(opening, target: speech.opening(), dt: dt)
                let mouth = MochiFrame.view(yaw) == .front ? MochiExpression.mouth(open: opening) : nil
                if expression != mouth { expression = mouth }
            }
        } else if !reduced {
            if now > blinkAt + 0.14 { blinkAt = now + Double.random(in: 2.8...5.0) }
            let eyes: MochiExpression? = frame == .front && now >= blinkAt ? .blink : nil
            if expression != eyes { expression = eyes }
        }
    }
}
