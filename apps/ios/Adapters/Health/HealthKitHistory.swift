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

/// 手机端健康历史只读适配器（H1）。
/// 保证左闭右开本地日区间过滤、按系统记录去重、空结果不推断用户拒绝、系统标识不暴露给上层。
actor HealthKitHistory: PhoneHistory {
    private let source: any HealthWorkoutDataSource

    init(source: any HealthWorkoutDataSource) {
        self.source = source
    }

    #if canImport(HealthKit)
    init() {
        self.source = SystemHealthKitWorkoutSource()
    }
    #endif

    /// 仅在用户主动触发「连接 Apple 健康」时调用；启动页面禁止自动触发。
    /// 保持 `PhoneHistory` 协议签名零破坏，同时向装配层暴露显式授权入口。
    func requestReadAuthorization() async throws(TrainingFailure) {
        guard source.isAvailable() else { throw .unavailable }
        try await source.requestReadAuthorization()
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

struct SystemHealthKitWorkoutSource: HealthWorkoutDataSource {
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
