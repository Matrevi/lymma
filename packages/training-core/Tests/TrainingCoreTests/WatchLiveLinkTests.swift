import Foundation
import Testing
@testable import TrainingCore

@Test func motionSampleCodecAndLSC1ChunkRoundtripMatchesWireSpec() throws {
    let sessionID = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
    let samples = (0..<8).map { i in
        WatchMotionSample(
            t: Double(i) / 15.0,
            attitude: WatchQuat(x: 0.1, y: -0.2, z: 0.05, w: 0.97),
            rotationRate: WatchVec3(0.5, -1.2, 0.3),
            userAcceleration: WatchVec3(0.02, 0.15, -0.08),
            gravity: WatchVec3(0.0, 0.0, -1.0)
        )
    }

    let raw = WatchMotionSampleCodec.encode(samples)
    #expect(raw.count == 8 * 60)
    let rawDecoded = WatchMotionSampleCodec.decode(raw)
    #expect(rawDecoded.count == 8)
    #expect(abs(rawDecoded[3].t - 3.0 / 15.0) < 1e-9)
    #expect(abs(rawDecoded[3].userAcceleration.y - 0.15) < 1e-5)

    #if os(iOS) || os(macOS) || os(watchOS) || os(tvOS) || os(visionOS)
    let chunkData = try #require(WatchLiveLink.encodeChunk(
        session: sessionID,
        seq: 7,
        firstIndex: 56,
        samples: samples
    ))
    // 魔数必须为 "LSC1" (4C 53 43 31)
    #expect(Array(chunkData.prefix(4)) == [0x4C, 0x53, 0x43, 0x31])
    let decoded = try #require(WatchLiveLink.decodeChunk(chunkData))
    #expect(decoded.session == sessionID)
    #expect(decoded.seq == 7)
    #expect(decoded.firstIndex == 56)
    #expect(decoded.samples.count == 8)
    #expect(abs(decoded.samples[7].t - 7.0 / 15.0) < 1e-9)

    // 破坏魔数或截断应安全返回 nil
    var badMagic = chunkData
    badMagic[3] = 0x32 // LSC2
    #expect(WatchLiveLink.decodeChunk(badMagic) == nil)
    #expect(WatchLiveLink.decodeChunk(Data(chunkData.prefix(20))) == nil)
    #endif
}

