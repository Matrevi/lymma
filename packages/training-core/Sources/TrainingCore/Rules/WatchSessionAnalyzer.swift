import Foundation

// MARK: - DSP & Kinematics Helpers (Aligned with Watch MotionKit)

private let watchStandardGravity = 9.80665

/// 二阶 Butterworth 双二阶滤波器（零相位 filtfilt，与 Watch MotionKit 算法一致）。
struct WatchBiquad: Sendable {
    var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    static func lowPass(cutoff: Double, sampleRate: Double, q: Double = 1 / 2.0.squareRoot()) -> WatchBiquad {
        let fc = min(cutoff, sampleRate * 0.45)
        let w0 = 2 * Double.pi * fc / sampleRate
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let a0 = 1 + alpha
        return WatchBiquad(
            b0: (1 - c) / 2 / a0,
            b1: (1 - c) / a0,
            b2: (1 - c) / 2 / a0,
            a1: -2 * c / a0,
            a2: (1 - alpha) / a0
        )
    }

    static func highPass(cutoff: Double, sampleRate: Double, q: Double = 1 / 2.0.squareRoot()) -> WatchBiquad {
        let fc = min(cutoff, sampleRate * 0.45)
        let w0 = 2 * Double.pi * fc / sampleRate
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let a0 = 1 + alpha
        return WatchBiquad(
            b0: (1 + c) / 2 / a0,
            b1: -(1 + c) / a0,
            b2: (1 + c) / 2 / a0,
            a1: -2 * c / a0,
            a2: (1 - alpha) / a0
        )
    }

    var dcGain: Double { (b0 + b1 + b2) / (1 + a1 + a2) }

    mutating func reset(to value: Double) {
        x1 = value
        x2 = value
        y1 = value * dcGain
        y2 = y1
    }

    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1
        x1 = x
        y2 = y1
        y1 = y
        return y
    }
}

enum WatchDSP {
    static func filter(_ x: [Double], _ proto: WatchBiquad) -> [Double] {
        guard let first = x.first else { return [] }
        var f = proto
        f.reset(to: first)
        return x.map { f.process($0) }
    }

    static func filtfilt(_ x: [Double], _ proto: WatchBiquad) -> [Double] {
        Array(filter(Array(filter(x, proto).reversed()), proto).reversed())
    }

    static func lowPass(_ x: [Double], cutoff: Double, fs: Double) -> [Double] {
        filtfilt(x, .lowPass(cutoff: cutoff, sampleRate: fs))
    }

    static func highPass(_ x: [Double], cutoff: Double, fs: Double) -> [Double] {
        filtfilt(x, .highPass(cutoff: cutoff, sampleRate: fs))
    }

    static func cumtrapz(_ x: [Double], dt: Double) -> [Double] {
        guard !x.isEmpty else { return [] }
        var out = [Double](repeating: 0, count: x.count)
        for i in 1..<x.count {
            out[i] = out[i - 1] + (x[i] + x[i - 1]) * 0.5 * dt
        }
        return out
    }

    static func pinEnds(_ x: [Double]) -> [Double] {
        let n = x.count
        guard n > 1 else { return x.map { _ in 0 } }
        let a = x[0], b = x[n - 1]
        return (0..<n).map { i in x[i] - (a + (b - a) * Double(i) / Double(n - 1)) }
    }

