import Foundation

/// 单次动作分析结果。
public struct RepReport: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { index }
    public var index: Int
    public var startTime: Double
    public var endTime: Double
    /// 行程（m）：沿主运动轴的最大位移
    public var rangeOfMotion: Double
    /// 手部轨迹总长（m）
    public var pathLength: Double
    /// 峰值速度（m/s，主轴）
    public var peakVelocity: Double
    /// 向心阶段平均速度（m/s）
    public var meanConcentricVelocity: Double
    /// 峰值加速度（m/s²）
    public var peakAcceleration: Double
    /// 爆发率（m/s³）：峰值加速度 / 达到峰值的用时
    public var rateOfForce: Double
    /// 达到峰值速度的用时（s）
    public var timeToPeakVelocity: Double
    /// 峰值角速度（°/s）
    public var peakAngularVelocity: Double
    /// 每公斤峰值功率（W/kg）
    public var peakPowerPerKg: Double
    /// 前臂抬角变化范围（°）
    public var elevationRange: Double
    /// 腕部旋转变化范围（°）
    public var rollRange: Double
    /// 爆发力评分 0~100
    public var explosiveness: Double
    /// 还原轨迹（m，世界系，起点为原点）
    public var trajectory: [Vec3]
    /// 主轴速度曲线（m/s）
    public var velocityCurve: [Double]
    /// 主轴加速度曲线（m/s²）
    public var accelerationCurve: [Double]

    public var duration: Double { endTime - startTime }
}

/// 一组动作的分析结果。
public struct SetReport: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { index }
    public var index: Int
    public var startTime: Double
    public var endTime: Double
    public var signalKind: RepSignalKind
    public var period: Double
    public var axis: Vec3
    public var reps: [RepReport]
    /// 速度损失（%）：最佳前两次 vs 最后一次，常用于基于速度的训练（VBT）判断疲劳
    public var velocityLossPercent: Double
    public var averageRangeOfMotion: Double
    public var averagePeakVelocity: Double
    public var bestExplosiveness: Double

    public var duration: Double { endTime - startTime }
}

/// 降采样后的整段波形，用于绘图。
public struct WaveformSeries: Codable, Hashable, Sendable {
    public var t: [Double] = []
    public var accX: [Double] = [], accY: [Double] = [], accZ: [Double] = [], accMag: [Double] = []
    public var gyroX: [Double] = [], gyroY: [Double] = [], gyroZ: [Double] = [], gyroMag: [Double] = []
    public var elevation: [Double] = [], roll: [Double] = [], heading: [Double] = []
    /// 设备姿态欧拉角（°）
    public var attRoll: [Double] = [], attPitch: [Double] = [], attYaw: [Double] = []
    public init() {}
}

public struct SessionReport: Codable, Hashable, Sendable, Identifiable {
    public static let analyzerVersion = 2

    public var id: UUID { meta.id }
    public var meta: SessionMeta
    public var analyzerVersion: Int
    public var analyzedAt: Date
    public var sets: [SetReport]
    public var totalReps: Int
    /// 手部总行程（m）：所有动作轨迹长度之和
    public var totalHandTravel: Double
    /// 有效运动时长（s）
    public var activeTime: Double
    public var peakExplosiveness: Double
    public var waveform: WaveformSeries
}
