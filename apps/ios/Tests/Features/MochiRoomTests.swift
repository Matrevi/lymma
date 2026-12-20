import Testing
import SwiftUI
@testable import LymmaPhone

@Test func roomUsesLocalTimeOnlyWhenThereIsNoSceneInput() {
    let expected: [RoomActivity] = [
        .sleep, .sleep, .sleep, .sleep, .sleep, .sleep, .sleep, .stretch,
        .mat, .mat, .mat, .mat, .game, .game, .mat, .mat,
        .mat, .weights, .weights, .window, .window, .game, .sleep, .sleep
    ]
    let override = MochiRoomMoment(light: .night, activity: .weights)
    let midnight = Date(timeIntervalSince1970: 0)
    for (hour, activity) in expected.enumerated() {
        let date = midnight.addingTimeInterval(Double(hour * 3600))
        #expect(MochiRoomMoment.local(at: date, timeZone: .gmt).activity == activity)
        #expect(MochiRoomMoment.current(at: date, input: override) == override)
    }
    #expect(override.sky.progress == nil)
}

@Test func roomFramingAndHitRegionsShareTheSameCamera() {
    for size in [CGSize(width: 358, height: 330), CGSize(width: 398, height: 459),
                 CGSize(width: 408, height: 406), CGSize(width: 358, height: 383)] {
        let lens = RoomProjection(size: size)
        #expect((0.39...0.43).contains(lens.standing / size.height))
        #expect(lens.background.contains(CGRect(origin: .zero, size: size)))
        for (x, y, target) in [(0.25, 0.23, RoomActivity.window), (0.3, 0.45, .sleep),
                               (0.16, 0.68, .game), (0.76, 0.50, .weights), (0.51, 0.81, .mat),
                               (0.75, 0.75, .skip), (0.85, 0.71, .skip), (0.84, 0.61, .weights),
                               (0.20, 0.61, .game), (0.12, 0.48, .sleep)] {
            let location = lens.point(CGPoint(x: x, y: y))
            #expect(lens.furniture(at: location) == target, "房间坐标 (\(x), \(y)) 应命中 \(target)")
        }
        for activity in RoomActivity.allCases {
            let pose = activity.pose(time: 0, still: true) ?? .front
            let frame = lens.frame(for: pose, feet: activity.anchor)
            #expect(CGRect(origin: .zero, size: size).contains(frame))
        }
    }
}

@MainActor @Test func roomKeepsFurnitureAndOneImageResident() throws {
    for name in RoomLight.allCases.map(\.rawValue) {
        let url = try #require(Bundle.main.url(forResource: "lymma-mochi-room-" + name, withExtension: "jpg"))
        #expect(UIImage(contentsOfFile: url.path)?.size == CGSize(width: 1536, height: 1536))
    }
    #expect(Bundle.main.url(forResource: "lymma-mochi-room-arcade", withExtension: "jpg") == nil)
    #expect(Bundle.main.url(forResource: "lymma-mochi-room", withExtension: "usdz") == nil)
    let room = try MochiRoom(moment: .init(light: .night, activity: .sleep))
    room.start(yaw: 0, reduced: true, voiceOver: true)
    #expect(room.figure.frame == .sleep)
    room.choose(.weights)
    #expect(room.figure.frame == .lower)
    room.choose(.game)
    #expect(room.figure.frame == .esports && room.label == "坐在电脑前")
    room.choose(.skip)
    #expect(room.figure.frame == .skip)
    #expect(room.skip?.lift == 0)
    room.choose(.mat)
    #expect(!room.figure.greetingNow)
    room.hide()
    #expect(!room.figure.ready && room.figure.frame == .front)
}

@MainActor @Test func onlyADragStartingOnTheStandingPonyTurnsIt() throws {
    let lens = RoomProjection(size: CGSize(width: 358, height: 383))
    let room = try MochiRoom(moment: .init(light: .day, activity: .mat))
    room.start(yaw: 0, reduced: false, voiceOver: true)
    defer { room.hide() }
    let backdrop = lens.background
    let feet = room.position
    let outside = lens.point(CGPoint(x: 0.86, y: 0.55))
    let center = lens.point(CGPoint(x: 0.5, y: 0.55))
    #expect(!room.canTurn(from: outside, through: lens))
    #expect(room.canTurn(from: center, through: lens))
    room.figure.rotate(to: .pi / 2)
    room.update(dt: 0.05)
    #expect(room.figure.frame == .right)
    #expect(lens.background == backdrop && room.position == feet)
    room.choose(.weights)
    #expect(!room.canTurn(from: center, through: lens))
}

