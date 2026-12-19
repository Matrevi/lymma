import Foundation
import Testing
import TrainingCore

private let cardioSessionID = UUID(uuidString: "A1B2C3D4-E5F6-4789-8ABC-DEF012345678")!

private func makeMotionSample(
    monotonicMs: Int64,
    rx: Float = 0,
    ry: Float = 0,
    rz: Float = 0,
    ax: Float = 0,
    ay: Float = 0,
    az: Float = 0,
    gx: Float = 0,
    gy: Float = -1.0,
    gz: Float = 0
) -> WristMotionSample {
    WristMotionSample(
        monotonicMs: monotonicMs,
        qx: 0, qy: 0, qz: 0, qw: 1,
        rx: rx, ry: ry, rz: rz,
        ax: ax, ay: ay, az: az,
        gx: gx, gy: gy, gz: gz
    )
}

@Test func workoutActivityKindMetadataAndBackwardCompatibleContextSnapshot() throws {
    #expect(WorkoutActivityKind.strength.displayName == "力量训练")
    #expect(WorkoutActivityKind.walking.displayName == "步行")
    #expect(WorkoutActivityKind.running.displayName == "跑步")

    #expect(!WorkoutActivityKind.strength.isCardio)
    #expect(WorkoutActivityKind.walking.isCardio)
    #expect(WorkoutActivityKind.running.isCardio)

    #expect(WorkoutActivityKind.strength.activityIdentifier == "traditionalStrengthTraining")
    #expect(WorkoutActivityKind.walking.activityIdentifier == "walking")
    #expect(WorkoutActivityKind.running.activityIdentifier == "running")

    #expect(ConnectivityKeys.eventUserInfoKey == "lymmaEvent")
    #expect(ConnectivityKeys.controlMessageKey == "lymmaControl")
    #expect(ConnectivityKeys.contextMirrorKey == "lymmaContext")
    #expect(ConnectivityKeys.segmentUserInfoKey == "lymmaSegment")
    #expect(ConnectivityKeys.fileKindKey == "kind")
    #expect(ConnectivityKeys.fileSessionIDKey == "sessionID")
    #expect(ConnectivityKeys.routeFileKind == "lwr1")
    #expect(ConnectivityKeys.mtraceFileKind == "mtrace")

    // 旧版 v1 WatchContextSnapshot JSON（不含 Wave 2A 可选扩展字段）必须无缝向后兼容解码
    let legacyJSON = """
    {
      "elapsedMs": 120000,
      "isPaused": false,
      "phaseRaw": "running",
      "requestedTelemetryHz": 50,
      "schema": 1,
      "sessionID": "\(cardioSessionID.uuidString)",
      "updatedAtUTC": "2026-12-18T08:00:00Z",
      "wearSide": "left"
    }
    """
    let legacyDecoded = try WatchContextSnapshot.decode(Data(legacyJSON.utf8))
    #expect(legacyDecoded.sessionID == cardioSessionID)
    #expect(legacyDecoded.activityKind == nil)
    #expect(legacyDecoded.distanceMeters == nil)
    #expect(legacyDecoded.paceSecondsPerKm == nil)
    #expect(legacyDecoded.candidateReps == nil)
    #expect(legacyDecoded.candidatePendingReview == nil)

    // 携带新增字段的快照往返一致
    let now = try Date.ISO8601FormatStyle(timeZone: .gmt).parse("2026-12-18T08:15:00Z")
    let extended = WatchContextSnapshot(
        sessionID: cardioSessionID,
        phaseRaw: "running",
        elapsedMs: 300_000,
        isPaused: false,
        heartRateBPM: 148,
        activeKcal: 92,
        wearSide: .left,
        updatedAtUTC: now,
        activityKind: .running,
        distanceMeters: 1000,
        paceSecondsPerKm: 300,
        candidateReps: nil,
        candidatePendingReview: nil
    )
    let extendedDecoded = try WatchContextSnapshot.decode(try extended.encoded())
    #expect(extendedDecoded == extended)
}