@Test func dictionaryEventsCommandsRunTargetAndLivePacketRoundtrip() throws {
    let sessionID = try #require(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
    let startDate = Date(timeIntervalSince1970: 1_797_588_000)

    // 1. lsStart
    let startEvent = WatchLiveLink.Event.start(WatchLiveLink.Start(
        id: sessionID,
        kind: .motion,
        title: "力量训练",
        startDate: startDate,
        sampleRate: 15,
        crownTowardHand: true
    ))
    let startDict = WatchLiveLink.message(startEvent)
    #expect(startDict["kind"] as? String == "lsStart")
    #expect(startDict["v"] as? Int == 1)
    #expect(WatchLiveLink.parse(startDict) == startEvent)

    // 2. lsStat
    let stats = WatchLiveLink.Stats(
        elapsed: 42.5,
        heartRate: 118,
        steps: 12,
        distance: 0,
        cadence: 0,
        energy: 6.2,
        reps: 7,
        sets: 2,
        inSet: true
    )
    let statDict = WatchLiveLink.message(.stats(sessionID, stats))
    #expect(WatchLiveLink.parse(statDict) == .stats(sessionID, stats))

    // 3. lsRoute
    let routePoints = [
        WatchRoutePoint(t: 0, lat: 31.2196, lon: 121.5447, alt: 6.0, hAcc: 5.6, speed: 2.9, course: 90),
        WatchRoutePoint(t: 1, lat: 31.2197, lon: 121.5448, alt: 6.1, hAcc: 4.3, speed: 3.0, course: 90),
    ]
    let routeDict = WatchLiveLink.message(.route(sessionID, routePoints))
    #expect(WatchLiveLink.parse(routeDict) == .route(sessionID, routePoints))

    // 4. lsEnd + 旧数据缺 kind/captureRate 兼容
    let legacyMetaJSON = Data("""
    {
      "id": "11111111-2222-4333-8444-555555555555",
      "startDate": "2026-12-18T10:00:00Z",
      "endDate": "2026-12-18T10:00:47Z",
      "sampleRate": 15,
      "sampleCount": 706,
      "activityName": "力量训练",
      "steps": 12,
      "distanceMeters": 0,
      "activeEnergyKcal": 18.5,
      "liveRepCount": 12,
      "crownTowardHand": true,
      "isHighRate": true,
      "isDemo": false
    }
    """.utf8)
    let parsedEnd = WatchLiveLink.parse(["kind": "lsEnd", "v": 1, "meta": legacyMetaJSON])
    if case .end(let meta) = parsedEnd {
        #expect(meta.id == sessionID)
        #expect(meta.resolvedKind == .motion)
        #expect(meta.captureRate == nil)
        #expect(meta.liveRepCount == 12)
    } else {
        Issue.record("预期成功解析缺可选字段的 lsEnd")
    }

    // 5. 未知协议版本应拒绝
    var futureStart = startDict
    futureStart["v"] = 99
    #expect(WatchLiveLink.parse(futureStart) == nil)

    // 6. lsCmd / lsStatus / lsRunTarget
    let cmdDict = WatchLiveLink.message(.pause)
    #expect(WatchLiveLink.parseCommand(cmdDict) == .pause)

    let status = WatchLiveLink.WatchStatus(
        ok: true,
        state: .paused,
        session: sessionID,
        kind: .motion,
        title: "力量训练",
        elapsed: 42.5
    )
    #expect(WatchLiveLink.WatchStatus(message: status.message) == status)

    let targetCtx = WatchLiveLink.runTargetContext(meters: 5000)
    #expect(WatchLiveLink.parseRunTarget(targetCtx) == 5000)
    #expect(WatchLiveLink.parseRunTarget(WatchLiveLink.runTargetContext(meters: 0)) == 0)
    #expect(WatchLiveLink.parseRunTarget(WatchLiveLink.runTargetContext(meters: 200_000)) == 0)
    #expect(WatchLiveLink.parseRunTarget(["other": 1]) == nil)

    // 7. 旧版可选 live 调试摘要包
    let packet = WatchLivePacket(
        mode: "workout",
        t: 12.0,
        rate: 200,
        attitude: WatchAttitudeAngles(roll: 0, pitch: -7.5, yaw: 0),
        gyro: WatchVec3(-0.2, 96.7, -0.1),
        acc: WatchVec3(0.01, 0.02, 0.03),
        gravity: WatchVec3(-0.13, 0, -0.99),
        elevation: 7.5,
        wristRoll: 12.0,
        velocity: 0.65,
        reps: 4,
        sets: 1,
        inSet: true,
        lastPeakAccel: 1.9,
        steps: 12,
        distance: 0,
        heartRate: 118
    )
    #expect(WatchLivePacket(message: packet.message) == packet)
}

@Test func routeAnalyzerDeduplicatesFiltersGlitchesAndComputesSplits() {
    // 构造向北直线匀速跑步约 1.2 km（每秒 3.0 m，约 400 s），穿插重复时间戳、低精度点及跳点
    let metersPerDegLat = 111_320.0
    var points: [WatchRoutePoint] = []
    for sec in 0...400 {
        let lat = 31.20 + Double(sec) * 3.0 / metersPerDegLat
        points.append(WatchRoutePoint(
            t: Double(sec),
            lat: lat,
            lon: 121.50,
            alt: 10.0 + (sec > 200 ? 6.0 : 0.0),
            hAcc: 5.0,
            speed: 3.0,
            course: 0
        ))
    }
    // 插入重复时间戳（精度较差，去重后应丢弃）与低精度噪声点（hAcc=45m > 30m）及 GPS 跳点
    points.append(WatchRoutePoint(t: 50, lat: 31.20, lon: 121.50, alt: 10, hAcc: 18, speed: 3.0, course: 0))
    points.append(WatchRoutePoint(t: 50.5, lat: 31.25, lon: 121.50, alt: 10, hAcc: 45, speed: 3.0, course: 0))
    points.append(WatchRoutePoint(t: 100.5, lat: 31.30, lon: 121.50, alt: 10, hAcc: 5, speed: 3.0, course: 0))

    let summary = WatchRouteAnalyzer.summarize(points)
    #expect(summary.distance > 1150 && summary.distance < 1260)
    #expect(summary.splits.count == 2)
    #expect(summary.splits[0].meters == 1000)
    #expect(summary.elevationGain >= 5.0)
    #expect(WatchRouteAnalyzer.formatPace(320) == "5'20\"")
    #expect(WatchRouteAnalyzer.formatPace(0) == "--'--\"")
}

