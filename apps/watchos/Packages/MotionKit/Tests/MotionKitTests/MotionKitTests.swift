import XCTest
@testable import MotionKit

final class MotionKitTests: XCTestCase {
    func testCodecRoundTrip() throws {
        let samples = Array(SyntheticSession.make(sets: 1, repsPerSet: 2).prefix(500))
        let raw = MotionSampleCodec.encode(samples)
        XCTAssertEqual(raw.count, samples.count * MotionSampleCodec.recordSize)
        let back = MotionSampleCodec.decode(try MotionSampleCodec.decompress(try MotionSampleCodec.compress(raw)))
        XCTAssertEqual(back.count, samples.count)
        XCTAssertEqual(back[123].t, samples[123].t)
        XCTAssertEqual(back[123].userAcceleration.z, samples[123].userAcceleration.z, accuracy: 1e-5)
    }

    func testFrameAlignmentDetectsConvention() {
        let s = SyntheticSession.make(sets: 1, repsPerSet: 2)
        XCTAssertTrue(FrameAlignment.attitudeIsDeviceToWorld(s))
        let flipped = s.map { var x = $0; x.attitude = x.attitude.conjugate; return x }
        XCTAssertFalse(FrameAlignment.attitudeIsDeviceToWorld(flipped))
    }

    func testWristElevation() {
        let s = SyntheticSession.make(sets: 1, repsPerSet: 1)
        let pose = WristKinematics.pose(s[0], crownTowardHand: true)
        XCTAssertEqual(pose.elevation, -20, accuracy: 0.5)
    }

    func testSessionAnalysis() {
        let samples = SyntheticSession.make(sets: 3, repsPerSet: 8)
        let meta = SyntheticSession.makeMeta(samples: samples)
        let report = SessionAnalyzer.analyze(samples: samples, meta: meta)

        XCTAssertEqual(report.sets.count, 3, "应自动切出 3 组")
        for set in report.sets {
            XCTAssertEqual(set.reps.count, 8, "每组应识别 8 次（实际 \(set.reps.count)，信号 \(set.signalKind)）")
            XCTAssertEqual(set.averageRangeOfMotion, 0.453, accuracy: 0.07, "行程")
        }
        let first = report.sets[0].reps[0]
        // 理论主轴峰值速度 = A·π/P ≈ 0.453·π/2 ≈ 0.71 m/s
        XCTAssertEqual(first.peakVelocity, 0.71, accuracy: 0.12)
        XCTAssertEqual(first.elevationRange, 70, accuracy: 4)
        XCTAssertGreaterThan(report.sets[0].velocityLossPercent, 5, "逐次变慢应体现为速度损失")
        XCTAssertGreaterThan(report.totalHandTravel, 0)
        XCTAssertLessThanOrEqual(report.waveform.t.count, 1200)
    }

    func testFlippedConventionGivesSameResult() {
        let samples = SyntheticSession.make(sets: 1, repsPerSet: 6).map { s -> MotionSample in
            var x = s; x.attitude = x.attitude.conjugate; return x
        }
        let report = SessionAnalyzer.analyze(samples: samples, meta: SyntheticSession.makeMeta(samples: samples))
        XCTAssertEqual(report.totalReps, 6)
        XCTAssertEqual(report.sets.first?.averageRangeOfMotion ?? 0, 0.453, accuracy: 0.07)
    }

    func testLiveAnalyzerCountsReps() {
        let samples = SyntheticSession.make(sets: 3, repsPerSet: 8)
        let live = LiveMotionAnalyzer(sampleRate: 100)
        for s in samples { live.process(s) }
        live.finish()
        print("实时计次：\(live.snapshot.repCount) 次 / \(live.snapshot.setCount) 组")
        XCTAssertEqual(live.snapshot.repCount, 24, accuracy: 1)
        XCTAssertEqual(live.snapshot.setCount, 3)
    }

