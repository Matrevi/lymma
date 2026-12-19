import Foundation

/// 训练结束后手表总结页用的数据：只在内存里，不写盘、不回传。
public struct WorkoutRecap: Equatable, Sendable {
    public var kind: SessionKind
    public var title: String
    public var duration: TimeInterval
    /// 力量：每组次数（空组不算）
    public var setReps: [Int]
    public var totalReps: Int
    public var distanceMeters: Double
    /// 跑步：每个分段的配速（秒 / 公里）
    public var splitPaces: [Double]
    public var averagePace: Double
    public var averageHeartRate: Double?
    /// 心率曲线（已去掉缺测，最多 `maxHeartPoints` 个点）
    public var heartSeries: [Double]
    public var targetMeters: Double?
    public var goalReached: Bool

    public static let maxHeartPoints = 40
    /// 不足这个长度的尾段不画（配速噪声太大）
    public static let minSplitMeters = 200.0

    public init(kind: SessionKind, title: String, duration: TimeInterval, setReps: [Int] = [], totalReps: Int = 0,
                distanceMeters: Double = 0, splitPaces: [Double] = [], averagePace: Double = 0,
                averageHeartRate: Double? = nil, heartSeries: [Double] = [],
                targetMeters: Double? = nil, goalReached: Bool = false) {
        self.kind = kind; self.title = title; self.duration = duration
        self.setReps = setReps; self.totalReps = totalReps
        self.distanceMeters = distanceMeters; self.splitPaces = splitPaces; self.averagePace = averagePace
        self.averageHeartRate = averageHeartRate; self.heartSeries = heartSeries
        self.targetMeters = targetMeters; self.goalReached = goalReached
    }

    /// 路线分段 → 配速（秒 / 公里）。丢弃不足 `minSplitMeters` 的尾段和无效配速。
    public static func splitPaces(from splits: [RouteSplit]) -> [Double] {
        splits.compactMap { sp in
            guard sp.meters >= minSplitMeters, sp.pace > 0, sp.pace.isFinite else { return nil }
            return sp.pace
        }
    }

    /// 心率序列：去掉 0、负数和非有限值（缺测不填零），再均匀抽样。
    public static func heartSeries(from heartRates: [Double], maxCount: Int = maxHeartPoints) -> [Double] {
        downsample(heartRates.filter { $0 > 0 && $0.isFinite }, maxCount: maxCount)
    }

    /// 均匀抽样到最多 `maxCount` 个点：保留首尾，不改变顺序，不插值。不超过上限时原样返回。
    public static func downsample(_ values: [Double], maxCount: Int) -> [Double] {
        guard maxCount >= 2, values.count > maxCount else { return values }
        let last = values.count - 1
        return (0..<maxCount).map { i in values[Int((Double(i) * Double(last) / Double(maxCount - 1)).rounded())] }
    }

    /// 有没有可画的图表。
    public var hasChart: Bool {
        kind == .motion ? !setReps.isEmpty : (!splitPaces.isEmpty || heartSeries.count >= 2)
    }
}