@Test func cardioMetricsPaceCalculationAndFormatting() {
    // 零距离、负值、暂停、质量无效、非有限、越界均返回 nil
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 0, activeSeconds: 60, isPaused: false, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: -10, activeSeconds: 60, isPaused: false, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 0, isPaused: false, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 300, isPaused: true, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 300, isPaused: false, qualityValid: false) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: .nan, activeSeconds: 300, isPaused: false, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: .infinity, isPaused: false, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 59, isPaused: false, qualityValid: true) == nil)
    #expect(CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 3601, isPaused: false, qualityValid: true) == nil)

    // 有效边界与标准配速
    let pace500 = CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 300, isPaused: false, qualityValid: true)
    #expect(pace500 != nil)
    #expect(abs((pace500 ?? 0) - 300.0) < 0.0001)

    let pace535 = CardioMetrics.paceSecondsPerKm(distanceMeters: 2000, activeSeconds: 670, isPaused: false, qualityValid: true)
    #expect(abs((pace535 ?? 0) - 335.0) < 0.0001)

    let fastBound = CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 60, isPaused: false, qualityValid: true)
    #expect(fastBound == 60.0)
    let slowBound = CardioMetrics.paceSecondsPerKm(distanceMeters: 1000, activeSeconds: 3600, isPaused: false, qualityValid: true)
    #expect(slowBound == 3600.0)

    let metrics = CardioMetrics(
        distanceMeters: 1250.0,
        paceSecondsPerKm: pace535,
        stepCount: 1620,
        cadenceStepsPerMinute: 174.0,
        gpsPointCount: 120,
        isLocationAvailable: true
    )
    #expect(metrics.formattedDistanceKm == "1.25")
    #expect(metrics.formattedPaceMinPerKm == "5'35\"")

    #expect(CardioMetrics.empty.formattedDistanceKm == "—")
    #expect(CardioMetrics.empty.formattedPaceMinPerKm == "—")
}