@Test func sessionAnalyzerDetectsSetsRepsAndWristBridgeProducesValidSample() {
    // 合成 15 Hz 周期性竖直推举运动：前 3 s 静止，随后 12 s 做 6 次周期 2 s 动作，再静止 3 s
    let fs = 15.0
    let totalSeconds = 18.0
    let count = Int(totalSeconds * fs)
    var samples: [WatchMotionSample] = []
    samples.reserveCapacity(count)

    for i in 0..<count {
        let t = Double(i) / fs
        let inSet = t >= 3.0 && t <= 15.0
        let omega = 2.0 * Double.pi / 2.0
        let azG = inSet ? 0.45 * sin(omega * (t - 3.0)) : 0.0
        let gx = inSet ? 1.2 * cos(omega * (t - 3.0)) : 0.0
        samples.append(WatchMotionSample(
            t: t,
            attitude: .identity,
            rotationRate: WatchVec3(gx, 0, 0),
            userAcceleration: WatchVec3(0, 0, azG),
            gravity: WatchVec3(0, 0, -1)
        ))
    }

    let meta = WatchSessionMeta(
        startDate: Date(timeIntervalSince1970: 1_797_588_000),
        endDate: Date(timeIntervalSince1970: 1_797_588_018),
        sampleRate: fs,
        sampleCount: samples.count,
        activityName: "力量训练",
        kind: .motion
    )
    let report = WatchSessionAnalyzer.analyze(samples: samples, meta: meta)
    #expect(report.sets.count == 1)
    #expect(report.totalReps >= 5 && report.totalReps <= 7)
    #expect(report.sets.first?.reps.first?.trajectory.count == 80)

    // 验证手腕姿态到 DumbbellRepEngine WristPoseSample 的转换与 ±180° 环绕处理
    let baseline = WatchWristPose(elevation: 0, roll: 170, heading: 0)
    let current = WatchWristPose(elevation: 25, roll: -165, heading: 0)
    let wristSample = WatchWristKinematics.makeWristMotionSample(
        side: .right,
        baseline: baseline,
        current: current,
        concentricVelocityMPS: 0.58
    )
    #expect(wristSample.side == .right)
    #expect(abs((wristSample.flexionDegrees ?? 0) - 25.0) < 1e-6)
    #expect(abs((wristSample.twistDegrees ?? 0) - 25.0) < 1e-6)
    #expect(wristSample.concentricVelocityMPS == 0.58)
}

@Test func sessionMetaDecodesOptionalActiveDurationAndSetCount() throws {
    let legacy = Data(#"""
    {"id":"11111111-2222-4333-8444-555555555555","startDate":"2026-12-19T08:00:00Z",
     "endDate":"2026-12-19T08:30:00Z","sampleRate":15,"sampleCount":10,"activityName":"力量训练",
     "steps":0,"distanceMeters":0,"activeEnergyKcal":0,"liveRepCount":24,"crownTowardHand":true,
     "isHighRate":false,"isDemo":false,"kind":"motion"}
    """#.utf8)
    let old = try JSONDecoder.watchLiveLink.decode(WatchSessionMeta.self, from: legacy)
    #expect(old.activeDuration == nil && old.setCount == nil)
    #expect(old.trainingDuration == 1800)

    var current = old
    current.activeDuration = 1500
    current.setCount = 3
    let roundTrip = try JSONDecoder.watchLiveLink.decode(
        WatchSessionMeta.self, from: JSONEncoder.watchLiveLink.encode(current))
    #expect(roundTrip.activeDuration == 1500 && roundTrip.setCount == 3)
    #expect(roundTrip.trainingDuration == 1500)

    // 有效时长异常时不超过开始到结束的跨度，非法值回退到跨度。
    current.activeDuration = 4000
    #expect(current.trainingDuration == 1800)
    current.activeDuration = -1
    #expect(current.trainingDuration == 1800)
}
