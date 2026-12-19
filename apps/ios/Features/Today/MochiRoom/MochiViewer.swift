import AVFoundation
import SwiftUI

struct MochiViewer: View {
    let isCurrent: Bool
    var input: MochiRoomMoment?
    @Environment(\.scenePhase) private var phase
    @State private var yaw: Float = 0

    var body: some View {
        GeometryReader { proxy in
            let lens = RoomProjection(size: proxy.size)
            if isCurrent && phase == .active {
                TimelineView(.everyMinute) { context in
                    let moment = MochiRoomMoment.current(at: context.date, input: input)
                    LiveRoom(moment: moment, lens: lens, yaw: $yaw)
                        .id(moment)
                }
            } else if isCurrent && phase == .inactive {
                let moment = MochiRoomMoment.current(at: .now, input: input)
                RoomCharacter(room: nil, lens: lens, moment: moment, yaw: yaw)
                    .background {
                        Image(uiImage: moment.backdrop ?? UIImage())
                            .resizable().frame(width: lens.background.width, height: lens.background.height)
                    }
                    .clipped()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension MochiRoomMoment {
    var backdrop: UIImage? {
        UIImage(named: "lymma-mochi-room-" + light.rawValue + ".jpg")
    }
}

private struct LiveRoom: View {
    let moment: MochiRoomMoment
    let lens: RoomProjection
    @Binding var yaw: Float
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var room: MochiRoom?
    @State private var origin: Float?

    private var backdrop: UIImage? { moment.backdrop }

    var body: some View {
        ZStack {
            if let backdrop {
                Image(uiImage: backdrop).resizable()
                    .frame(width: lens.background.width, height: lens.background.height)
                    .allowsHitTesting(false)
            }
            RoomCharacter(room: room, lens: lens, moment: moment, yaw: yaw)
                .allowsHitTesting(false)
        }
        .frame(width: lens.size.width, height: lens.size.height)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { drag in
            guard let room, room.canTurn(from: drag.startLocation, through: lens) else { return }
            let delta = MochiTurn.delta(drag.translation, width: lens.size.width)
            guard delta != 0 else { return }
            if origin == nil { origin = room.figure.yaw }
            room.figure.rotate(to: (origin ?? 0) + delta)
        }.onEnded { _ in origin = nil })
        .onTapGesture { point in
            if backdrop != nil { room?.tap(point, through: lens) }
        }
        .onAppear {
            guard let loaded = try? MochiRoom(moment: moment) else { return }
            loaded.start(yaw: yaw, reduced: reduced, voiceOver: voiceOver)
            room = loaded
        }
        .onDisappear {
            if let room {
                yaw = room.figure.yaw
                room.hide()
            }
            room = nil
            origin = nil
        }
        .overlay {
            if let room { RoomClock(room: room, reduced: reduced).allowsHitTesting(false) }
        }
        .onChange(of: reduced) { _, _ in room?.preferences(reduced: reduced, voiceOver: voiceOver) }
        .onChange(of: voiceOver) { _, _ in room?.preferences(reduced: reduced, voiceOver: voiceOver) }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notice in
            if notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                room?.figure.interrupt()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notice in
            if notice.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                room?.figure.interrupt()
            }
        }
        .accessibilityRepresentation {
            Text("墨驰")
                .accessibilityIdentifier("homeMochi")
                .accessibilityValue(room?.label ?? "正面静帧")
                .modifier(RoomActions(room: backdrop == nil ? nil : room))
        }
    }
}

/// 独立时钟避免每帧重建背景。静止时不刷新，减弱动态时仅保留问候的时序。
private struct RoomClock: View {
    let room: MochiRoom
    let reduced: Bool

    var body: some View {
        let fast = room.walking || room.activity == .skip || room.figure.greetingNow
        let idle = room.activity == .stretch || room.activity == .window || room.activity == .game
        let paused = (reduced || idle) && !room.walking && !room.figure.greetingNow
        TimelineView(.animation(minimumInterval: fast ? 1.0 / 60 : 1.0 / 24, paused: paused)) { tick in
            Color.clear.onChange(of: tick.date) { before, now in
                room.update(dt: now.timeIntervalSince(before))
            }
        }
    }
}

struct RoomCharacter: View {
    let room: MochiRoom?
    let lens: RoomProjection
    let moment: MochiRoomMoment
    let yaw: Float

    var body: some View {
        let pose = room?.figure.frame ?? moment.activity.pose(time: 0, still: true) ?? MochiFrame.view(yaw)
        let feet = room?.position ?? moment.activity.anchor
        let frame = lens.frame(for: pose, feet: feet)
        let skip = room?.skip
        let lift = (skip?.lift ?? 0) * frame.height + (room?.lift ?? 0) * lens.side
        let chair = pose == .esports
        let shade = moment.light == .night ? -0.14 : moment.light == .sunset ? -0.04 : 0
        ZStack {
            if pose != .sleep {
                Ellipse()
                    .fill(.black.opacity(0.32 * max(0, 1 - lift / (frame.height * 0.23))))
                    .frame(width: frame.height * (chair ? 0.44 : 0.38) + lift * 0.27, height: frame.height * 0.052)
                    .blur(radius: frame.height * 0.021 + lift * 0.12)
                    .position(x: frame.midX, y: frame.maxY - frame.height * 0.031)
            }
            ZStack {
                if let skip, !skip.inFront { SkippingRope(cycle: skip) }
                MochiPicture(frame: pose, expression: room?.figure.expression)
                    .brightness(shade)
                    .shadow(color: .black.opacity(0.24), radius: 0.026 * frame.height, y: 0.016 * frame.height)
                if let skip, skip.inFront { SkippingRope(cycle: skip) }
            }
            .frame(width: frame.width, height: frame.height)
            .reservesHorizontalDrag(when: room?.activity == .mat && room?.walking == false)
            .position(x: frame.midX, y: frame.midY - lift)
        }
        .frame(width: lens.size.width, height: lens.size.height)
        .mask {
            if let visible = RoomDepth.shared?.visibility(at: feet.y) {
                Image(decorative: visible, scale: 1)
                    .resizable()
                    .frame(width: lens.background.width, height: lens.background.height)
                    .frame(width: lens.size.width, height: lens.size.height)
            } else {
                Color.white
            }
        }
    }
}

private struct RoomActions: ViewModifier {
    let room: MochiRoom?

    func body(content: Content) -> some View {
        if let room {
            content
                .accessibilityHint(room.activity == .game ? "轻点墨驰回到垫上，或轻点其他家具" : "轻点墨驰或选择房内活动")
                .accessibilityAction { room.touchResident(accessible: true) }
                .accessibilityActions {
                    ForEach(RoomActivity.allCases, id: \.self) { action in
                        if room.activity != action {
                            Button(action.rawValue) { room.choose(action) }
                        }
                    }
                    if room.activity == .mat && !room.walking {
                        Button("向左转") { room.figure.rotate(to: room.figure.yaw - MochiFrame.interval) }
                        Button("向右转") { room.figure.rotate(to: room.figure.yaw + MochiFrame.interval) }
                        Button("回到正面") { room.figure.rotate(to: 0) }
                        if room.figure.canGreet {
                            Button(room.figure.greetingNow ? "停止问候" : "打招呼") {
                                room.touchResident(accessible: true)
                            }
                        }
                    }
                }
        } else {
            content
        }
    }
}