@Test func routeTrackAnalyzerHaversineFiltersBadAccuracyAndTeleportsAndClearsPaceWhenPaused() {
    // 0.001° 纬度约 111.195 m
    let oneMilliDeg = RouteTrackAnalyzer.haversineMeters(
        lat1: 37.7749, lon1: -122.4194,
        lat2: 37.7759, lon2: -122.4194
    )
    #expect(abs(oneMilliDeg - 111.195) < 0.5)
    #expect(RouteTrackAnalyzer.haversineMeters(lat1: 37.7749, lon1: -122.4194, lat2: 37.7749, lon2: -122.4194) == 0)

    // 构造 30 s 匀速向北奔跑（每秒前进 ~3.333 m，约 5'00"/km），中间注入低精度点与 GPS 漂移跳点
    let metersPerDegLat = 111_194.9266
    let stepDeg = (10.0 / 3.0) / metersPerDegLat
    let baseLat = 37.7749
    let baseLon = -122.4194

    var points: [RouteTrackPoint] = []
    for sec in 0...30 {
        let t = Double(sec)
        if sec == 10 {
            // 低精度点（hAcc > 30 m）应被过滤
            points.append(RouteTrackPoint(
                elapsedSeconds: t,
                latitude: baseLat + 0.05,
                longitude: baseLon,
                altitudeMeters: 12,
                horizontalAccuracyMeters: 45.0,
                speedMetersPerSecond: 3.3
            ))
            continue
        }
        if sec == 15 {
            // 负精度无效点应被过滤
            points.append(RouteTrackPoint(
                elapsedSeconds: t,
                latitude: baseLat + 0.08,
                longitude: baseLon,
                altitudeMeters: 12,
                horizontalAccuracyMeters: -1.0,
                speedMetersPerSecond: -1.0
            ))
            continue
        }
        if sec == 20 {
            // GPS 漂移跳点（1 s 内跳 2.2 km，> 12 m/s）应被跳过且不污染锚点
            points.append(RouteTrackPoint(
                elapsedSeconds: t,
                latitude: baseLat + 0.02,
                longitude: baseLon,
                altitudeMeters: 12,
                horizontalAccuracyMeters: 5.0,
                speedMetersPerSecond: 3.3
            ))
            continue
        }
        points.append(RouteTrackPoint(
            elapsedSeconds: t,
            latitude: baseLat + Double(sec) * stepDeg,
            longitude: baseLon,
            altitudeMeters: 12,
            horizontalAccuracyMeters: 6.0,
            speedMetersPerSecond: 3.33
        ))
    }

    let running = RouteTrackAnalyzer.computeMetrics(
        points: points,
        activeElapsedSeconds: 30.0,
        isPaused: false,
        stepCount: 88,
        cadenceStepsPerMinute: 176.0,
        isLocationAvailable: true
    )
    // 31 个时刻中过滤了 3 个异常点，余 28 个有效点；总距离 30 * 3.3333 = 100.0 m
    #expect(running.gpsPointCount == 28)
    #expect(running.distanceMeters != nil)
    #expect(abs((running.distanceMeters ?? 0) - 100.0) < 0.5)
    #expect(running.paceSecondsPerKm != nil)
    #expect(abs((running.paceSecondsPerKm ?? 0) - 300.0) < 2.0)
    #expect(running.formattedPaceMinPerKm == "5'00\"")
    #expect(running.stepCount == 88)
    #expect(running.cadenceStepsPerMinute == 176.0)

    // 暂停态必须清空实时配速，但保留已累计有效距离
    let paused = RouteTrackAnalyzer.computeMetrics(
        points: points,
        activeElapsedSeconds: 30.0,
        isPaused: true,
        stepCount: 88,
        cadenceStepsPerMinute: 176.0,
        isLocationAvailable: true
    )
    #expect(paused.paceSecondsPerKm == nil)
    #expect(paused.formattedPaceMinPerKm == "—")
    #expect(abs((paused.distanceMeters ?? 0) - 100.0) < 0.5)

    // 全低精度点或空轨迹不得填零
    let poorOnly = RouteTrackAnalyzer.computeMetrics(
        points: [
            RouteTrackPoint(elapsedSeconds: 0, latitude: baseLat, longitude: baseLon, horizontalAccuracyMeters: 55),
            RouteTrackPoint(elapsedSeconds: 5, latitude: baseLat + 0.0001, longitude: baseLon, horizontalAccuracyMeters: 60)
        ],
        activeElapsedSeconds: 5.0,
        isPaused: false,
        stepCount: nil,
        cadenceStepsPerMinute: nil,
        isLocationAvailable: true
    )
    #expect(poorOnly.gpsPointCount == 0)
    #expect(poorOnly.distanceMeters == nil)
    #expect(poorOnly.paceSecondsPerKm == nil)

    // 加速后近期 20 s 移动配速应优先反映近期速度（前 20 s 2 m/s，后 20 s 4 m/s -> 近期约 250 s/km）
    var accelPoints: [RouteTrackPoint] = []
    var currentLat = baseLat
    for sec in 0...40 {
        if sec > 0 {
            let speed = sec <= 20 ? 2.0 : 4.0
            currentLat += speed / metersPerDegLat
        }
        accelPoints.append(RouteTrackPoint(
            elapsedSeconds: Double(sec),
            latitude: currentLat,
            longitude: baseLon,
            horizontalAccuracyMeters: 5.0,
            speedMetersPerSecond: -1.0
        ))
    }
    let accelMetrics = RouteTrackAnalyzer.computeMetrics(
        points: accelPoints,
        activeElapsedSeconds: 40.0,
        isPaused: false,
        stepCount: nil,
        cadenceStepsPerMinute: nil,
        isLocationAvailable: true
    )
    #expect(abs((accelMetrics.paceSecondsPerKm ?? 0) - 250.0) < 2.0)
}

