import Foundation
import MotionKit
import Testing
import TrainingCore

private let id = UUID(uuidString: "01020304-0506-0708-090A-0B0C0D0E0F10")!
private let date = Date(timeIntervalSince1970: 1_700_000_000)

@Test func watchMotionChunkDecodesOnPhone() throws {
    let frames = [0.0, 0.125].map {
        MotionSample(t: $0, attitude: .identity, rotationRate: Vec3(1, -2, 3),
                     userAcceleration: Vec3(0.5, 0.25, -0.125), gravity: Vec3(0, 0, -1))
    }
    let wire = try #require(LiveLink.encodeChunk(session: id, seq: 258, firstIndex: 65_537, samples: frames))
    let result = try #require(WatchLiveLink.decodeChunk(wire))
    #expect(result.session == id)
    #expect(result.seq == 258 && result.firstIndex == 65_537)
    #expect(result.samples.map(\.t) == frames.map(\.t))
    let frame = try #require(result.samples.last)
    #expect(frame.attitude == .identity)
    #expect(frame.rotationRate == WatchVec3(1, -2, 3))
    #expect(frame.userAcceleration == WatchVec3(0.5, 0.25, -0.125))
    #expect(frame.gravity == WatchVec3(0, 0, -1))
    #expect(WatchLiveLink.decodeChunk(Data(wire.prefix(28))) == nil)
}

@Test func watchRouteAndMetadataDecodeOnPhone() throws {
    let start = LiveLink.Start(id: id, kind: .route, title: "跑步", startDate: date, sampleRate: 0, crownTowardHand: false)
    var stats = LiveLink.Stats()
    stats.elapsed = 8.5
    stats.steps = 12
    stats.distance = 17.25
    let point = RoutePoint(t: 8, lat: 0.001, lon: 0, alt: 3, hAcc: 4, speed: 2, course: 0)
    let meta = SessionMeta(id: id, startDate: date, endDate: date.addingTimeInterval(9), sampleRate: 0,
                           sampleCount: 1, activityName: "跑步", steps: 12, distanceMeters: 17.25, kind: .route)
    guard case let .start(s) = WatchLiveLink.parse(LiveLink.message(.start(start))),
          case let .stats(statsID, metrics) = WatchLiveLink.parse(LiveLink.message(.stats(id, stats))),
          case let .route(routeID, points) = WatchLiveLink.parse(LiveLink.message(.route(id, [point]))),
          case let .end(end) = WatchLiveLink.parse(LiveLink.message(.end(meta))) else {
        Issue.record("手表会话事件未能解码")
        return
    }
    #expect([s.id, statsID, routeID, end.id].allSatisfy { $0 == id })
    #expect(s.startDate == date && s.kind == .route && !s.crownTowardHand)
    #expect(metrics.steps == 12 && metrics.distance == 17.25 && metrics.elapsed == 8.5)
    #expect(points.count == 1 && points.first?.lat == point.lat)
    #expect(end.startDate == date && end.endDate == meta.endDate)
    #expect(end.distanceMeters == meta.distanceMeters && end.resolvedKind == .route)
}

@Test func phoneControlsRoundTripWithWatch() throws {
    #expect(LiveLink.version == WatchLiveLink.version)
    #expect(LiveLink.streamRate == WatchLiveLink.streamRate)
    #expect(LiveLink.fileRate == WatchLiveLink.fileRate)
    for command in WatchLiveLink.Command.allCases {
        let received = LiveLink.parseCommand(WatchLiveLink.message(command))
        #expect(received?.rawValue == command.rawValue)
    }
    for meters in [0.0, 5_000, 100_000] {
        #expect(LiveLink.parseRunTarget(WatchLiveLink.runTargetContext(meters: meters)) == meters)
    }
    let status = LiveLink.WatchStatus(ok: true, state: .paused, session: id, kind: .motion, elapsed: 5)
    let reply = try #require(WatchLiveLink.WatchStatus(message: status.message))
    #expect(reply.ok && reply.state == .paused && reply.session == id && reply.elapsed == 5)
}

@Test func phoneEndTargetsConfirmedWatchSession() throws {
    let wire = WatchLiveLink.message(.end, session: id)
    #expect(wire["cmd"] as? String == "end")
    #expect(wire["id"] as? String == id.uuidString)
    let received = try #require(LiveLink.parseCommandRequest(wire))
    #expect(received.command == .end && received.session == id)
    let legacy = try #require(LiveLink.parseCommandRequest(WatchLiveLink.message(.end)))
    #expect(legacy.command == .end && legacy.session == nil)
    #expect(WatchLiveLink.message(.status, session: id)["id"] == nil)
    var malformed = WatchLiveLink.message(.end)
    malformed["id"] = "invalid"
    #expect(LiveLink.parseCommand(malformed) == nil)
    malformed["id"] = 5
    #expect(LiveLink.parseCommand(malformed) == nil)
}
