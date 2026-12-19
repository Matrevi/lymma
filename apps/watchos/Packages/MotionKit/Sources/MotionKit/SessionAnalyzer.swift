import Foundation

/// 整段会话的离线分析：自动分组 → 自动计次 → 每次动作的轨迹 / 行程 / 爆发 / 手腕角度 → 波形。
public enum SessionAnalyzer {
    public static func estimateSampleRate(_ samples: [MotionSample], fallback: Double) -> Double {
        guard samples.count > 10, let a = samples.first?.t, let b = samples.last?.t, b > a else { return fallback }
        return Double(samples.count - 1) / (b - a)
    }

    public static func analyze(samples: [MotionSample], meta: SessionMeta, waveformPoints: Int = 1200) -> SessionReport {
        let empty = SessionReport(meta: meta, analyzerVersion: SessionReport.analyzerVersion, analyzedAt: Date(),
                                  sets: [], totalReps: 0, totalHandTravel: 0, activeTime: 0,
                                  peakExplosiveness: 0, waveform: WaveformSeries())
        guard samples.count > 20 else { return empty }

        let fs = estimateSampleRate(samples, fallback: meta.sampleRate)
        let dt = 1 / fs
        let n = samples.count
        let d2w = FrameAlignment.attitudeIsDeviceToWorld(samples)

        // 世界系加速度：8 Hz 低通用于积分，3 Hz 用于主轴估计 / 计次
        let aw = samples.map { FrameAlignment.worldAcceleration($0, deviceToWorld: d2w) }
        let ax = aw.map(\.x), ay = aw.map(\.y), az = aw.map(\.z)
        let ax8 = DSP.lowPass(ax, cutoff: 8, fs: fs), ay8 = DSP.lowPass(ay, cutoff: 8, fs: fs), az8 = DSP.lowPass(az, cutoff: 8, fs: fs)
        let ax3 = DSP.lowPass(ax, cutoff: 3, fs: fs), ay3 = DSP.lowPass(ay, cutoff: 3, fs: fs), az3 = DSP.lowPass(az, cutoff: 3, fs: fs)
        let aw8 = (0..<n).map { Vec3(ax8[$0], ay8[$0], az8[$0]) }
        let aw3 = (0..<n).map { Vec3(ax3[$0], ay3[$0], az3[$0]) }

        let poses = samples.map { WristKinematics.pose($0, crownTowardHand: meta.crownTowardHand) }
        let elev = DSP.lowPass(poses.map(\.elevation), cutoff: 2, fs: fs)
        let roll = DSP.lowPass(unwrapDegrees(poses.map(\.roll)), cutoff: 2, fs: fs)
        let gyroDeg = samples.map { $0.rotationRate.length * 180 / .pi }

        let segments = SetSegmenter.segment(samples, sampleRate: fs)
        var sets: [SetReport] = []

        for seg in segments {
            let range = seg.start..<seg.end
            let axis = PCA.dominantAxis(Array(aw3[range]))

            // 主轴位移（双重积分 + 高通），带 1 秒边距以避开滤波瞬态
            let pad = Int(fs)
            let lo = max(0, seg.start - pad), hi = min(n, seg.end + pad)
            let aAx = (lo..<hi).map { aw3[$0].dot(axis) }
            let v = DSP.highPass(DSP.cumtrapz(aAx, dt: dt), cutoff: 0.2, fs: fs)
            let disp = DSP.highPass(DSP.cumtrapz(v, dt: dt), cutoff: 0.2, fs: fs)
            var dispFull = [Double](repeating: 0, count: n)
            for i in lo..<hi { dispFull[i] = disp[i - lo] }

            guard let det = RepDetector.detect(
                candidates: [(.displacement, dispFull), (.elevation, elev), (.roll, roll)],
                range: range, fs: fs
            ) else { continue }

            var reps: [RepReport] = []
            for (k, b) in det.reps.enumerated() {
                let r = b.start...b.end
                let rep = analyzeRep(index: k + 1, range: r, samples: samples, aw8: aw8, axis: axis,
                                     elev: elev, roll: roll, gyroDeg: gyroDeg, dt: dt)
                reps.append(rep)
            }
            guard !reps.isEmpty else { continue }

            let firstBest = reps.prefix(2).map(\.peakVelocity).max() ?? 0
            let loss = firstBest > 0 ? max(0, (firstBest - (reps.last?.peakVelocity ?? 0)) / firstBest * 100) : 0
            sets.append(SetReport(
                index: sets.count + 1,
                startTime: samples[seg.start].t, endTime: samples[seg.end - 1].t,
                signalKind: det.kind, period: det.period, axis: axis, reps: reps,
                velocityLossPercent: reps.count >= 3 ? loss : 0,
                averageRangeOfMotion: DSP.mean(reps.map(\.rangeOfMotion)),
                averagePeakVelocity: DSP.mean(reps.map(\.peakVelocity)),
                bestExplosiveness: reps.map(\.explosiveness).max() ?? 0
            ))
        }

        // 波形：以加速度模长做 LTTB 选点，各通道共用下标
        let accMag = samples.map { $0.userAcceleration.length }
        let idx = DSP.lttb(accMag, threshold: waveformPoints)
        var wf = WaveformSeries()
        wf.t = idx.map { samples[$0].t }
        wf.accX = idx.map { samples[$0].userAcceleration.x }
        wf.accY = idx.map { samples[$0].userAcceleration.y }
        wf.accZ = idx.map { samples[$0].userAcceleration.z }
        wf.accMag = idx.map { accMag[$0] }
        wf.gyroX = idx.map { samples[$0].rotationRate.x * 180 / .pi }
        wf.gyroY = idx.map { samples[$0].rotationRate.y * 180 / .pi }
        wf.gyroZ = idx.map { samples[$0].rotationRate.z * 180 / .pi }
        wf.gyroMag = idx.map { gyroDeg[$0] }
        wf.elevation = idx.map { elev[$0] }
        wf.roll = idx.map { roll[$0] }
        wf.heading = idx.map { poses[$0].heading }
        let att = idx.map { FrameAlignment.attitude(samples[$0], deviceToWorld: d2w) }
        wf.attRoll = att.map(\.roll)
        wf.attPitch = att.map(\.pitch)
        wf.attYaw = att.map(\.yaw)

        let allReps = sets.flatMap(\.reps)
        return SessionReport(
            meta: meta, analyzerVersion: SessionReport.analyzerVersion, analyzedAt: Date(),
            sets: sets, totalReps: allReps.count,
            totalHandTravel: allReps.reduce(0) { $0 + $1.pathLength },
            activeTime: sets.reduce(0) { $0 + $1.duration },
            peakExplosiveness: allReps.map(\.explosiveness).max() ?? 0,
            waveform: wf
        )
    }