@Test func routeTrackCodecLWR1LZFSERoundTripsCompressesAndRejectsCorruption() throws {
    let points: [RouteTrackPoint] = (0..<200).map { idx in
        RouteTrackPoint(
            elapsedSeconds: Double(idx),
            latitude: 37.7749 + Double(idx) * 0.00003,
            longitude: -122.4194 + Double(idx) * 0.00002,
            altitudeMeters: 15.5 + Double(idx % 5) * 0.25,
            horizontalAccuracyMeters: 5.0,
            speedMetersPerSecond: 3.25
        )
    }

    let wire = try RouteTrackCodec.encode(
        sessionID: cardioSessionID,
        activityKind: .running,
        points: points
    )

    // 校验魔数、长度头与活动码
    let header = [UInt8](wire.prefix(RouteTrackCodec.headerByteCount))
    #expect(Array(header[0..<4]) == [0x4C, 0x57, 0x52, 0x31])
    #expect(header[24] == 2)
    #expect(header[25] == 0 && header[26] == 0 && header[27] == 0)

    // LWR1 + LZFSE 压缩体积应远小于原始 JSON，且小于未压缩二进制
    let jsonSize = try JSONEncoder().encode(points).count
    let rawBinarySize = RouteTrackCodec.headerByteCount + points.count * RouteTrackCodec.pointByteCount
    #expect(wire.count < jsonSize / 4)
    #expect(wire.count < rawBinarySize)

    let decoded = try RouteTrackCodec.decode(wire)
    #expect(decoded.sessionID == cardioSessionID)
    #expect(decoded.activityKind == .running)
    #expect(decoded.points.count == points.count)
    for (original, roundTripped) in zip(points, decoded.points) {
        #expect(roundTripped.latitude == original.latitude)
        #expect(roundTripped.longitude == original.longitude)
        #expect(abs(roundTripped.elapsedSeconds - original.elapsedSeconds) < 0.001)
        #expect(abs(roundTripped.altitudeMeters - original.altitudeMeters) < 0.001)
        #expect(abs(roundTripped.horizontalAccuracyMeters - original.horizontalAccuracyMeters) < 0.001)
        #expect(abs(roundTripped.speedMetersPerSecond - original.speedMetersPerSecond) < 0.001)
    }

    // 步行与空轨迹往返
    let emptyWalk = try RouteTrackCodec.encode(sessionID: cardioSessionID, activityKind: .walking, points: [])
    let decodedEmpty = try RouteTrackCodec.decode(emptyWalk)
    #expect(decodedEmpty.activityKind == .walking)
    #expect(decodedEmpty.points.isEmpty)

    // 严格隔离：力量训练严禁编码为 LWR1 有氧路线
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.encode(sessionID: cardioSessionID, activityKind: .strength, points: points)
    }

    // 越界经纬度在编码阶段即拒绝
    let badCoordPoint = RouteTrackPoint(
        elapsedSeconds: 0,
        latitude: 91.0,
        longitude: -122.4,
        horizontalAccuracyMeters: 5.0
    )
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.encode(sessionID: cardioSessionID, activityKind: .running, points: [badCoordPoint])
    }

    // 损坏魔数、截断数据、非法活动码、非零保留位、篡改点数均拒绝
    var badMagic = [UInt8](wire)
    badMagic[3] = 0x32 // "LWR2"
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.decode(Data(badMagic))
    }

    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.decode(wire.prefix(20))
    }

    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.decode(wire.prefix(RouteTrackCodec.headerByteCount))
    }

    var badActivity = [UInt8](wire)
    badActivity[24] = 9
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.decode(Data(badActivity))
    }

    var badReserved = [UInt8](wire)
    badReserved[25] = 1
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.decode(Data(badReserved))
    }

    var badCount = [UInt8](wire)
    badCount[20] = 199 // 与解压出的 200 点长度不符
    badCount[21] = 0
    badCount[22] = 0
    badCount[23] = 0
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try RouteTrackCodec.decode(Data(badCount))
    }
}

