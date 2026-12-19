import SwiftUI

/// 固定机位。只更新角色和局部效果，不持有可平移的相机。
@MainActor @Observable
final class MochiRoom {
    let figure: MochiSprite
    private(set) var activity: RoomActivity
    private(set) var position: CGPoint
    private(set) var walking = false
    private(set) var lift: CGFloat = 0
    private(set) var skip: RopeCycle?
    @ObservationIgnored private var movement: RoomWalk?
    @ObservationIgnored private var time = 0.0
    @ObservationIgnored private var twitchUntil = 0.0
    @ObservationIgnored private var reduced = false

    init(moment: MochiRoomMoment) throws {
        figure = try MochiSprite()
        activity = moment.activity
        position = moment.activity.anchor
        place()
    }

    func start(yaw: Float, reduced: Bool, voiceOver: Bool) {
        self.reduced = reduced
        figure.start(yaw: activity == .mat ? yaw : 0, reduced: reduced, voiceOver: voiceOver)
        place()
    }

    func hide() {
        movement = nil
        figure.hide()
    }

    func preferences(reduced: Bool, voiceOver: Bool) {
        self.reduced = reduced
        figure.preferences(reduced: reduced, voiceOver: voiceOver)
        if reduced {
            movement = nil
            walking = false
            twitchUntil = 0
        }
        place()
    }

    var label: String {
        if walking { return "正在移动" }
        if activity != .mat { return activity.rawValue }
        return figure.direction + (figure.greetingNow ? "，正在问候" : "")
    }

    func canTurn(from point: CGPoint, through lens: RoomProjection) -> Bool {
        !walking && activity == .mat && touchesFigure(point, through: lens)
    }

    private func touchesFigure(_ point: CGPoint, through lens: RoomProjection) -> Bool {
        let rect = lens.frame(for: figure.frame, feet: position)
            .offsetBy(dx: 0, dy: -lift * lens.side)
        if RoomDepth.shared?.occludes(lens.unit(point), at: position.y) == true { return false }
        let sideInset = activity == .sleep || activity == .game ? 0.04 : 0.15
        return rect.insetBy(dx: rect.width * sideInset, dy: rect.height * 0.018).contains(point)
    }

    func tap(_ point: CGPoint, through lens: RoomProjection) {
        if !walking && touchesFigure(point, through: lens) {
            touchResident()
        } else if let target = lens.furniture(at: point) {
            choose(target)
        }
    }

    func touchResident(accessible: Bool = false) {
        guard !walking else { return }
        switch activity {
        case .mat: figure.tap(accessible: accessible)
        case .sleep:
            if !reduced { twitchUntil = time + 0.86 }
        default: choose(.mat)
        }
    }

    func choose(_ next: RoomActivity) {
        guard next != activity else { return }
        let distance = hypot(position.x - next.anchor.x, position.y - next.anchor.y)
        let elevation = walking ? lift : activity.bedHeight + lift
        let phase = movement?.sample(time: time).phase ?? 0
        movement = !reduced && distance > 0.01
            ? RoomWalk(from: position, lift: elevation, to: next, phase: phase) : nil
        walking = movement != nil
        activity = next
        twitchUntil = 0
        time = 0
        place()
    }

    func update(dt: Double) {
        figure.update(dt: dt)
        guard figure.ready, !reduced else { return }
        time += min(0.1, max(0, dt))
        if walking || activity == .sleep || activity == .weights || activity == .skip { place() }
    }

    private func place() {
        if let movement, time < movement.duration {
            let step = movement.sample(time: time)
            position = step.ground
            lift = step.lift
            if skip != nil { skip = nil }
            figure.place(step.pose)
            return
        }
        if walking {
            movement = nil
            walking = false
            time = 0
        }
        var restingLift: CGFloat = 0
        if activity == .sleep && !reduced {
            let twitch = max(0, twitchUntil - time)
            let roll = sin(twitch * 2 * .pi / 0.86) * sin(twitch * .pi / 0.86)
            restingLift = sin(time * 1.85) * 0.002 + 0.01 * roll
        }
        if lift != restingLift { lift = restingLift }
        if position != activity.anchor { position = activity.anchor }
        if !walking && activity == .skip { skip = RopeCycle(time: reduced ? 0 : time) }
        else if skip != nil { skip = nil }
        figure.place(activity.pose(time: time, still: reduced))
    }
}
