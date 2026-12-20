import Foundation
import TrainingCore

/// 体征与活动能量读数来源标识（严格区分用户手工录入与 Apple 健康，绝不混同）。
enum BodyMetricSource: String, Codable, Sendable, Equatable {
    case manual
    case healthKit
}

/// 本机按公历日（`YYYY-MM-DD`）保存的手工体征与消耗记录（缺测字段保持 `nil`）。
struct StoredBodyMetricRecord: Sendable, Codable, Equatable {
    let localDate: String
    var weightKg: Double?
    var bodyFatPercent: Double?
    var activeEnergyKcal: Double?
    var updatedAt: Date

    init(
        localDate: String,
        weightKg: Double? = nil,
        bodyFatPercent: Double? = nil,
        activeEnergyKcal: Double? = nil,
        updatedAt: Date = .now
    ) {
        self.localDate = localDate
        self.weightKg = weightKg
        self.bodyFatPercent = bodyFatPercent
        self.activeEnergyKcal = activeEnergyKcal
        self.updatedAt = updatedAt
    }

    var isEmpty: Bool {
        weightKg == nil && bodyFatPercent == nil && activeEnergyKcal == nil
    }
}

/// 从 HealthKit 读取的单日扩展体征与恢复线索（任一项无授权或无样本均为 `nil`）。
struct ExtendedHealthDaySample: Sendable, Codable, Equatable {
    let localDate: String
    let activeEnergyKcal: Double?
    let weightKg: Double?
    let bodyFatPercent: Double?
    let restingHeartRateBPM: Double?
    let hrvSDNNMs: Double?
    let sleepMinutes: Int?
    let steps: Int?

    init(
        localDate: String,
        activeEnergyKcal: Double? = nil,
        weightKg: Double? = nil,
        bodyFatPercent: Double? = nil,
        restingHeartRateBPM: Double? = nil,
        hrvSDNNMs: Double? = nil,
        sleepMinutes: Int? = nil,
        steps: Int? = nil
    ) {
        self.localDate = localDate
        self.activeEnergyKcal = activeEnergyKcal
        self.weightKg = weightKg
        self.bodyFatPercent = bodyFatPercent
        self.restingHeartRateBPM = restingHeartRateBPM
        self.hrvSDNNMs = hrvSDNNMs
        self.sleepMinutes = sleepMinutes
        self.steps = steps
    }
}

/// 首页今日活动能量消耗读数快照（无来源时 `activeEnergyKcal == nil`，界面展示「—」）。
struct DailyEnergyReadingSnapshot: Sendable, Codable, Equatable {
    let localDate: String
    let activeEnergyKcal: Double?
    let source: BodyMetricSource?
}

/// 手工体征与消耗本地存储契约（PB → PF）。
protocol PhoneBodyMetricsStore: Sendable {
    func record(for localDate: String) async throws(TrainingFailure) -> StoredBodyMetricRecord?
    func allRecords() async throws(TrainingFailure) -> [StoredBodyMetricRecord]
    func availableBodyMeasurements(timeZone: TimeZone) async -> [DailyBodyMetricInput]
    @discardableResult
    func saveWeight(_ weightKg: Double?, for localDate: String) async throws(TrainingFailure) -> StoredBodyMetricRecord?
    @discardableResult
    func saveBodyFatPercent(_ bodyFatPercent: Double?, for localDate: String) async throws(TrainingFailure) -> StoredBodyMetricRecord?
    @discardableResult
    func saveActiveEnergyKcal(_ kcal: Double?, for localDate: String) async throws(TrainingFailure) -> StoredBodyMetricRecord?
    func clearRecord(for localDate: String) async throws(TrainingFailure)
}

extension PhoneBodyMetricsStore {
    func availableBodyMeasurements(timeZone: TimeZone) async -> [DailyBodyMetricInput] { [] }
}

/// 手表运动数据与手机训练记录驱动 iPhone 端数字人分身（墨驰）的统一增强快照（PB-P5）。
struct AvatarEnhancementSnapshot: Sendable, Codable, Equatable {
    let localDate: String
    let roomMoment: MochiRoomMomentDecision
    let growth: AvatarGrowthSnapshot
    let muscleZoneLevels48h: [AvatarMuscleZone: MuscleLoadLevel]
    let muscleZoneSets7d: [MuscleZoneSetCount]
    let watchSessionsTodayCount: Int
    let watchActiveMinutesToday: Int
    let watchBoostXP7d: Int
    let enhancementHeadline: String
}

/// 跨源运动趋势、首页能量与六维身体摘要聚合契约（PB → PF）。
protocol PhoneTrainingAnalytics: Sendable {
    func trends(
        today: Date,
        windowDays: Int,
        timeZone: TimeZone
    ) async throws(TrainingFailure) -> TrainingTrendsSnapshot
    func todayEnergy(for date: Date, timeZone: TimeZone) async throws(TrainingFailure) -> DailyEnergyReadingSnapshot
    func bodySnapshot(
        for date: Date,
        isDayFinished: Bool,
        restingEnergyEstimateKcal: Double?,
        timeZone: TimeZone
    ) async throws(TrainingFailure) -> BodySnapshot
    func mochiRoomMoment(for date: Date, timeZone: TimeZone) async throws(TrainingFailure) -> MochiRoomMomentDecision
    func avatarEnhancement(for date: Date, timeZone: TimeZone) async throws(TrainingFailure) -> AvatarEnhancementSnapshot
}
