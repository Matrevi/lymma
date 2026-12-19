import Foundation
import TrainingCore
#if canImport(HealthKit)
import HealthKit
#endif

/// 适配层内部原始训练记录（仅在适配器内用于按系统 UUID 去重，UUID 不出设备）。
struct RawHealthWorkout: Sendable, Equatable {
    let systemID: UUID
    let startedAt: Date
    let durationSeconds: TimeInterval
}

/// 可注入测试替身的健康训练数据源。
protocol HealthWorkoutDataSource: Sendable {
    func isAvailable() -> Bool
    func requestReadAuthorization() async throws(TrainingFailure)
    func fetchWorkouts(in interval: DateInterval) async throws(TrainingFailure) -> [RawHealthWorkout]
}

/// 可注入测试替身的扩展体征与恢复线索数据源（活动能量、体重、体脂、心率/HRV/睡眠/步数）。
protocol HealthExtendedMetricsDataSource: Sendable {
    func isAvailable() -> Bool
    func requestExtendedReadAuthorization() async throws(TrainingFailure)
    func fetchDailyMetrics(in interval: DateInterval, timeZone: TimeZone) async throws(TrainingFailure) -> [ExtendedHealthDaySample]
}

/// 手机端健康历史只读适配器（H1 + P1-1 扩展体征）。
/// 保证左闭右开本地日区间过滤、按系统记录去重、空结果不推断用户拒绝、系统标识不暴露给上层。
actor HealthKitHistory: PhoneHistory {
    private let source: any HealthWorkoutDataSource
    private let extendedSource: (any HealthExtendedMetricsDataSource)?

    init(
        source: any HealthWorkoutDataSource,
        extendedSource: (any HealthExtendedMetricsDataSource)? = nil
    ) {
        self.source = source
        self.extendedSource = extendedSource
    }

    #if canImport(HealthKit)
    init() {
        let shared = SystemHealthKitWorkoutSource()
        self.source = shared
        self.extendedSource = shared
    }
    #endif

    /// 仅在用户主动触发「连接 Apple 健康」时调用；启动页面禁止自动触发。
    /// 保持 `PhoneHistory` 协议签名零破坏，同时向装配层暴露显式授权入口。
    func requestReadAuthorization() async throws(TrainingFailure) {
        guard source.isAvailable() else { throw .unavailable }
        try await source.requestReadAuthorization()
    }

    /// 按需请求包含活动能量、体重、体脂与恢复线索的只读授权。
    func requestExtendedReadAuthorization() async throws(TrainingFailure) {
        guard let extendedSource, extendedSource.isAvailable() else { throw .unavailable }
        try await extendedSource.requestExtendedReadAuthorization()
    }

    /// 读取区间内的按日体征与恢复线索（无扩展数据源或无样本返回空数组，绝不填零）。
    func dailyExtendedMetrics(
        in interval: DateInterval,
        timeZone: TimeZone = .current
    ) async throws(TrainingFailure) -> [ExtendedHealthDaySample] {
        guard interval.duration >= 0 else { throw .invalidInput }
        guard let extendedSource else { return [] }
        guard extendedSource.isAvailable() else { throw .unavailable }

        let raw = try await extendedSource.fetchDailyMetrics(in: interval, timeZone: timeZone)
        var byDate: [String: ExtendedHealthDaySample] = [:]
        for sample in raw where CalendarDayPlan.isValidLocalDateKey(sample.localDate) {
            byDate[sample.localDate] = sample
        }
        return byDate.values.sorted { $0.localDate < $1.localDate }
    }

    func workouts(in interval: DateInterval) async throws(TrainingFailure) -> [WorkoutSummary] {
        guard interval.duration >= 0 else { throw .invalidInput }
        guard source.isAvailable() else { throw .unavailable }

        let raw = try await source.fetchWorkouts(in: interval)

        var seen = Set<UUID>()
        var deduped: [RawHealthWorkout] = []
        deduped.reserveCapacity(raw.count)

        for item in raw {
            guard interval.start <= item.startedAt && item.startedAt < interval.end else {
                continue
            }
            guard item.durationSeconds.isFinite, item.durationSeconds >= 0 else {
                continue
            }
            if seen.insert(item.systemID).inserted {
                deduped.append(item)
            }
        }

        return deduped
            .sorted { $0.startedAt > $1.startedAt }
            .map { WorkoutSummary(startedAt: $0.startedAt, durationSeconds: $0.durationSeconds) }
    }
}

#if canImport(HealthKit)
/// `HKHealthStore` 由 Apple 文档保证线程安全，封装以便在 Swift 6 严格并发模式下只读查询。
private final class SendableHealthStore: @unchecked Sendable {
    let store = HKHealthStore()
}

struct SystemHealthKitWorkoutSource: HealthWorkoutDataSource, HealthExtendedMetricsDataSource {
    private let box = SendableHealthStore()

    func isAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    /// 仅在用户主动选择查看或连接健康时调用；启动页面禁止自动调用。
    func requestReadAuthorization() async throws(TrainingFailure) {
        guard HKHealthStore.isHealthDataAvailable() else { throw .unavailable }
        let readTypes: Set<HKObjectType> = [HKObjectType.workoutType()]
        do {
            try await box.store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            throw .unavailable
        }
    }