    static func mean(_ x: [Double]) -> Double {
        x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count)
    }

    static func percentile(_ x: [Double], _ p: Double) -> Double {
        guard !x.isEmpty else { return 0 }
        let s = x.sorted()
        let idx = Int((Double(s.count - 1) * p).rounded())
        return s[max(0, min(s.count - 1, idx))]
    }

    static func movingRMS(_ x: [Double], window: Int) -> [Double] {
        let n = x.count
        guard n > 0 else { return [] }
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + x[i] * x[i] }
        let half = max(1, window / 2)
        return (0..<n).map { i in
            let lo = max(0, i - half), hi = min(n, i + half + 1)
            return ((prefix[hi] - prefix[lo]) / Double(hi - lo)).squareRoot()
        }
    }

    static func findPeaks(_ x: [Double], minDistance: Int, minProminence: Double, maxSearch: Int) -> [Int] {
        let n = x.count
        guard n >= 3 else { return [] }
        var good: [(Int, Double)] = []
        for i in 1..<(n - 1) where x[i] > x[i - 1] && x[i] >= x[i + 1] {
            var lmin = x[i]
            var j = i - 1
            let lo = max(0, i - maxSearch)
            while j >= lo && x[j] <= x[i] { lmin = min(lmin, x[j]); j -= 1 }
            var rmin = x[i]
            j = i + 1
            let hi = min(n - 1, i + maxSearch)
            while j <= hi && x[j] <= x[i] { rmin = min(rmin, x[j]); j += 1 }
            if x[i] - max(lmin, rmin) >= minProminence {
                good.append((i, x[i]))
            }
        }
        good.sort { $0.1 > $1.1 }
        var keep: [Int] = []
        for (i, _) in good where keep.allSatisfy({ abs($0 - i) >= minDistance }) {
            keep.append(i)
        }
        return keep.sorted()
    }

    static func autocorrelationPeak(_ x: [Double], minLag: Int, maxLag: Int) -> (lag: Int, value: Double)? {
        let n = x.count
        let hiLag = min(maxLag, n - 2)
        guard minLag >= 1, hiLag > minLag else { return nil }
        let m = mean(x)
        let y = x.map { $0 - m }
        var r = [Double](repeating: 0, count: hiLag + 2)
        for lag in max(1, minLag - 1)...(hiLag + 1) where lag < n {
            var s = 0.0, e1 = 0.0, e2 = 0.0
            for i in 0..<(n - lag) {
                s += y[i] * y[i + lag]
                e1 += y[i] * y[i]
                e2 += y[i + lag] * y[i + lag]
            }
            let denom = (e1 * e2).squareRoot()
            r[lag] = denom > 1e-12 ? s / denom : 0
        }
        var peaks: [(Int, Double)] = []
        for lag in minLag...hiLag where r[lag] >= r[lag - 1] && r[lag] >= r[lag + 1] {
            peaks.append((lag, r[lag]))
        }
        guard let best = peaks.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return peaks.first(where: { $0.1 >= best.1 * 0.9 }) ?? best
    }

    static func lttb(_ y: [Double], threshold: Int) -> [Int] {
        let n = y.count
        guard threshold >= 3, n > threshold else { return Array(0..<n) }
        var out = [0]
        let every = Double(n - 2) / Double(threshold - 2)
        var a = 0
        for i in 0..<(threshold - 2) {
            let avgStart = Int(Double(i + 1) * every) + 1
            let avgEnd = min(n, Int(Double(i + 2) * every) + 1)
            var avgX = 0.0, avgY = 0.0
            let cnt = max(1, avgEnd - avgStart)
            for j in avgStart..<max(avgStart, avgEnd) {
                avgX += Double(j)
                avgY += y[j]
            }
            avgX /= Double(cnt)
            avgY /= Double(cnt)
            let rStart = Int(Double(i) * every) + 1
            let rEnd = Int(Double(i + 1) * every) + 1
            var maxArea = -1.0
            var next = rStart
            for j in rStart..<max(rStart + 1, rEnd) where j < n {
                let area = abs((Double(a) - avgX) * (y[j] - y[a]) - (Double(a) - Double(j)) * (avgY - y[a]))
                if area > maxArea {
                    maxArea = area
                    next = j
                }
            }
            out.append(next)
            a = next
        }
        out.append(n - 1)
        return out
    }

    static func resample<T>(_ x: [T], count: Int, interpolate: (T, T, Double) -> T) -> [T] {
        guard !x.isEmpty, count > 1, x.count != count else { return x }
        return (0..<count).map { i in
            let position = Double(i) * Double(x.count - 1) / Double(count - 1)
            let lower = Int(position)
            let upper = min(lower + 1, x.count - 1)
            return interpolate(x[lower], x[upper], position - Double(lower))
        }
    }
}