@Test func skippingClearsTheCableAtTheTopOfTheJump() {
    let down = RopeCycle(time: 0)
    let up = RopeCycle(time: RopeCycle.period / 2)
    #expect(down.lift == 0 && !down.airborne && down.arc < -0.64)
    #expect(up.lift > 0.08 && up.airborne && up.arc > 0.38)
    #expect(RopeCycle(time: 0.1).inFront != RopeCycle(time: RopeCycle.period - 0.1).inFront)
    #expect(abs(RopeCycle(time: RopeCycle.period).lift) < 0.0001)
}

@MainActor @Test func cancellingRoomSpeechCannotResumeAnOldRequest() async throws {
    let voice = MochiSpeech()
    voice.prepare()
    voice.cancelPreparation()
    voice.cancelPreparation()
    #expect(!voice.preparing)
    try await Task.sleep(for: .milliseconds(120))
    #expect(!voice.preparing)
    #expect(voice.opening() == 0)
}

@MainActor @Test func roomKeepsOnlyTheMostRecentDestination() async throws {
    let lens = RoomProjection(size: CGSize(width: 358, height: 383))
    let room = try MochiRoom(moment: .init(light: .night, activity: .sleep))
    defer { room.hide() }
    room.start(yaw: 0, reduced: false, voiceOver: true)
    func tap(_ u: Double, _ v: Double) {
        room.tap(lens.point(CGPoint(x: u, y: v)), through: lens)
    }

    tap(0.46, 0.10)
    #expect(!room.walking && room.activity == .sleep)
    tap(0.76, 0.50)
    room.update(dt: 0.1)
    #expect(room.walking && room.activity == .weights)
    let midStep = room.position
    tap(0.16, 0.68)
    #expect(room.position == midStep)
    for _ in 0..<30 { room.update(dt: 0.1) }
    #expect(!room.walking && room.activity == .game)
    #expect(room.position == RoomActivity.game.anchor)
    #expect(room.figure.frame == .esports)

    room.tap(lens.point(CGPoint(x: 0.29, y: 0.74)), through: lens)
    #expect(room.walking && room.activity == .mat)
    room.choose(.skip)
    room.choose(.mat)
    room.preferences(reduced: true, voiceOver: true)
    #expect(!room.walking && room.position == RoomActivity.mat.anchor)
    #expect(room.figure.frame == .front)
    #expect(!room.figure.greetingNow)
}

@MainActor @Test func walkingAwayShrinksTheFigureAndTheDeskOccludesTheFarSide() throws {
    let lens = RoomProjection(size: CGSize(width: 400, height: 410))
    let depth = try #require(RoomDepth.shared)
    let screen = CGPoint(x: 0.2, y: 0.61)
    #expect(depth.occludes(screen, at: RoomActivity.sleep.anchor.y))
    #expect(!depth.occludes(screen, at: RoomActivity.game.anchor.y))
    #expect(!depth.occludes(CGPoint(x: 0.20, y: 0.83), at: 0.68))
    let room = try MochiRoom(moment: .init(light: .day, activity: .mat))
    room.start(yaw: 0, reduced: false, voiceOver: true)
    defer { room.hide() }
    func height() -> CGFloat { lens.frame(for: .front, feet: room.position).height }
    let near = height()
    room.choose(.sleep)
    var previous = near
    for _ in 0..<150 {
        room.update(dt: 1 / 60)
        #expect(height() <= previous + 0.01)
        previous = height()
    }
    #expect(!room.walking && room.figure.frame == .sleep)
    #expect(height() < near * 0.82)
    room.choose(.mat)
    for _ in 0..<150 {
        room.update(dt: 1 / 60)
        #expect(height() >= previous - 0.01)
        previous = height()
    }
    #expect(!room.walking && abs(height() - near) < 0.01)
    room.choose(.game)
    for _ in 0..<120 { room.update(dt: 1 / 60) }
    let chair = lens.frame(for: room.figure.frame, feet: room.position)
    #expect(room.figure.frame == .esports)
    #expect(!chair.insetBy(dx: chair.width * 0.04, dy: 0).contains(lens.point(screen)))
    room.tap(lens.point(CGPoint(x: 0.75, y: 0.75)), through: lens)
    #expect(room.walking && room.activity == .skip)
}