    func requestExtendedReadAuthorization() async throws(TrainingFailure) {
        guard HKHealthStore.isHealthDataAvailable() else { throw .unavailable }
        var readTypes: Set<HKObjectType> = [HKObjectType.workoutType()]
        let quantityIDs: [HKQuantityTypeIdentifier] = [
            .activeEnergyBurned,
            .bodyMass,
            .bodyFatPercentage,
            .restingHeartRate,
            .heartRateVariabilitySDNN,
            .stepCount
        ]
        for id in quantityIDs {
            if let type = HKObjectType.quantityType(forIdentifier: id) {
                readTypes.insert(type)
            }
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            readTypes.insert(sleep)
        }
        do {
            try await box.store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            throw .unavailable
        }
    }

    func fetchDailyMetrics(
        in interval: DateInterval,
        timeZone: TimeZone
    ) async throws(TrainingFailure) -> [ExtendedHealthDaySample] {
        guard HKHealthStore.isHealthDataAvailable() else { throw .unavailable }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let activeEnergy = try await fetchCumulativeDailyTotals(
            identifier: .activeEnergyBurned,
            unit: .kilocalorie(),
            interval: interval,
            calendar: calendar
        )
        let steps = try await fetchCumulativeDailyTotals(
            identifier: .stepCount,
            unit: .count(),
            interval: interval,
            calendar: calendar
        )
        let weights = try await fetchLatestDailyQuantity(
            identifier: .bodyMass,
            unit: .gramUnit(with: .kilo),
            interval: interval,
            calendar: calendar
        )
        let bodyFats = try await fetchLatestDailyQuantity(
            identifier: .bodyFatPercentage,
            unit: .percent(),
            interval: interval,
            calendar: calendar
        )
        let restingHR = try await fetchLatestDailyQuantity(
            identifier: .restingHeartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            interval: interval,
            calendar: calendar
        )
        let hrv = try await fetchLatestDailyQuantity(
            identifier: .heartRateVariabilitySDNN,
            unit: .secondUnit(with: .milli),
            interval: interval,
            calendar: calendar
        )

        let allDates = Set(activeEnergy.keys)
            .union(steps.keys)
            .union(weights.keys)
            .union(bodyFats.keys)
            .union(restingHR.keys)
            .union(hrv.keys)

        return allDates.sorted().map { key in
            ExtendedHealthDaySample(
                localDate: key,
                activeEnergyKcal: activeEnergy[key],
                weightKg: weights[key],
                bodyFatPercent: bodyFats[key].map { $0 * 100.0 },
                restingHeartRateBPM: restingHR[key],
                hrvSDNNMs: hrv[key],
                sleepMinutes: nil,
                steps: steps[key].map { Int($0.rounded()) }
            )
        }
    }

    private func fetchCumulativeDailyTotals(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        interval: DateInterval,
        calendar: Calendar
    ) async throws(TrainingFailure) -> [String: Double] {
        guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let anchor = calendar.startOfDay(for: interval.start)
        let dailyInterval = DateComponents(day: 1)

        do {
            return try await withCheckedThrowingContinuation { continuation in
                let query = HKStatisticsCollectionQuery(
                    quantityType: type,
                    quantitySamplePredicate: predicate,
                    options: .cumulativeSum,
                    anchorDate: anchor,
                    intervalComponents: dailyInterval
                )
                query.initialResultsHandler = { _, collection, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    var totals: [String: Double] = [:]
                    collection?.enumerateStatistics(from: interval.start, to: interval.end) { stats, _ in
                        guard let sum = stats.sumQuantity()?.doubleValue(for: unit), sum.isFinite else { return }
                        let key = Self.dateKey(for: stats.startDate, calendar: calendar)
                        totals[key] = sum
                    }
                    continuation.resume(returning: totals)
                }
                box.store.execute(query)
            }
        } catch let hkError as HKError where hkError.code == .errorAuthorizationDenied {
            throw .denied
        } catch {
            return [:]
        }
    }

    private func fetchLatestDailyQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        interval: DateInterval,
        calendar: Calendar
    ) async throws(TrainingFailure) -> [String: Double] {
        guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)

        do {
            return try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: type,
                    predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: [sort]
                ) { _, samples, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    var latestByDay: [String: Double] = [:]
                    for sample in (samples as? [HKQuantitySample] ?? []) {
                        let value = sample.quantity.doubleValue(for: unit)
                        guard value.isFinite else { continue }
                        let key = Self.dateKey(for: sample.endDate, calendar: calendar)
                        latestByDay[key] = value
                    }
                    continuation.resume(returning: latestByDay)
                }
                box.store.execute(query)
            }
        } catch let hkError as HKError where hkError.code == .errorAuthorizationDenied {
            throw .denied
        } catch {
            return [:]
        }
    }

    private static func dateKey(for date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    func fetchWorkouts(in interval: DateInterval) async throws(TrainingFailure) -> [RawHealthWorkout] {
        guard HKHealthStore.isHealthDataAvailable() else { throw .unavailable }
        let predicate = HKQuery.predicateForSamples(
            withStart: interval.start,
            end: interval.end,
            options: []
        )
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

        do {
            return try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: HKObjectType.workoutType(),
                    predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: [sort]
                ) { _, samples, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    let records = (samples as? [HKWorkout] ?? []).map {
                        RawHealthWorkout(
                            systemID: $0.uuid,
                            startedAt: $0.startDate,
                            durationSeconds: $0.duration
                        )
                    }
                    continuation.resume(returning: records)
                }
                box.store.execute(query)
            }
        } catch let hkError as HKError {
            switch hkError.code {
            case .errorAuthorizationDenied:
                throw .denied
            case .errorDatabaseInaccessible, .errorHealthDataUnavailable, .errorHealthDataRestricted:
                throw .unavailable
            default:
                throw .unavailable
            }
        } catch {
            throw .unavailable
        }
    }
}
#endif