private enum WatchPCA {
    static func dominantAxis(_ vs: [WatchVec3]) -> WatchVec3 {
        guard !vs.isEmpty else { return WatchVec3(0, 0, 1) }
        var c = [[Double]](repeating: [0, 0, 0], count: 3)
        let n = Double(vs.count)
        let meanVec = vs.reduce(WatchVec3.zero, +) / n
        for v in vs {
            let d = v - meanVec
            let a = [d.x, d.y, d.z]
            for i in 0..<3 {
                for j in 0..<3 {
                    c[i][j] += a[i] * a[j]
                }
            }
        }
        var e = WatchVec3(0.3, 0.3, 0.9).normalized
        for _ in 0..<60 {
            let next = WatchVec3(
                c[0][0] * e.x + c[0][1] * e.y + c[0][2] * e.z,
                c[1][0] * e.x + c[1][1] * e.y + c[1][2] * e.z,
                c[2][0] * e.x + c[2][1] * e.y + c[2][2] * e.z
            )
            let normalized = next.normalized
            if normalized == .zero { break }
            e = normalized
        }
        if abs(e.z) > 0.3, e.z < 0 { e = -e }
        return e
    }
}

public enum WatchFrameAlignment {
    public static func attitudeIsDeviceToWorld(_ samples: [WatchMotionSample]) -> Bool {
        guard !samples.isEmpty else { return true }
        var direct = 0.0, conj = 0.0
        let step = max(1, samples.count / 500)
        for i in stride(from: 0, to: samples.count, by: step) {
            let s = samples[i]
            direct += s.attitude.rotate(s.gravity).z
            conj += s.attitude.conjugate.rotate(s.gravity).z
        }
        return direct <= conj
    }

    public static func worldAcceleration(_ sample: WatchMotionSample, deviceToWorld: Bool) -> WatchVec3 {
        let q = deviceToWorld ? sample.attitude : sample.attitude.conjugate
        return q.rotate(sample.userAcceleration) * watchStandardGravity
    }

    public static func attitude(_ sample: WatchMotionSample, deviceToWorld: Bool) -> WatchAttitudeAngles {
        let q = (deviceToWorld ? sample.attitude : sample.attitude.conjugate).normalized
        let r = atan2(2 * (q.w * q.x + q.y * q.z), 1 - 2 * (q.x * q.x + q.y * q.y))
        let p = asin(max(-1, min(1, 2 * (q.w * q.y - q.z * q.x))))
        let y = atan2(2 * (q.w * q.z + q.x * q.y), 1 - 2 * (q.y * q.y + q.z * q.z))
        let deg = 180.0 / Double.pi
        return WatchAttitudeAngles(roll: r * deg, pitch: p * deg, yaw: y * deg)
    }
}

// MARK: - Report Models

public enum WatchRepSignalKind: String, Codable, Sendable {
    case displacement = "手部位移"
    case elevation = "前臂角度"
    case roll = "腕部旋转"
}

public struct WatchRepReport: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { index }
    public var index: Int
    public var startTime: Double
    public var endTime: Double
    public var rangeOfMotion: Double
    public var pathLength: Double
    public var peakVelocity: Double
    public var meanConcentricVelocity: Double
    public var peakAcceleration: Double
    public var rateOfForce: Double
    public var timeToPeakVelocity: Double
    public var peakAngularVelocity: Double
    public var peakPowerPerKg: Double
    public var elevationRange: Double
    public var rollRange: Double
    public var explosiveness: Double
    public var trajectory: [WatchVec3]
    public var velocityCurve: [Double]
    public var accelerationCurve: [Double]

    public var duration: Double { endTime - startTime }

    /// 周期性只说明重复。用原有轨迹和角度字段核对幅度，旧报告也能逐次复核。
    public var hasMotionEvidence: Bool {
        // 参照表端休息时的 0.22 m/s 抗晃阈值。1 Hz 与 2 Hz 正弦峰谷行程约为 7 cm 与 3.5 cm。
        // 慢动作可单凭行程通过。旋转门槛由 0.06 g 活动起点和 0.5 秒最短周期折算。
        let travel = rangeOfMotion.isFinite && rangeOfMotion >= 0.07
        let shortTravel = rangeOfMotion.isFinite && rangeOfMotion >= 0.035
            && peakVelocity.isFinite && peakVelocity >= 0.22
        let rotation = (elevationRange.isFinite && elevationRange >= 15) || (rollRange.isFinite && rollRange >= 15)
        return travel || shortTravel || rotation
    }

    public init(
        index: Int,
        startTime: Double,
        endTime: Double,
        rangeOfMotion: Double,
        pathLength: Double,
        peakVelocity: Double,
        meanConcentricVelocity: Double,
        peakAcceleration: Double,
        rateOfForce: Double,
        timeToPeakVelocity: Double,
        peakAngularVelocity: Double,
        peakPowerPerKg: Double,
        elevationRange: Double,
        rollRange: Double,
        explosiveness: Double,
        trajectory: [WatchVec3],
        velocityCurve: [Double],
        accelerationCurve: [Double]
    ) {
        self.index = index
        self.startTime = startTime
        self.endTime = endTime
        self.rangeOfMotion = rangeOfMotion
        self.pathLength = pathLength
        self.peakVelocity = peakVelocity
        self.meanConcentricVelocity = meanConcentricVelocity
        self.peakAcceleration = peakAcceleration
        self.rateOfForce = rateOfForce
        self.timeToPeakVelocity = timeToPeakVelocity
        self.peakAngularVelocity = peakAngularVelocity
        self.peakPowerPerKg = peakPowerPerKg
        self.elevationRange = elevationRange
        self.rollRange = rollRange
        self.explosiveness = explosiveness
        self.trajectory = trajectory
        self.velocityCurve = velocityCurve
        self.accelerationCurve = accelerationCurve
    }
}