@Test func wristCandidateDetectorCalibratesCountsRepsAndIsDtInvariant() {
    var steady = WristCandidateDetector(
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        wearSide: .left
    )

    // 无效重力模长（0 g 或 2 g）不得完成校准
    for i in 0..<20 {
        let badG: Float = (i % 2 == 0) ? 0.0 : -2.0
        let summary = steady.ingest(makeMotionSample(monotonicMs: Int64(i * 20), rx: 100, gy: badG))
        #expect(!summary.isCalibrated)
        #expect(summary.candidateReps == 0)
    }

    // 连续 14 条有效重力采样仍未校准，第 15 条完成校准
    var cursorMs: Int64 = 400
    for i in 1...15 {
        let summary = steady.ingest(makeMotionSample(monotonicMs: cursorMs, gy: -1.0))
        if i < 15 {
            #expect(!summary.isCalibrated)
        } else {
            #expect(summary.isCalibrated)
        }
        cursorMs += 20
    }

    // 连续 5 次 50 Hz 正弦弯举（T = 2.0 s，峰值角速度 120 deg/s），随后回到静止
    let startWaveMs = cursorMs
    let periodSeconds = 2.0
    let repCount = 5
    let waveDurationMs = Int64(Double(repCount) * periodSeconds * 1000.0)

    var lastSteadySummary = steady.currentSummary
    var tMs: Int64 = 0
    while tMs <= waveDurationMs + 200 {
        let elapsedSec = Double(tMs) / 1000.0
        let rx: Float
        if tMs <= waveDurationMs {
            rx = Float(120.0 * sin(2.0 * Double.pi * elapsedSec / periodSeconds))
        } else {
            rx = 0
        }
        lastSteadySummary = steady.ingest(makeMotionSample(monotonicMs: startWaveMs + tMs, rx: rx))
        tMs += 20
    }

    #expect(lastSteadySummary.isCalibrated)
    #expect(lastSteadySummary.candidateReps == 5)
    #expect(!lastSteadySummary.hasGaps)
    #expect(lastSteadySummary.wearSide == .left)
    #expect(lastSteadySummary.cadenceSecondsPerRep != nil)
    #expect(abs((lastSteadySummary.cadenceSecondsPerRep ?? 0) - 2.0) < 0.25)

    // 相同连续波形在抖动时间戳（非均匀 dt：10..42 ms）下应产出完全相同的候选次数
    var jittered = WristCandidateDetector(
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        wearSide: .left
    )
    let jitterPatternMs: [Int64] = [10, 34, 14, 42, 18, 28, 12, 38, 16, 26]
    var jCursorMs: Int64 = 0
    for i in 0..<15 {
        _ = jittered.ingest(makeMotionSample(monotonicMs: jCursorMs, gy: -1.0))
        jCursorMs += jitterPatternMs[i % jitterPatternMs.count]
    }
    let jStartMs = jCursorMs
    var jElapsedMs: Int64 = 0
    var stepIdx = 0
    var lastJitteredSummary = jittered.currentSummary
    while jElapsedMs <= waveDurationMs + 200 {
        let elapsedSec = Double(jElapsedMs) / 1000.0
        let rx: Float
        if jElapsedMs <= waveDurationMs {
            rx = Float(120.0 * sin(2.0 * Double.pi * elapsedSec / periodSeconds))
        } else {
            rx = 0
        }
        lastJitteredSummary = jittered.ingest(makeMotionSample(monotonicMs: jStartMs + jElapsedMs, rx: rx))
        jElapsedMs += jitterPatternMs[stepIdx % jitterPatternMs.count]
        stepIdx += 1
    }

    #expect(lastJitteredSummary.isCalibrated)
    #expect(lastJitteredSummary.candidateReps == 5)
    #expect(!lastJitteredSummary.hasGaps)
    #expect(abs((lastJitteredSummary.cadenceSecondsPerRep ?? 0) - 2.0) < 0.30)

    // 过快微抖（T = 0.40 s，低于单半程 0.30 s 与总时长 0.80 s 下限）不得计次
    var fastNoise = WristCandidateDetector(exerciseID: SupportedWatchCandidateExercise.dumbbell_lateral_raise.rawValue)
    for i in 0..<15 {
        _ = fastNoise.ingest(makeMotionSample(monotonicMs: Int64(i * 20)))
    }
    for i in 0..<100 {
        let ms = Int64(300 + i * 20)
        let rx = Float(100.0 * sin(2.0 * Double.pi * (Double(i * 20) / 1000.0) / 0.40))
        _ = fastNoise.ingest(makeMotionSample(monotonicMs: ms, rx: rx))
    }
    #expect(fastNoise.currentSummary.candidateReps == 0)

    // 纯加速度主导的直线推举（如哑铃卧推手腕稳定时）亦可检测
    var bench = WristCandidateDetector(
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bench_press.rawValue,
        wearSide: .right
    )
    for i in 0..<15 {
        _ = bench.ingest(makeMotionSample(monotonicMs: Int64(i * 20)))
    }
    for i in 0...320 {
        let sec = Double(i) * 0.02
        let ay: Float = sec <= 6.0 ? Float(0.35 * sin(2.0 * Double.pi * sec / 2.0)) : 0
        _ = bench.ingest(makeMotionSample(monotonicMs: Int64(300 + i * 20), ay: ay))
    }
    #expect(bench.currentSummary.candidateReps == 3)
}