    func testLiveAnalyzerTracksRepInSetAndRest() {
        let samples = SyntheticSession.make(sets: 2, repsPerSet: 6, rest: 10)
        let live = LiveMotionAnalyzer(sampleRate: 100)
        var maxRepsInSet = 0
        var sawRestBeforeFirstSet = false
        var restAtSecondSetFirstRep: Double?
        var lastRestWhileResting = 0.0
        var prevReps = 0
        for s in samples {
            live.process(s)
            let snap = live.snapshot
            if snap.setCount == 0 && !snap.inSet && snap.restSeconds != 0 { sawRestBeforeFirstSet = true }
            if snap.setCount == 0 { maxRepsInSet = max(maxRepsInSet, snap.repsInSet) }
            if snap.setCount == 1 && snap.repsInSet == 1 && prevReps == 0 { restAtSecondSetFirstRep = snap.restSeconds }
            if !snap.inSet && snap.setCount == 1 { lastRestWhileResting = snap.restSeconds }
            prevReps = snap.repsInSet
        }
        XCTAssertFalse(sawRestBeforeFirstSet, "还没完成过一组时不应有休息计时")
        XCTAssertEqual(maxRepsInSet, 6, accuracy: 1)
        XCTAssertEqual(live.snapshot.lastSetReps, 6, accuracy: 1)
        XCTAssertEqual(restAtSecondSetFirstRep ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(lastRestWhileResting, 10, accuracy: 3)
        XCTAssertGreaterThan(lastRestWhileResting, 5)
        live.finish()
        XCTAssertEqual(live.snapshot.restSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(live.snapshot.setCount, 2)
        XCTAssertEqual(live.snapshot.repsInSet, 0)
    }

    /// 手腕拿着哑铃微微晃动：强度降不到“安静”阈值以下，靠“最后一次计次后超时”结束这一组。
    func testSetEndsWhenWristKeepsWobbling() {
        var samples = SyntheticSession.make(sets: 1, repsPerSet: 6, rest: 0)
        samples.removeLast(400)                       // 去掉合成数据末尾 4 秒静止
        let last = samples[samples.count - 1]
        var wobble: [MotionSample] = []
        for i in 0..<1200 {
            wobble.append(MotionSample(t: last.t + Double(i + 1) / 100, attitude: last.attitude,
                                       rotationRate: .zero, userAcceleration: Vec3(0.04, 0, 0), gravity: last.gravity))
        }
        let live = LiveMotionAnalyzer(sampleRate: 100)
        for s in samples { live.process(s) }
        XCTAssertTrue(live.snapshot.inSet)
        XCTAssertEqual(live.snapshot.repsInSet, 6, accuracy: 1)
        for s in wobble.prefix(300) { live.process(s) }       // 最后一次计次后约 3 秒：还在组内
        XCTAssertTrue(live.snapshot.inSet, "超时之前不应结束")
        for s in wobble.dropFirst(300) { live.process(s) }    // 共 12 秒
        XCTAssertFalse(live.snapshot.inSet, "超过 6 秒没有计次应结束这一组")
        XCTAssertEqual(live.snapshot.setCount, 1)
        XCTAssertEqual(live.snapshot.lastSetReps, 6, accuracy: 1)
        // 从最后一次计次起算：不小于晃动持续的 12 秒，更不是从“超时判定”那一刻（约 6 秒前）起算
        XCTAssertGreaterThan(live.snapshot.restSeconds, 11.5)
        XCTAssertLessThan(live.snapshot.restSeconds, 15)
    }

    /// 休息中误触发的空组（动了一下但没做动作）不能打断休息计时。
    func testEmptySetDoesNotResetRest() {
        var samples = SyntheticSession.make(sets: 1, repsPerSet: 6, rest: 0)
        samples.removeLast(400)
        let last = samples[samples.count - 1]
        func frame(_ k: Int, _ ax: Double) -> MotionSample {
            MotionSample(t: last.t + Double(k) / 100, attitude: last.attitude, rotationRate: .zero,
                         userAcceleration: Vec3(ax, 0, 0), gravity: last.gravity)
        }
        func still(_ n: Int, from k: Int) -> [MotionSample] {
            var out: [MotionSample] = []
            for i in 0..<n { out.append(frame(k + i + 1, 0)) }
            return out
        }
        var shake: [MotionSample] = []
        for i in 0..<150 {
            let ax: Double = i % 2 == 0 ? 0.3 : -0.3
            shake.append(frame(800 + i + 1, ax))
        }
        let live = LiveMotionAnalyzer(sampleRate: 100)
        for s in samples { live.process(s) }
        for s in still(800, from: 0) { live.process(s) }       // 静止 8 秒，进入休息
        XCTAssertFalse(live.snapshot.inSet)
        XCTAssertEqual(live.snapshot.setCount, 1)
        let before = live.snapshot.restSeconds
        XCTAssertGreaterThan(before, 5)
        for s in shake { live.process(s) }                      // 晃 1.5 秒，没有节奏
        for s in still(300, from: 950) { live.process(s) }
        XCTAssertEqual(live.snapshot.setCount, 1, "空组不应算一组")
        XCTAssertGreaterThan(live.snapshot.restSeconds, before + 3, "休息计时不能被空组清零")
    }

    func testRestOnlyHasNoSets() {
        let samples = SyntheticSession.make(sets: 0, repsPerSet: 0)
        let report = SessionAnalyzer.analyze(samples: samples, meta: SyntheticSession.makeMeta(samples: samples))
        XCTAssertEqual(report.totalReps, 0)
    }

    /// 手动结束当前组后应立刻离开 `inSet` 并清空组内次数，且不改动累计 `repCount` / `setCount`。
    func testEndCurrentSetClearsInSetWithoutMutatingCounts() {
        var samples = SyntheticSession.make(sets: 1, repsPerSet: 4, rest: 0)
        samples.removeLast(400)
        let live = LiveMotionAnalyzer(sampleRate: 100)
        for s in samples { live.process(s) }
        XCTAssertTrue(live.snapshot.inSet)
        let repsBefore = live.snapshot.repCount
        let setsBefore = live.snapshot.setCount
        XCTAssertGreaterThan(repsBefore, 0)

        live.endCurrentSet()
        XCTAssertFalse(live.snapshot.inSet)
        XCTAssertEqual(live.snapshot.repsInSet, 0)
        XCTAssertEqual(live.snapshot.repCount, repsBefore)
        XCTAssertEqual(live.snapshot.setCount, setsBefore)
    }
}

private func XCTAssertEqual(_ a: Int, _ b: Int, accuracy: Int, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(abs(a - b) <= accuracy, "\(a) 与 \(b) 相差超过 \(accuracy)", file: file, line: line)
}

final class LivePacketTests: XCTestCase {
    func testLogLineAndMessageRoundTrip() {
        let samples = SyntheticSession.make(sets: 1, repsPerSet: 3)
        let live = LiveMotionAnalyzer(sampleRate: 100)
        for s in samples.prefix(900) { live.process(s) }
        let p = LivePacket(mode: "workout", sample: samples[899], rate: 99.5, snapshot: live.snapshot, steps: 12, distance: 8.5, heartRate: 120)
        let back = LivePacket(logLine: "noise " + p.logLine)
        XCTAssertNotNil(back)
        XCTAssertEqual(back?.mode, "workout")
        XCTAssertEqual(back?.steps, 12)
        XCTAssertEqual(back?.attitude.pitch ?? 0, p.attitude.pitch, accuracy: 1e-3)
        let m = LivePacket(message: p.message)
        XCTAssertEqual(m?.reps, p.reps)
        XCTAssertEqual(m?.gyro.y ?? 0, p.gyro.y, accuracy: 1e-9)
        XCTAssertEqual(m?.elevation ?? 0, p.elevation, accuracy: 1e-9)
    }
}

final class WorkoutRecapTests: XCTestCase {
    func testSplitPacesDropShortTailAndInvalid() {
        let splits = [
            RouteSplit(index: 1, meters: 1000, seconds: 330),   // 5'30"
            RouteSplit(index: 2, meters: 1000, seconds: 300),   // 5'00"
            RouteSplit(index: 3, meters: 150, seconds: 40),     // 不足 200 米
            RouteSplit(index: 4, meters: 1000, seconds: 0),     // 无效配速
        ]
        XCTAssertEqual(WorkoutRecap.splitPaces(from: splits), [330, 300])
    }

    func testHeartSeriesDropsMissingValues() {
        let out = WorkoutRecap.heartSeries(from: [0, 120, -1, 130, .nan, 140, 0])
        XCTAssertEqual(out, [120, 130, 140])
        XCTAssertTrue(WorkoutRecap.heartSeries(from: [0, 0]).isEmpty, "全是缺测时不应有曲线")
    }

    func testDownsampleKeepsEndsOrderAndLimit() {
        let values = (0..<500).map(Double.init)
        let out = WorkoutRecap.downsample(values, maxCount: 40)
        XCTAssertEqual(out.count, 40)
        XCTAssertEqual(out.first, 0)
        XCTAssertEqual(out.last, 499)
        XCTAssertEqual(out, out.sorted(), "顺序不变")
        let small = [3.0, 1, 2]
        XCTAssertEqual(WorkoutRecap.downsample(small, maxCount: 40), small, "不超过上限原样返回")
    }

    func testHasChart() {
        XCTAssertFalse(WorkoutRecap(kind: .motion, title: "力量训练", duration: 30).hasChart, "没有任何一组")
        XCTAssertTrue(WorkoutRecap(kind: .motion, title: "力量训练", duration: 600, setReps: [8, 8]).hasChart)
        XCTAssertFalse(WorkoutRecap(kind: .route, title: "跑步", duration: 60, heartSeries: [120]).hasChart, "一个点画不出折线")
        XCTAssertTrue(WorkoutRecap(kind: .route, title: "跑步", duration: 60, heartSeries: [120, 125]).hasChart)
        XCTAssertTrue(WorkoutRecap(kind: .route, title: "跑步", duration: 600, splitPaces: [330]).hasChart)
    }
}

final class LiveLinkTests: XCTestCase {
    func testRunTargetContextRoundTrip() {
        let ctx = LiveLink.runTargetContext(meters: 5000)
        XCTAssertEqual(LiveLink.parseRunTarget(ctx) ?? -1, 5000, accuracy: 1e-9)
        XCTAssertEqual(ctx["v"] as? Int, LiveLink.version)
        XCTAssertEqual(LiveLink.parseRunTarget(LiveLink.runTargetContext(meters: 100_000)) ?? -1, 100_000, accuracy: 1e-9)
        XCTAssertEqual(LiveLink.parseRunTarget([LiveLink.runTargetKey: 3000]) ?? -1, 3000, accuracy: 1e-9)   // 整数也能解析
    }

    func testRunTargetInvalidMeansNoTarget() {
        XCTAssertNil(LiveLink.parseRunTarget([:]), "没有该字段不代表取消目标")
        for bad in [0.0, -5.0, Double.nan, Double.infinity, 100_001.0] {
            XCTAssertEqual(LiveLink.parseRunTarget([LiveLink.runTargetKey: bad]) ?? -1, 0, accuracy: 1e-9, "\(bad)")
        }
        XCTAssertEqual(LiveLink.parseRunTarget([LiveLink.runTargetKey: "5000"]) ?? -1, 0, accuracy: 1e-9)
    }

    /// 分块推送 → 手机端拼接 → 分析结果与整文件分析一致
    func testChunkStreamingReassemblesWholeSession() {
        let samples = SyntheticSession.make(sets: 2, repsPerSet: 6, seed: 7)
        let meta = SyntheticSession.makeMeta(samples: samples)
        let id = UUID()
        var received: [MotionSample] = []
        var seq: UInt32 = 0
        for start in stride(from: 0, to: samples.count, by: 100) {
            let part = Array(samples[start..<min(samples.count, start + 100)])
            guard let data = LiveLink.encodeChunk(session: id, seq: seq, firstIndex: UInt32(start), samples: part),
                  let chunk = LiveLink.decodeChunk(data) else { return XCTFail("编解码失败") }
            XCTAssertEqual(chunk.session, id)
            XCTAssertEqual(chunk.seq, seq)
            XCTAssertEqual(chunk.firstIndex, UInt32(start))
            received += chunk.samples
            seq += 1
        }
        XCTAssertEqual(received.count, samples.count)
        XCTAssertEqual(received.last!.t, samples.last!.t, accuracy: 1e-9)
        let whole = SessionAnalyzer.analyze(samples: samples, meta: meta)
        let streamed = SessionAnalyzer.analyze(samples: received, meta: meta)
        XCTAssertEqual(streamed.totalReps, whole.totalReps)
        XCTAssertEqual(streamed.sets.count, whole.sets.count)
        XCTAssertNil(LiveLink.decodeChunk(Data([1, 2, 3])))
    }

    func testControlMessagesRoundTrip() {
        let id = UUID()
        let start = LiveLink.Start(id: id, kind: .route, title: "跑步", startDate: Date(timeIntervalSince1970: 1_800_000_000), sampleRate: 200, crownTowardHand: false)
        guard case .start(let s)? = LiveLink.parse(LiveLink.message(.start(start))) else { return XCTFail() }
        XCTAssertEqual(s, start)
        let pts = [RoutePoint(t: 1, lat: 31.2, lon: 121.4, alt: 5, hAcc: 4, speed: 3, course: 90)]
        guard case .route(let rid, let back)? = LiveLink.parse(LiveLink.message(.route(id, pts))) else { return XCTFail() }
        XCTAssertEqual(rid, id); XCTAssertEqual(back, pts)
        var meta = SyntheticSession.makeMeta(samples: SyntheticSession.make(sets: 0, repsPerSet: 0))
        meta.kind = .route
        guard case .end(let m)? = LiveLink.parse(LiveLink.message(.end(meta))) else { return XCTFail() }
        XCTAssertEqual(m.resolvedKind, .route)
        XCTAssertNil(LiveLink.parse(["kind": "live"]))
    }

    /// 旧版本手表生成的 meta 没有 kind 字段，应按健身处理
    func testLegacyMetaDecodesAsMotion() throws {
        let meta = SyntheticSession.makeMeta(samples: SyntheticSession.make(sets: 0, repsPerSet: 0))
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder.lucky.encode(meta)) as! [String: Any]
        obj.removeValue(forKey: "kind")
        let back = try JSONDecoder.lucky.decode(SessionMeta.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertNil(back.kind)
        XCTAssertEqual(back.resolvedKind, .motion)
    }

    /// 向东匀速 3 m/s 跑 2.5 km（每秒一个点），含一个跳点和一个低精度点
    func testRouteSummary() {
        let lat = 31.0, mPerDegLon = 111_320 * cos(lat * .pi / 180)
        var pts: [RoutePoint] = (0...833).map { i in
            RoutePoint(t: Double(i), lat: lat, lon: 121 + Double(i) * 3 / mPerDegLon, alt: 10, hAcc: 5, speed: 3, course: 90)
        }
        pts[400].lon += 500 / mPerDegLon          // GPS 跳点
        pts[401].hAcc = 80                         // 低精度点
        let s = RouteAnalyzer.summarize(pts)
        XCTAssertEqual(s.distance, 2500, accuracy: 40)
        XCTAssertEqual(s.splits.count, 3)
        XCTAssertEqual(s.splits[0].pace, 333.3, accuracy: 8)
        XCTAssertEqual(s.averagePace, 333.3, accuracy: 8)
        XCTAssertEqual(RouteAnalyzer.formatPace(333.3), "5'33\"")
        XCTAssertEqual(RouteAnalyzer.recentPace(pts), 333.3, accuracy: 15)
    }
}

final class DownsampleTests: XCTestCase {
    private func downsample(_ samples: [MotionSample], rate: Double = LiveLink.streamRate) -> [MotionSample] {
        var d = MotionDownsampler(targetRate: rate)
        var out = samples.compactMap { d.push($0) }
        if let last = d.flush() { out.append(last) }
        return out
    }

    func testRateAndSize() {
        let raw = SyntheticSession.make(sets: 1, repsPerSet: 5, sampleRate: 200)
        let low = downsample(raw)
        let fs = SessionAnalyzer.estimateSampleRate(low, fallback: 0)
        XCTAssertEqual(fs, 15, accuracy: 0.5)
        XCTAssertEqual(Double(low.count) / Double(raw.count), 15.0 / 200, accuracy: 0.01)
        XCTAssertEqual(low[3].gravity.length, 1, accuracy: 1e-6)
        let bytesRaw = (try? MotionSampleCodec.compress(MotionSampleCodec.encode(raw)))?.count ?? 0
        let bytesLow = (try? MotionSampleCodec.compress(MotionSampleCodec.encode(low)))?.count ?? 0
        print("[降采样] \(raw.count) 帧 → \(low.count) 帧；压缩后 \(bytesRaw) → \(bytesLow) 字节（\(String(format: "%.1f", Double(bytesRaw) / Double(max(1, bytesLow))))×）")
        XCTAssertLessThan(bytesLow * 5, bytesRaw)
    }

    /// 15 Hz 实时数据做的分析，与原始 200 Hz 的结果基本一致（组数、次数、行程）。
    func testAnalysisAt15HzMatchesFullRate() {
        for (period, amp) in [(2.0, 0.45), (1.4, 0.35), (3.0, 0.6)] {
            let raw = SyntheticSession.make(sets: 3, repsPerSet: 8, sampleRate: 200, amplitude: amp, period: period, seed: 11)
            let meta = SyntheticSession.makeMeta(samples: raw, sampleRate: 200)
            let full = SessionAnalyzer.analyze(samples: raw, meta: meta)
            let low = SessionAnalyzer.analyze(samples: downsample(raw), meta: meta)
            let romFull = full.sets.map(\.averageRangeOfMotion).reduce(0, +) / Double(max(1, full.sets.count))
            let romLow = low.sets.map(\.averageRangeOfMotion).reduce(0, +) / Double(max(1, low.sets.count))
            let vFull = full.sets.map(\.averagePeakVelocity).reduce(0, +) / Double(max(1, full.sets.count))
            let vLow = low.sets.map(\.averagePeakVelocity).reduce(0, +) / Double(max(1, low.sets.count))
            print(String(format: "[15Hz 对比] 周期 %.1fs：组 %d/%d 次 %d/%d 行程 %.1f/%.1f cm 峰速 %.2f/%.2f m/s",
                         period, full.sets.count, low.sets.count, full.totalReps, low.totalReps, romFull * 100, romLow * 100, vFull, vLow))
            let paFull = full.sets.flatMap(\.reps).map(\.peakAcceleration).max() ?? 0
            let paLow = low.sets.flatMap(\.reps).map(\.peakAcceleration).max() ?? 0
            print(String(format: "[15Hz 对比] 周期 %.1fs：峰值加速度 %.2f/%.2f m/s² 爆发峰值 %.0f/%.0f",
                         period, paFull, paLow, full.peakExplosiveness, low.peakExplosiveness))
            XCTAssertEqual(low.sets.count, full.sets.count)
            XCTAssertEqual(low.totalReps, full.totalReps, accuracy: 2)
            XCTAssertEqual(romLow, romFull, accuracy: max(0.03, romFull * 0.15))
        }
    }
}

final class DownsampleFileTests: XCTestCase {
    /// 流式文件降采样与内存中逐帧降采样结果完全一致（跨 4096 帧块边界）。
    func testStreamingFileMatchesInMemory() throws {
        let raw = SyntheticSession.make(sets: 2, repsPerSet: 8, sampleRate: 200)
        XCTAssertGreaterThan(raw.count, 4096 * 2)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".raw")
        try MotionSampleCodec.encode(raw).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let r = try MotionDownsampler.downsampleFile(at: url, rate: 15)
        var d = MotionDownsampler(targetRate: 15)
        var mem = raw.compactMap { d.push($0) }
        if let l = d.flush() { mem.append(l) }
        XCTAssertEqual(r.count, mem.count)
        XCTAssertEqual(r.sourceCount, raw.count)
        XCTAssertEqual(r.sourceRate, 200, accuracy: 0.5)
        XCTAssertEqual(MotionSampleCodec.decode(r.data).map(\.t), mem.map(\.t))
        let packed = try MotionSampleCodec.compress(r.data)
        print("[文件降采样] \(raw.count) 帧 → \(r.count) 帧，压缩后 \(packed.count / 1024) KB（时长 \(Int(r.duration)) s）")
    }
}

final class LiveLinkCommandTests: XCTestCase {
    func testCommandsAndStatusRoundTrip() {
        for c in LiveLink.Command.allCases {
            let m = LiveLink.message(c)
            XCTAssertEqual(m["v"] as? Int, LiveLink.version)
            XCTAssertEqual(LiveLink.parseCommand(m), c)
        }
        XCTAssertNil(LiveLink.parseCommand(["kind": "lsCmd", "cmd": "explode"]))
        let id = UUID()
        let st = LiveLink.WatchStatus(ok: true, state: .paused, session: id, kind: .route, title: "跑步", elapsed: 61.5)
        XCTAssertEqual(LiveLink.WatchStatus(message: st.message), st)
        XCTAssertNil(LiveLink.WatchStatus(message: ["kind": "lsStatus", "state": "flying"]))
        // 所有控制消息都带版本号
        XCTAssertEqual(LiveLink.message(.stats(id, .init()))["v"] as? Int, 1)
    }
}