public struct WatchSetReport: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { index }
    public var index: Int
    public var startTime: Double
    public var endTime: Double
    public var signalKind: WatchRepSignalKind
    public var period: Double
    public var axis: WatchVec3
    public var reps: [WatchRepReport]
    public var velocityLossPercent: Double
    public var averageRangeOfMotion: Double
    public var averagePeakVelocity: Double
    public var bestExplosiveness: Double

    public var duration: Double { endTime - startTime }

    public init(
        index: Int,
        startTime: Double,
        endTime: Double,
        signalKind: WatchRepSignalKind,
        period: Double,
        axis: WatchVec3,
        reps: [WatchRepReport],
        velocityLossPercent: Double,
        averageRangeOfMotion: Double,
        averagePeakVelocity: Double,
        bestExplosiveness: Double
    ) {
        self.index = index
        self.startTime = startTime
        self.endTime = endTime
        self.signalKind = signalKind
        self.period = period
        self.axis = axis
        self.reps = reps
        self.velocityLossPercent = velocityLossPercent
        self.averageRangeOfMotion = averageRangeOfMotion
        self.averagePeakVelocity = averagePeakVelocity
        self.bestExplosiveness = bestExplosiveness
    }
}

public struct WatchWaveformSeries: Codable, Hashable, Sendable {
    public var t: [Double] = []
    public var accX: [Double] = [], accY: [Double] = [], accZ: [Double] = [], accMag: [Double] = []
    public var gyroX: [Double] = [], gyroY: [Double] = [], gyroZ: [Double] = [], gyroMag: [Double] = []
    public var elevation: [Double] = [], roll: [Double] = [], heading: [Double] = []
    public var attRoll: [Double] = [], attPitch: [Double] = [], attYaw: [Double] = []

    public init() {}
}

public struct WatchSessionReport: Codable, Hashable, Sendable, Identifiable {
    public static let analyzerVersion = 3

    public var id: UUID { meta.id }
    public var meta: WatchSessionMeta
    public var analyzerVersion: Int
    public var analyzedAt: Date
    public var sets: [WatchSetReport]
    public var totalReps: Int
    public var totalHandTravel: Double
    public var activeTime: Double
    public var peakExplosiveness: Double
    public var waveform: WatchWaveformSeries
    /// v3 起记录因运动幅度不足而排除的周期数。旧报告或没有候选周期时为空。
    public var rejectedMotionCount: Int?

    public init(
        meta: WatchSessionMeta,
        analyzerVersion: Int = WatchSessionReport.analyzerVersion,
        analyzedAt: Date,
        sets: [WatchSetReport],
        totalReps: Int,
        totalHandTravel: Double,
        activeTime: Double,
        peakExplosiveness: Double,
        waveform: WatchWaveformSeries,
        rejectedMotionCount: Int? = nil
    ) {
        self.meta = meta
        self.analyzerVersion = analyzerVersion
        self.analyzedAt = analyzedAt
        self.sets = sets
        self.totalReps = totalReps
        self.totalHandTravel = totalHandTravel
        self.activeTime = activeTime
        self.peakExplosiveness = peakExplosiveness
        self.waveform = waveform
        self.rejectedMotionCount = rejectedMotionCount
    }
}