@Test func wristCandidateDetectorGapDropsHalfRepAndStillnessMatches4500MsExactly() throws {
    var detector = WristCandidateDetector(
        exerciseID: SupportedWatchCandidateExercise.single_arm_dumbbell_row.rawValue,
        wearSide: .right
    )

    // 校准（15 条有效重力采样：0..280 ms）
    for i in 0..<15 {
        _ = detector.ingest(makeMotionSample(monotonicMs: Int64(i * 20)))
    }
    #expect(detector.currentSummary.isCalibrated)

    // 完成 2 次标准动作（T = 2.0 s，t = 300..4300 ms）
    var nowMs: Int64 = 300
    for step in 0...200 {
        let sec = Double(step) * 0.02
        let rx = Float(120.0 * sin(2.0 * Double.pi * sec / 2.0))
        _ = detector.ingest(makeMotionSample(monotonicMs: nowMs, rx: rx))
        nowMs += 20
    }
    // 补一条静止收尾确保第 2 次落袋
    _ = detector.ingest(makeMotionSample(monotonicMs: nowMs))
    nowMs += 20
    #expect(detector.currentSummary.candidateReps == 2)
    #expect(!detector.currentSummary.hasGaps)

    // 第 3 次仅完成前半程（向心 1.0 s），随后注入 220 ms 缺口（> 150 ms）
    for step in 0...50 {
        let sec = Double(step) * 0.02
        let rx = Float(120.0 * sin(Double.pi * sec))
        _ = detector.ingest(makeMotionSample(monotonicMs: nowMs, rx: rx))
        nowMs += 20
    }
    // 制造 220 ms 缺口，半次动作必须被丢弃且绝不插值
    nowMs += 220
    let afterGap = detector.ingest(makeMotionSample(monotonicMs: nowMs, rx: -90))
    #expect(afterGap.hasGaps)
    #expect(afterGap.candidateReps == 2)
    #expect(!afterGap.isPendingReview)

    // 接着只给后半程负向波形，不能把缺口前半程拼凑成第 3 次
    nowMs += 20
    for step in 1...50 {
        let sec = Double(step) * 0.02
        let rx = Float(-120.0 * sin(Double.pi * sec))
        _ = detector.ingest(makeMotionSample(monotonicMs: nowMs, rx: rx))
        nowMs += 20
    }
    _ = detector.ingest(makeMotionSample(monotonicMs: nowMs))
    nowMs += 20
    #expect(detector.currentSummary.candidateReps == 2)

    // 完整做第 3 次并捕获精确完成时间戳 tDone
    var tDone: Int64?
    for step in 0...110 {
        let sec = Double(step) * 0.02
        let rx: Float = sec <= 2.0 ? Float(120.0 * sin(2.0 * Double.pi * sec / 2.0)) : 0
        let summary = detector.ingest(makeMotionSample(monotonicMs: nowMs, rx: rx))
        if summary.candidateReps == 3 && tDone == nil {
            tDone = nowMs
            break
        }
        nowMs += 20
    }
    let completedAt = try #require(tDone)
    #expect(!detector.currentSummary.isPendingReview)

    // 连续有效静止以 10 ms 步长推进（不触发 > 150 ms 缺口）
    var stillMs = completedAt + 10
    while stillMs < completedAt + 4490 {
        let s = detector.ingest(makeMotionSample(monotonicMs: stillMs))
        #expect(!s.isPendingReview)
        stillMs += 10
    }
    // 精确 4490 ms：仍为 false
    let at4490 = detector.ingest(makeMotionSample(monotonicMs: completedAt + 4490))
    #expect(!at4490.isPendingReview)
    #expect(abs(at4490.stillnessSeconds - 4.49) < 0.001)

    // 精确 4500 ms：翻转为 true（仅待核对预览）
    let at4500 = detector.ingest(makeMotionSample(monotonicMs: completedAt + 4500))
    #expect(at4500.isPendingReview)
    #expect(abs(at4500.stillnessSeconds - 4.50) < 0.001)

    // 信号中断重置待核对状态与半次，但不丢弃已完成候选次数
    detector.markSignalInterrupted(at: completedAt + 4520)
    #expect(!detector.currentSummary.isPendingReview)
    #expect(detector.currentSummary.stillnessSeconds == 0)
    #expect(detector.currentSummary.candidateReps == 3)

    // resetForNextSet 清零本组候选与缺口，保留校准状态
    detector.resetForNextSet()
    #expect(detector.currentSummary.isCalibrated)
    #expect(detector.currentSummary.candidateReps == 0)
    #expect(!detector.currentSummary.isPendingReview)
    #expect(!detector.currentSummary.hasGaps)
}