    static func analyzeRep(index: Int, range r: ClosedRange<Int>, samples: [MotionSample], aw8: [Vec3], axis: Vec3,
                           elev: [Double], roll: [Double], gyroDeg: [Double], dt: Double) -> RepReport {
        let acc = Array(aw8[r])
        let (pos, vel) = TrajectoryReconstructor.reconstruct(worldAccel: acc, dt: dt, closeLoop: true)
        let pAx = pos.map { $0.dot(axis) }
        let vAx = vel.map { $0.dot(axis) }
        let aAx = acc.map { $0.dot(axis) }

        // 向心阶段 = 从起点到离起点最远处
        var top = 0
        for i in pAx.indices where abs(pAx[i] - pAx[0]) > abs(pAx[top] - pAx[0]) { top = i }
        top = max(1, top)
        let sign: Double = (pAx[top] - pAx[0]) >= 0 ? 1 : -1
        let conc = 0...top
        let vC = conc.map { vAx[$0] * sign }
        let aC = conc.map { aAx[$0] * sign }
        let gTerm = standardGravity * (axis * sign).z

        let peakV = vC.max() ?? 0
        let peakVIdx = vC.firstIndex(of: peakV) ?? 0
        let meanConc = DSP.mean(vC.map { max(0, $0) })
        let peakA = acc.map(\.length).max() ?? 0
        let peakAC = aC.max() ?? 0
        let peakACIdx = aC.firstIndex(of: peakAC) ?? 0
        let ttpA = max(0.05, Double(peakACIdx) * dt)
        let rfd = max(0, peakAC) / ttpA
        let power = conc.map { i in (aAx[i] * sign + gTerm) * vAx[i] * sign }.max() ?? 0

        var path = 0.0
        for i in 1..<max(1, pos.count) { path += (pos[i] - pos[i - 1]).length }

        let e = Array(elev[r]), ro = Array(roll[r])
        let score = min(100, max(0,
            50 * min(1, max(0, peakV) / 1.2) +
            30 * min(1, peakA / 15) +
            20 * min(1, rfd / 60)
        ))

        return RepReport(
            index: index,
            startTime: samples[r.lowerBound].t, endTime: samples[r.upperBound].t,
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
            trajectory: DSP.resample(pos, count: 80),
            velocityCurve: DSP.resample(vAx.map { $0 * sign }, count: 80),
            accelerationCurve: DSP.resample(aAx.map { $0 * sign }, count: 80)
        )
    }

    /// 角度解卷绕，避免 ±180° 跳变。
    static func unwrapDegrees(_ x: [Double]) -> [Double] {
        guard var prev = x.first else { return [] }
        var offset = 0.0
        var out = [prev]
        for v in x.dropFirst() {
            let d = v - prev
            if d > 180 { offset -= 360 } else if d < -180 { offset += 360 }
            out.append(v + offset)
            prev = v
        }
        return out
    }
}