// MARK: - Session Analyzer

/// 整段 Watch 动作数据离线/实时分析器。在 MotionKit 候选周期基础上核对运动幅度。
public enum WatchSessionAnalyzer {
    public static func estimateSampleRate(_ samples: [WatchMotionSample], fallback: Double) -> Double {
        guard samples.count > 10, let a = samples.first?.t, let b = samples.last?.t, b > a else {
            return fallback > 0 ? fallback : WatchLiveLink.streamRate
        }
        return Double(samples.count - 1) / (b - a)
    }

    public static func analyze(
        samples: [WatchMotionSample],
        meta: WatchSessionMeta,
        waveformPoints: Int = 1200,
        analyzedAt: Date = Date()
    ) -> WatchSessionReport {
        let empty = WatchSessionReport(
            meta: meta,
            analyzerVersion: WatchSessionReport.analyzerVersion,
            analyzedAt: analyzedAt,
            sets: [],
            totalReps: 0,
            totalHandTravel: 0,
            activeTime: 0,
            peakExplosiveness: 0,
            waveform: WatchWaveformSeries()
        )
        guard samples.count > 20 else { return empty }

        let fs = estimateSampleRate(samples, fallback: meta.sampleRate)
        let dt = 1.0 / fs
        let n = samples.count
        let d2w = WatchFrameAlignment.attitudeIsDeviceToWorld(samples)

        let aw = samples.map { WatchFrameAlignment.worldAcceleration($0, deviceToWorld: d2w) }
        let ax = aw.map(\.x), ay = aw.map(\.y), az = aw.map(\.z)
        let ax8 = WatchDSP.lowPass(ax, cutoff: 8, fs: fs)
        let ay8 = WatchDSP.lowPass(ay, cutoff: 8, fs: fs)
        let az8 = WatchDSP.lowPass(az, cutoff: 8, fs: fs)
        let ax3 = WatchDSP.lowPass(ax, cutoff: 3, fs: fs)
        let ay3 = WatchDSP.lowPass(ay, cutoff: 3, fs: fs)
        let az3 = WatchDSP.lowPass(az, cutoff: 3, fs: fs)

        let aw8 = (0..<n).map { WatchVec3(ax8[$0], ay8[$0], az8[$0]) }
        let aw3 = (0..<n).map { WatchVec3(ax3[$0], ay3[$0], az3[$0]) }

        let poses = samples.map { WatchWristKinematics.pose($0, crownTowardHand: meta.crownTowardHand) }
        let elev = WatchDSP.lowPass(poses.map(\.elevation), cutoff: 2, fs: fs)
        let roll = WatchDSP.lowPass(unwrapDegrees(poses.map(\.roll)), cutoff: 2, fs: fs)
        let gyroDeg = samples.map { $0.rotationRate.length * 180.0 / .pi }

        let segments = segmentSets(samples, sampleRate: fs)
        var sets: [WatchSetReport] = []
        var candidateCount = 0

        for seg in segments {
            let range = seg.start..<seg.end
            let axis = WatchPCA.dominantAxis(Array(aw3[range]))

            let pad = Int(fs)
            let lo = max(0, seg.start - pad), hi = min(n, seg.end + pad)
            let aAx = (lo..<hi).map { aw3[$0].dot(axis) }
            let v = WatchDSP.highPass(WatchDSP.cumtrapz(aAx, dt: dt), cutoff: 0.2, fs: fs)
            let disp = WatchDSP.highPass(WatchDSP.cumtrapz(v, dt: dt), cutoff: 0.2, fs: fs)
            var dispFull = [Double](repeating: 0, count: n)
            for i in lo..<hi { dispFull[i] = disp[i - lo] }

            guard let detection = detectReps(
                candidates: [(.displacement, dispFull), (.elevation, elev), (.roll, roll)],
                range: range,
                fs: fs
            ) else {
                continue
            }

            candidateCount += detection.reps.count
            var reps: [WatchRepReport] = []
            for boundary in detection.reps {
                let rep = analyzeRep(
                    index: reps.count + 1,
                    range: boundary.start...boundary.end,
                    samples: samples,
                    aw8: aw8,
                    axis: axis,
                    elev: elev,
                    roll: roll,
                    gyroDeg: gyroDeg,
                    dt: dt
                )
                if rep.hasMotionEvidence { reps.append(rep) }
            }
            guard !reps.isEmpty else { continue }

            let firstBest = reps.prefix(2).map(\.peakVelocity).max() ?? 0
            let loss = firstBest > 0 ? max(0, (firstBest - (reps.last?.peakVelocity ?? 0)) / firstBest * 100.0) : 0
            sets.append(WatchSetReport(
                index: sets.count + 1,
                startTime: samples[seg.start].t,
                endTime: samples[seg.end - 1].t,
                signalKind: detection.kind,
                period: detection.period,
                axis: axis,
                reps: reps,
                velocityLossPercent: reps.count >= 3 ? loss : 0,
                averageRangeOfMotion: WatchDSP.mean(reps.map(\.rangeOfMotion)),
                averagePeakVelocity: WatchDSP.mean(reps.map(\.peakVelocity)),
                bestExplosiveness: reps.map(\.explosiveness).max() ?? 0
            ))
        }

        let accMag = samples.map { $0.userAcceleration.length }
        let idx = WatchDSP.lttb(accMag, threshold: waveformPoints)
        var wf = WatchWaveformSeries()
        wf.t = idx.map { samples[$0].t }
        wf.accX = idx.map { samples[$0].userAcceleration.x }
        wf.accY = idx.map { samples[$0].userAcceleration.y }
        wf.accZ = idx.map { samples[$0].userAcceleration.z }
        wf.accMag = idx.map { accMag[$0] }
        wf.gyroX = idx.map { samples[$0].rotationRate.x * 180.0 / .pi }
        wf.gyroY = idx.map { samples[$0].rotationRate.y * 180.0 / .pi }
        wf.gyroZ = idx.map { samples[$0].rotationRate.z * 180.0 / .pi }
        wf.gyroMag = idx.map { gyroDeg[$0] }
        wf.elevation = idx.map { elev[$0] }
        wf.roll = idx.map { roll[$0] }
        wf.heading = idx.map { poses[$0].heading }
        let att = idx.map { WatchFrameAlignment.attitude(samples[$0], deviceToWorld: d2w) }
        wf.attRoll = att.map(\.roll)
        wf.attPitch = att.map(\.pitch)
        wf.attYaw = att.map(\.yaw)

        let allReps = sets.flatMap(\.reps)
        return WatchSessionReport(
            meta: meta,
            analyzerVersion: WatchSessionReport.analyzerVersion,
            analyzedAt: analyzedAt,
            sets: sets,
            totalReps: allReps.count,
            totalHandTravel: allReps.reduce(0) { $0 + $1.pathLength },
            activeTime: sets.reduce(0) { $0 + $1.duration },
            peakExplosiveness: allReps.map(\.explosiveness).max() ?? 0,
            waveform: wf,
            rejectedMotionCount: candidateCount > 0 ? candidateCount - allReps.count : nil
        )
    }