@Test func motionSegmentSummaryRoundTripValidationAndMTraceExporterJSONL() throws {
    var detector = WristCandidateDetector(
        exerciseID: SupportedWatchCandidateExercise.dumbbell_bicep_curl.rawValue,
        wearSide: .left
    )
    var samples: [WristMotionSample] = []
    for i in 0..<15 {
        let sample = makeMotionSample(monotonicMs: Int64(i * 20))
        samples.append(sample)
        _ = detector.ingest(sample)
    }
    for i in 0...110 {
        let sec = Double(i) * 0.02
        let rx: Float = sec <= 2.0 ? Float(120.0 * sin(2.0 * Double.pi * sec / 2.0)) : 0
        let sample = makeMotionSample(monotonicMs: Int64(300 + i * 20), rx: rx, ay: sec <= 2.0 ? 0.12 : 0)
        samples.append(sample)
        _ = detector.ingest(sample)
    }

    let recordedAt = try Date.ISO8601FormatStyle(timeZone: .gmt).parse("2026-12-18T09:30:45Z")
    let eventID = UUID()
    let maybeFinalized = detector.finalizeSegment(sessionID: cardioSessionID, eventID: eventID, recordedAtUTC: recordedAt)
    let finalized = try #require(maybeFinalized)
    #expect(finalized.schema == 1)
    #expect(finalized.eventID == eventID)
    #expect(finalized.sessionID == cardioSessionID)
    #expect(finalized.exerciseID == "dumbbell_bicep_curl")
    #expect(finalized.wearSide == .left)
    #expect(finalized.candidateReps == 1)
    #expect(finalized.validSampleRatio == 1.0)
    #expect(finalized.endedElapsedMs >= finalized.startedElapsedMs)
    #expect(finalized.peakAngularVelocityDegPerSec > 110.0)
    #expect(finalized.meanTempoSeconds != nil)

    // 严格 UTC 整秒 ISO-8601 往返编码
    let encodedSegment = try finalized.encoded()
    let segmentJSON = try #require(String(data: encodedSegment, encoding: .utf8))
    #expect(segmentJSON.contains("\"recordedAtUTC\":\"2026-12-18T09:30:45Z\""))
    let decodedSegment = try MotionSegmentSummary.decode(encodedSegment)
    #expect(decodedSegment == finalized)

    // 拒绝非法字段（schema != 1、负次数、倒置时间、越界比例、空动作、非整秒 UTC）
    let invalidVariants: [String] = [
        segmentJSON.replacingOccurrences(of: "\"schema\":1", with: "\"schema\":2"),
        segmentJSON.replacingOccurrences(of: "\"candidateReps\":1", with: "\"candidateReps\":-1"),
        segmentJSON.replacingOccurrences(of: "\"validSampleRatio\":1", with: "\"validSampleRatio\":1.5"),
        segmentJSON.replacingOccurrences(of: "\"exerciseID\":\"dumbbell_bicep_curl\"", with: "\"exerciseID\":\"   \""),
        segmentJSON.replacingOccurrences(of: "2026-12-18T09:30:45Z", with: "2026-12-18T09:30:45.123Z"),
        segmentJSON.replacingOccurrences(of: "2026-12-18T09:30:45Z", with: "2026-12-18T09:30:45+00:00")
    ]
    for badJSON in invalidVariants {
        #expect(throws: TrainingFailure.invalidInput) {
            _ = try MotionSegmentSummary.decode(Data(badJSON.utf8))
        }
    }

    let reversedBounds = MotionSegmentSummary(
        sessionID: cardioSessionID,
        exerciseID: "dumbbell_bicep_curl",
        wearSide: .left,
        startedElapsedMs: 500,
        endedElapsedMs: 400,
        validSampleRatio: 1.0,
        candidateReps: 0,
        peakAngularVelocityDegPerSec: 0,
        meanTempoSeconds: nil,
        hasGaps: false,
        recordedAtUTC: recordedAt
    )
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try reversedBounds.encoded()
    }

    // MTraceExporter 确定性排序键 JSONL 校验
    let trace1 = try MTraceExporter.encodeJSONL(
        sessionID: cardioSessionID,
        exerciseID: "dumbbell_bicep_curl",
        wearSide: .left,
        samples: samples,
        summary: detector.currentSummary
    )
    let trace2 = try MTraceExporter.encodeJSONL(
        sessionID: cardioSessionID,
        exerciseID: "dumbbell_bicep_curl",
        wearSide: .left,
        samples: samples,
        summary: detector.currentSummary
    )
    #expect(trace1 == trace2)

    let text = try #require(String(data: trace1, encoding: .utf8))
    let lines = text.components(separatedBy: "\n")
    #expect(lines.count == 1 + samples.count)

    let headerObj = try #require(
        try JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any]
    )
    #expect(headerObj["format"] as? String == "mtrace-v1")
    #expect(headerObj["exerciseID"] as? String == "dumbbell_bicep_curl")
    #expect(headerObj["ruleVersion"] as? Int == 1)
    #expect(headerObj["wearSide"] as? String == "left")
    #expect(headerObj["sessionID"] as? String == cardioSessionID.uuidString)
    let units = try #require(headerObj["units"] as? [String: String])
    #expect(units["angularVelocity"] == "deg/s")
    #expect(units["userAcceleration"] == "g")
    #expect(units["time"] == "ms")

    let firstSampleObj = try #require(
        try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any]
    )
    #expect(firstSampleObj["monotonicMs"] as? Int64 == 0 || firstSampleObj["monotonicMs"] as? Int == 0)
    #expect(firstSampleObj["source"] as? String == "watch")
    #expect(firstSampleObj["wearSide"] as? String == "left")
    #expect(firstSampleObj["valid"] as? Bool == true)
    #expect(firstSampleObj["phase"] as? String == "still")
    #expect(firstSampleObj["angularSpeedDegPerSec"] != nil)
    #expect(firstSampleObj["userAccelNormG"] != nil)

    // 空动作 ID 必须被拒绝
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try MTraceExporter.encodeJSONL(
            sessionID: cardioSessionID,
            exerciseID: "  ",
            wearSide: .unknown,
            samples: [],
            summary: nil
        )
    }
}