@MainActor @Test func roomDepthFrames() throws {
    let lens = RoomProjection(size: CGSize(width: 360, height: 360))
    let moment = MochiRoomMoment(light: .day, activity: .mat)
    let room = try MochiRoom(moment: moment)
    room.start(yaw: 0, reduced: false, voiceOver: true)
    defer { room.hide() }
    let background = try #require(moment.backdrop)
    func snapshot(_ name: String) throws {
        let view = RoomCharacter(room: room, lens: lens, moment: moment, yaw: 0)
            .background {
                Image(uiImage: background).resizable()
                    .frame(width: lens.background.width, height: lens.background.height)
            }
            .clipped()
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let data = try #require(renderer.uiImage?.pngData())
        Attachment.record(data, named: "Lymma-depth-" + name + ".png")
    }
    try snapshot("mat")
    room.choose(.sleep)
    for i in 1...25 {
        room.update(dt: 0.08)
        if [5, 9, 10, 12, 25].contains(i) { try snapshot("bed-\(i)") }
    }
    room.choose(.game)
    for i in 1...30 {
        room.update(dt: 0.08)
        if [4, 6, 10, 14, 18, 30].contains(i) { try snapshot("desk-\(i)") }
    }
}

@MainActor @Test func speechTimeoutCoversVoiceLookupAndDropsLateBuffers() async throws {
    let (events, input) = AsyncStream<MochiSpeech.Receiver>.makeStream()
    let voice = MochiSpeech(timeout: .milliseconds(20)) { _, receive in
        input.yield(receive)
        try? await Task.sleep(for: .seconds(2))
        return true
    }
    voice.prepare()
    try #require(voice.preparing)
    var iterator = events.makeAsyncIterator()
    let old = try #require(await iterator.next())
    try await Task.sleep(for: .milliseconds(100))
    #expect(!voice.preparing)
    voice.prepare()
    old([], 22_050)
    #expect(voice.preparing)
    voice.cancelPreparation()
    #expect(!voice.preparing && voice.opening() == 0)
    input.finish()
}

@Test func everyApproachUsesAlternatingFeet() {
    // 沿八个方向向垫心走，在直线段排除收步站姿。
    let destination = RoomActivity.mat.anchor
    for direction in 0..<8 {
        let angle = Double(direction) * .pi / 4
        let start = CGPoint(x: destination.x - 0.14 * sin(angle),
                            y: destination.y - 0.07 * cos(angle))
        let path = RoomWalk(from: start, lift: 0, to: .mat)
        let samples = (1...90).map { path.sample(time: path.duration * Double($0) / 100).pose }
        let walking = samples.filter { !MochiFrame.directions.contains($0) }
        let gait = MochiFrame.gait[direction]
        #expect(Set(walking) == [gait.step, gait.stride], "方向 \(direction) 缺少对侧迈步")
        #expect(walking.count > samples.count / 2)
    }
}

@Test func bothLegsMoveOnTheWayToBedAndBack() {
    for (from, to) in [(RoomActivity.mat, RoomActivity.sleep), (.sleep, .mat),
                       (.mat, .window), (.window, .mat), (.mat, .game), (.game, .mat)] {
        let walk = RoomWalk(from: from.anchor, lift: from.bedHeight, to: to)
        let samples = (1..<80).map { walk.sample(time: walk.duration * Double($0) / 80) }
        #expect(samples.filter { !MochiFrame.directions.contains($0.pose) }.count > 40)
        #expect(walk.sample(time: 0).ground == from.anchor)
        #expect(walk.sample(time: walk.duration).ground == to.anchor)
    }
}

@MainActor @Test func redirectionKeepsThePlantedFootAndMotionPhase() throws {
    let route = RoomWalk(from: RoomActivity.mat.anchor, lift: 0, to: .sleep)
    let step = route.sample(time: route.duration * 0.36)
    let changed = RoomWalk(from: step.ground, lift: step.lift, to: .game, phase: step.phase)
    let resume = changed.sample(time: 0)
    #expect(resume.phase == step.phase)
    #expect(resume.ground == step.ground)
    #expect(abs(resume.lift - step.lift) < 0.00001)
    let fallback = UIImage()
    for frames in MochiFrame.gait {
        for pose in [frames.step, frames.stride] {
            #expect(pose.picture { $0 == frames.facing ? fallback : nil } === fallback)
        }
    }
    let room = try MochiRoom(moment: .init(light: .day, activity: .mat))
    room.start(yaw: 0, reduced: false, voiceOver: true)
    defer { room.hide() }
    let start = room.position
    room.choose(.weights)
    #expect(!room.walking && room.figure.frame == .lower)
    #expect(room.position == start)
}