    // MARK: Private Segmentation / Rep Detection / Reconstruction

    private struct ActivitySegment {
        var start: Int
        var end: Int
    }

    private struct RepBoundary {
        var start: Int
        var peak: Int
        var end: Int
    }

    private struct RepDetection {
        var kind: WatchRepSignalKind
        var period: Double
        var reps: [RepBoundary]
    }

    private static func segmentSets(_ samples: [WatchMotionSample], sampleRate fs: Double) -> [ActivitySegment] {
        guard samples.count > 2 else { return [] }
        let onThreshold = 0.06
        let offThreshold = 0.03
        let window = 1.0
        let minSetDuration = 4.0
        let mergeGap = 2.5
        let gyroWeight = 0.05

        let energy = samples.map { s -> Double in
            let a = s.userAcceleration.length
            let w = s.rotationRate.length * gyroWeight
            return (a * a + w * w).squareRoot()
        }
        let rms = WatchDSP.movingRMS(energy, window: Int(window * fs))
        var raw: [ActivitySegment] = []
        var active = false
        var start = 0
        for i in 0..<rms.count {
            if !active, rms[i] > onThreshold {
                active = true
                start = i
            } else if active, rms[i] < offThreshold {
                active = false
                raw.append(ActivitySegment(start: start, end: i))
            }
        }
        if active {
            raw.append(ActivitySegment(start: start, end: rms.count))
        }

        var merged: [ActivitySegment] = []
        let gap = Int(mergeGap * fs)
        for seg in raw {
            if let last = merged.last, seg.start - last.end < gap {
                merged[merged.count - 1].end = seg.end
            } else {
                merged.append(seg)
            }
        }
        let minLen = Int(minSetDuration * fs)
        return merged.filter { $0.end - $0.start >= minLen }
    }

