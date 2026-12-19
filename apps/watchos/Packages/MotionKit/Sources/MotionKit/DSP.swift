import Foundation

/// 二阶 Butterworth 双二阶滤波器（RBJ cookbook）。
public struct Biquad: Sendable {
    var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    public static func lowPass(cutoff: Double, sampleRate: Double, q: Double = 1 / 2.0.squareRoot()) -> Biquad {
        let fc = min(cutoff, sampleRate * 0.45)
        let w0 = 2 * Double.pi * fc / sampleRate
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let a0 = 1 + alpha
        return Biquad(b0: (1 - c) / 2 / a0, b1: (1 - c) / a0, b2: (1 - c) / 2 / a0,
                      a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    public static func highPass(cutoff: Double, sampleRate: Double, q: Double = 1 / 2.0.squareRoot()) -> Biquad {
        let fc = min(cutoff, sampleRate * 0.45)
        let w0 = 2 * Double.pi * fc / sampleRate
        let alpha = sin(w0) / (2 * q)
        let c = cos(w0)
        let a0 = 1 + alpha
        return Biquad(b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0,
                      a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    var dcGain: Double { (b0 + b1 + b2) / (1 + a1 + a2) }

    /// 以稳态初始化，避免起始瞬态。
    public mutating func reset(to value: Double) {
        x1 = value; x2 = value
        y1 = value * dcGain; y2 = y1
    }

    public mutating func process(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x
        y2 = y1; y1 = y
        return y
    }
}

public enum DSP {
    public static func filter(_ x: [Double], _ proto: Biquad) -> [Double] {
        guard let first = x.first else { return [] }
        var f = proto
        f.reset(to: first)
        return x.map { f.process($0) }
    }

    /// 前向-反向零相位滤波。
    public static func filtfilt(_ x: [Double], _ proto: Biquad) -> [Double] {
        Array(filter(Array(filter(x, proto).reversed()), proto).reversed())
    }

    public static func lowPass(_ x: [Double], cutoff: Double, fs: Double) -> [Double] {
        filtfilt(x, .lowPass(cutoff: cutoff, sampleRate: fs))
    }

    public static func highPass(_ x: [Double], cutoff: Double, fs: Double) -> [Double] {
        filtfilt(x, .highPass(cutoff: cutoff, sampleRate: fs))
    }

    /// 梯形积分，out[0] = 0。
    public static func cumtrapz(_ x: [Double], dt: Double) -> [Double] {
        guard !x.isEmpty else { return [] }
        var out = [Double](repeating: 0, count: x.count)
        for i in 1..<x.count { out[i] = out[i - 1] + (x[i] + x[i - 1]) * 0.5 * dt }
        return out
    }

    /// 减去首尾连线，使首尾都归零（零速/回位约束）。
    public static func pinEnds(_ x: [Double]) -> [Double] {
        let n = x.count
        guard n > 1 else { return x.map { _ in 0 } }
        let a = x[0], b = x[n - 1]
        return (0..<n).map { i in x[i] - (a + (b - a) * Double(i) / Double(n - 1)) }
    }

    public static func mean(_ x: [Double]) -> Double {
        x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count)
    }

    public static func std(_ x: [Double]) -> Double {
        guard x.count > 1 else { return 0 }
        let m = mean(x)
        return (x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count - 1)).squareRoot()
    }

    public static func percentile(_ x: [Double], _ p: Double) -> Double {
        guard !x.isEmpty else { return 0 }
        let s = x.sorted()
        let idx = Int((Double(s.count - 1) * p).rounded())
        return s[max(0, min(s.count - 1, idx))]
    }

    /// 居中滑动均方根。
    public static func movingRMS(_ x: [Double], window: Int) -> [Double] {
        let n = x.count
        guard n > 0 else { return [] }
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + x[i] * x[i] }
        let h = max(1, window / 2)
        return (0..<n).map { i in
            let lo = max(0, i - h), hi = min(n, i + h + 1)
            return ((prefix[hi] - prefix[lo]) / Double(hi - lo)).squareRoot()
        }
    }

    /// 峰值检测：显著性 + 最小间隔（按峰高优先保留）。
    public static func findPeaks(_ x: [Double], minDistance: Int, minProminence: Double, maxSearch: Int) -> [Int] {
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
            if x[i] - max(lmin, rmin) >= minProminence { good.append((i, x[i])) }
        }
        good.sort { $0.1 > $1.1 }
        var keep: [Int] = []
        for (i, _) in good where keep.allSatisfy({ abs($0 - i) >= minDistance }) { keep.append(i) }
        return keep.sorted()
    }

    /// 归一化自相关，返回在 [minLag, maxLag] 内第一个接近全局最大的局部峰。
    public static func autocorrelationPeak(_ x: [Double], minLag: Int, maxLag: Int) -> (lag: Int, value: Double)? {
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
            let d = (e1 * e2).squareRoot()
            r[lag] = d > 1e-12 ? s / d : 0
        }
        var peaks: [(Int, Double)] = []
        for lag in minLag...hiLag where r[lag] >= r[lag - 1] && r[lag] >= r[lag + 1] {
            peaks.append((lag, r[lag]))
        }
        guard let best = peaks.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return peaks.first(where: { $0.1 >= best.1 * 0.9 }) ?? best
    }

    /// Largest-Triangle-Three-Buckets 降采样，返回保留的下标。
    public static func lttb(_ y: [Double], threshold: Int) -> [Int] {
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
            for j in avgStart..<max(avgStart, avgEnd) { avgX += Double(j); avgY += y[j] }
            avgX /= Double(cnt); avgY /= Double(cnt)
            let rStart = Int(Double(i) * every) + 1
            let rEnd = Int(Double(i + 1) * every) + 1
            var maxArea = -1.0
            var next = rStart
            for j in rStart..<max(rStart + 1, rEnd) where j < n {
                let area = abs((Double(a) - avgX) * (y[j] - y[a]) - (Double(a) - Double(j)) * (avgY - y[a]))
                if area > maxArea { maxArea = area; next = j }
            }
            out.append(next)
            a = next
        }
        out.append(n - 1)
        return out
    }

    /// 均匀取 count 个点（用于存储单次动作曲线）。
    public static func resample<T>(_ x: [T], count: Int) -> [T] {
        guard x.count > count, count > 1 else { return x }
        return (0..<count).map { i in x[Int((Double(i) * Double(x.count - 1) / Double(count - 1)).rounded())] }
    }
}
