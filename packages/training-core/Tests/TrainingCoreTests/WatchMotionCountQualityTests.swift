import Foundation
import Testing
import TrainingCore

struct WatchMotionCountQualityTests {
    /// LiveLink 实际文件采样率。姿态固定的合成竖直运动，峰值加速度单位为 g。
    private func vertical(seconds: Int, frequency: Double = 1, amplitude: (Double) -> Double) -> WatchSessionReport {
        analyze(seconds: seconds) { time in
            let z = amplitude(time) * cos(2 * .pi * frequency * time)
            return WatchMotionSample(t: time, attitude: .identity, rotationRate: .zero,
                                     userAcceleration: WatchVec3(0, 0, z), gravity: WatchVec3(0, 0, -1))
        }
    }

    private func analyze(seconds: Int, sample: (Double) -> WatchMotionSample) -> WatchSessionReport {
        let start = Date(timeIntervalSince1970: 1_797_588_000)
        let end = start.addingTimeInterval(Double(seconds))
        let samples = (0..<(15 * seconds)).map { sample(Double($0) / 15) }
        let meta = WatchSessionMeta(startDate: start, endDate: end, sampleRate: 15,
                                    sampleCount: samples.count, activityName: "合成训练")
        return WatchSessionAnalyzer.analyze(samples: samples, meta: meta, analyzedAt: end)
    }

    @Test(arguments: [0.09, 0.10])
    func sustainedSmallOscillationsDoNotCreateSets(amplitude: Double) {
        let report = vertical(seconds: 350) { _ in amplitude }
        #expect(report.totalReps == 0)
        #expect(report.rejectedMotionCount == 350)
        #expect(report.sets.count == 0)
        #expect(report.totalHandTravel == 0 && report.peakExplosiveness == 0 && report.activeTime == 0)
        #expect(report.meta.sampleCount == 5_250 && !report.waveform.t.isEmpty)
    }

    @Test func fullMovementsAreNotCappedAtAnArbitraryRepCount() throws {
        let report = vertical(seconds: 350) { _ in 0.45 }
        #expect(report.totalReps == 350)
        #expect(report.rejectedMotionCount == 0)
        #expect(report.sets.count == 1)
        let set = try #require(report.sets.first)
        #expect(set.reps.last?.index == 350)
    }

    @Test func slowerMovementsWithLongTravelAreRetained() {
        let report = vertical(seconds: 24, frequency: 0.25) { _ in 0.10 }
        #expect(report.sets.count == 1)
        #expect(report.totalReps == 6)
    }

    @Test func wristRotationNeedsNoLinearDisplacement() throws {
        let report = analyze(seconds: 12) { t in
            let angle = 0.6 * cos(2 * .pi * t)
            let speed = -1.2 * .pi * sin(2 * .pi * t)
            let q = WatchQuat(x: sin(angle / 2), y: 0, z: 0, w: cos(angle / 2))
            return WatchMotionSample(t: t, attitude: q, rotationRate: WatchVec3(speed, 0, 0),
                                     userAcceleration: .zero, gravity: q.conjugate.rotate(WatchVec3(0, 0, -1)))
        }
        let set = try #require(report.sets.first)
        #expect(set.signalKind == .roll && set.averageRangeOfMotion == 0)
        #expect(set.reps.count == 12)
    }

    @Test func mixedStrengthCyclesKeepOnlyClearMovementsAndConsecutiveIndices() throws {
        let report = vertical(seconds: 30) { (10..<20).contains($0) ? 0.24 : 0.09 }
        #expect(report.sets.count == 1)
        let set = try #require(report.sets.first)
        #expect(report.totalReps == 10)
        #expect(set.reps.map(\.index) == Array(1...10))
        #expect(set.averageRangeOfMotion > 0.10)
    }

    @Test func weakActivityBetweenSetsDoesNotCreateAnotherSet() {
        let report = vertical(seconds: 370) { t in
            switch t {
            case 0..<10, 360..<370: 0.45
            case 20..<350: 0.09
            default: 0
            }
        }
        #expect(report.sets.map(\.index) == [1, 2])
        #expect(report.sets.map { $0.reps.count } == [10, 10])
        #expect(report.totalReps == 20)
    }

    @Test func legacyReportRetainsOriginalCountsAndSupportsPerRepReview() throws {
        var legacy = vertical(seconds: 10) { _ in 0.45 }
        legacy.analyzerVersion = 2
        legacy.rejectedMotionCount = nil
        let set = try #require(legacy.sets.first)
        var weak = try #require(set.reps.first)
        weak.rangeOfMotion = 0.045
        weak.peakVelocity = 0.15
        legacy.sets[0].reps[0] = weak
        let bytes = try JSONEncoder.watchLiveLink.encode(legacy)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("hasMotionEvidence"))
        let decoded = try JSONDecoder.watchLiveLink.decode(WatchSessionReport.self, from: bytes)
        #expect(decoded.analyzerVersion == 2 && decoded.totalReps == 10)
        #expect(decoded.rejectedMotionCount == nil)
        #expect(decoded.sets.first?.reps.filter(\.hasMotionEvidence).count == 9)
    }

    @Test func noCandidateHasNoRejectionCount() {
        #expect(vertical(seconds: 0) { _ in 0 }.rejectedMotionCount == nil)
        #expect(vertical(seconds: 8) { _ in 0 }.rejectedMotionCount == nil)
    }

    @Test func travelSpeedAndAnglesProvideIndependentEvidence() throws {
        let report = vertical(seconds: 6) { _ in 0.45 }
        var rep = try #require(report.sets.first?.reps.first)
        rep.rangeOfMotion = 0.07
        rep.peakVelocity = 0.1
        #expect(rep.hasMotionEvidence)
        rep.rangeOfMotion = 0.035
        rep.peakVelocity = 0.219
        #expect(!rep.hasMotionEvidence)
        rep.peakVelocity = 0.22
        #expect(rep.hasMotionEvidence)
        rep.rangeOfMotion = 0.034
        #expect(!rep.hasMotionEvidence)
        rep.rangeOfMotion = .infinity
        rep.peakVelocity = .nan
        rep.rollRange = .infinity
        rep.elevationRange = 14.9
        #expect(!rep.hasMotionEvidence)
        rep.elevationRange = 15
        #expect(rep.hasMotionEvidence)
        rep.elevationRange = 0
        rep.rollRange = 15
        #expect(rep.hasMotionEvidence)
    }
}