    private static func detectReps(
        candidates: [(WatchRepSignalKind, [Double])],
        range: Range<Int>,
        fs: Double
    ) -> RepDetection? {
        guard range.count > Int(fs) else { return nil }
        let decim = max(1, Int(fs / 25))
        let fsD = fs / Double(decim)

        var best: (kind: WatchRepSignalKind, sig: [Double], lag: Int, score: Double)?
        for (kind, full) in candidates {
            let slice = Array(full[range])
            let m = WatchDSP.mean(slice)
            let centered = slice.map { $0 - m }
            let ds = stride(from: 0, to: centered.count, by: decim).map { centered[$0] }
            let minLag = max(2, Int(0.5 * fsD))
            let maxLag = min(Int(8 * fsD), ds.count / 2)
            guard let ac = WatchDSP.autocorrelationPeak(ds, minLag: minLag, maxLag: maxLag) else { continue }
            let score = ac.value + (kind == .displacement ? 0.05 : 0)
            if best == nil || score > best!.score {
                best = (kind, centered, ac.lag * decim, score)
            }
        }

        let fallback: (WatchRepSignalKind, [Double])? = candidates.first.map { ($0.0, Array($0.1[range])) }
        let kind: WatchRepSignalKind
        let sig: [Double]
        let periodSamples: Int
        if let b = best, b.score > 0.35 {
            kind = b.kind
            sig = b.sig
            periodSamples = b.lag
        } else if let f = fallback {
            let m = WatchDSP.mean(f.1)
            kind = f.0
            sig = f.1.map { $0 - m }
            periodSamples = Int(2 * fs)
        } else {
            return nil
        }

        let p95 = WatchDSP.percentile(sig, 0.95)
        let p5 = WatchDSP.percentile(sig, 0.05)
        let amp = p95 - p5
        guard amp > 1e-6 else { return nil }

        let peaks = WatchDSP.findPeaks(
            sig,
            minDistance: max(1, Int(Double(periodSamples) * 0.55)),
            minProminence: amp * 0.3,
            maxSearch: periodSamples * 2
        )
        guard !peaks.isEmpty else {
            return RepDetection(kind: kind, period: Double(periodSamples) / fs, reps: [])
        }

        func argmin(_ lo: Int, _ hi: Int) -> Int {
            let a = max(0, lo), b = min(sig.count - 1, hi)
            guard a <= b else { return max(0, min(sig.count - 1, lo)) }
            var idx = a
            for i in a...b where sig[i] < sig[idx] { idx = i }
            return idx
        }

        var reps: [RepBoundary] = []
        for (k, p) in peaks.enumerated() {
            let lo = k > 0 ? peaks[k - 1] : p - periodSamples
            let hi = k + 1 < peaks.count ? peaks[k + 1] : p + periodSamples
            let s = argmin(lo, p), e = argmin(p, hi)
            guard e - s > Int(0.25 * fs) else { continue }
            reps.append(RepBoundary(start: range.lowerBound + s, peak: range.lowerBound + p, end: range.lowerBound + e))
        }
        return RepDetection(kind: kind, period: Double(periodSamples) / fs, reps: reps)
    }

    private static func reconstructTrajectory(
        worldAccel a: [WatchVec3],
        dt: Double
    ) -> (position: [WatchVec3], velocity: [WatchVec3]) {
        guard a.count > 1 else {
            return (a.map { _ in .zero }, a.map { _ in .zero })
        }
        func axis(_ comp: [Double]) -> ([Double], [Double]) {
            let v = WatchDSP.pinEnds(WatchDSP.cumtrapz(comp, dt: dt))
            let p = WatchDSP.pinEnds(WatchDSP.cumtrapz(v, dt: dt))
            return (p, v)
        }
        let (px, vx) = axis(a.map(\.x))
        let (py, vy) = axis(a.map(\.y))
        let (pz, vz) = axis(a.map(\.z))
        let pos = (0..<a.count).map { WatchVec3(px[$0], py[$0], pz[$0]) }
        let vel = (0..<a.count).map { WatchVec3(vx[$0], vy[$0], vz[$0]) }
        return (pos, vel)
    }

    private static func analyzeRep(
        index: Int,
        range r: ClosedRange<Int>,
        samples: [WatchMotionSample],
        aw8: [WatchVec3],
        axis: WatchVec3,
        elev: [Double],
        roll: [Double],
        gyroDeg: [Double],
        dt: Double
    ) -> WatchRepReport {
        let acc = Array(aw8[r])
        let (pos, vel) = reconstructTrajectory(worldAccel: acc, dt: dt)
        let pAx = pos.map { $0.dot(axis) }
        let vAx = vel.map { $0.dot(axis) }
        let aAx = acc.map { $0.dot(axis) }

        var top = 0
        for i in pAx.indices where abs(pAx[i] - pAx[0]) > abs(pAx[top] - pAx[0]) { top = i }
        top = max(1, top)
        let sign: Double = (pAx[top] - pAx[0]) >= 0 ? 1 : -1
        let conc = 0...top
        let vC = conc.map { vAx[$0] * sign }
        let aC = conc.map { aAx[$0] * sign }
        let gTerm = watchStandardGravity * (axis * sign).z

        let peakV = vC.max() ?? 0
        let peakVIdx = vC.firstIndex(of: peakV) ?? 0
        let meanConc = WatchDSP.mean(vC.map { max(0, $0) })
        let peakA = acc.map(\.length).max() ?? 0
        let peakAC = aC.max() ?? 0
        let peakACIdx = aC.firstIndex(of: peakAC) ?? 0
        let ttpA = max(0.05, Double(peakACIdx) * dt)
        let rfd = max(0, peakAC) / ttpA
        let power = conc.map { i in (aAx[i] * sign + gTerm) * vAx[i] * sign }.max() ?? 0

        var path = 0.0
        for i in 1..<max(1, pos.count) {
            path += (pos[i] - pos[i - 1]).length
        }

        let e = Array(elev[r]), ro = Array(roll[r])
        let score = min(100.0, max(0.0,
            50.0 * min(1.0, max(0.0, peakV) / 1.2) +
            30.0 * min(1.0, peakA / 15.0) +
            20.0 * min(1.0, rfd / 60.0)
        ))

        return WatchRepReport(
            index: index,
            startTime: samples[r.lowerBound].t,
            endTime: samples[r.upperBound].t,
            rangeOfMotion: (pAx.max() ?? 0) - (pAx.min() ?? 0),
            pathLength: path,
            peakVelocity: max(0, peakV),
            meanConcentricVelocity: meanConc,
            peakAcceleration: peakA,
            rateOfForce: rfd,
            timeToPeakVelocity: Double(peakVIdx) * dt,
            peakAngularVelocity: gyroDeg[r].max() ?? 0,
            peakPowerPerKg: max(0, power),
            elevationRange: (e.max() ?? 0) - (e.min() ?? 0),
            rollRange: (ro.max() ?? 0) - (ro.min() ?? 0),
            explosiveness: score,
            trajectory: WatchDSP.resample(pos, count: 80) { $0 + ($1 - $0) * $2 },
            velocityCurve: WatchDSP.resample(vAx.map { $0 * sign }, count: 80) { $0 + ($1 - $0) * $2 },
            accelerationCurve: WatchDSP.resample(aAx.map { $0 * sign }, count: 80) { $0 + ($1 - $0) * $2 }
        )
    }

    private static func unwrapDegrees(_ values: [Double]) -> [Double] {
        guard var prev = values.first else { return [] }
        var offset = 0.0
        var out = [prev]
        for v in values.dropFirst() {
            let d = v - prev
            if d > 180.0 { offset -= 360.0 }
            else if d < -180.0 { offset += 360.0 }
            out.append(v + offset)
            prev = v
        }
        return out
    }
}
