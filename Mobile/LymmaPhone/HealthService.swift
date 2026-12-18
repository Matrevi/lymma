import Foundation
import HealthKit

/// 全天无感计步 / 里程（直接读 HealthKit，Apple Watch 与 iPhone 会自动写入），以及远程唤起手表训练。
@MainActor
final class HealthService: ObservableObject {
    struct DayStat: Identifiable, Hashable {
        var id: Date { day }
        let day: Date
        let steps: Double
        let meters: Double
    }

    @Published private(set) var todaySteps = 0.0
    @Published private(set) var todayMeters = 0.0
    @Published private(set) var week: [DayStat] = []
    @Published var message: String?

    let store = HKHealthStore()
    private let stepType = HKQuantityType(.stepCount)
    private let distanceType = HKQuantityType(.distanceWalkingRunning)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAuthorization() async {
        guard isAvailable else { return }
        let read: Set<HKObjectType> = [stepType, distanceType, HKQuantityType(.heartRate),
                                       HKQuantityType(.activeEnergyBurned), HKQuantityType.workoutType()]
        try? await store.requestAuthorization(toShare: [HKQuantityType.workoutType()], read: read)
    }

    func refresh() async {
        guard isAvailable else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let start = cal.date(byAdding: .day, value: -6, to: today) else { return }
        async let steps = daily(stepType, unit: .count(), from: start)
        async let meters = daily(distanceType, unit: .meter(), from: start)
        let (s, m) = await (steps, meters)
        week = (0..<7).compactMap { i in
            guard let d = cal.date(byAdding: .day, value: i, to: start) else { return nil }
            return DayStat(day: d, steps: s[d] ?? 0, meters: m[d] ?? 0)
        }
        todaySteps = s[today] ?? 0
        todayMeters = m[today] ?? 0
    }

    private func daily(_ type: HKQuantityType, unit: HKUnit, from start: Date) async -> [Date: Double] {
        await withCheckedContinuation { cont in
            let q = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: nil),
                options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1)
            )
            q.initialResultsHandler = { _, results, _ in
                var out: [Date: Double] = [:]
                results?.enumerateStatistics(from: start, to: Date()) { stat, _ in
                    out[stat.startDate] = stat.sumQuantity()?.doubleValue(for: unit) ?? 0
                }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
    }

    /// 在 iPhone 上一点，手表自动启动并开始采集。
    func startOnWatch(activity: HKWorkoutActivityType, location: HKWorkoutSessionLocationType) {
        let config = HKWorkoutConfiguration()
        config.activityType = activity
        config.locationType = location
        store.startWatchApp(with: config) { [weak self] ok, error in
            Task { @MainActor in
                self?.message = ok ? "已在 Apple Watch 上开始，抬腕即可查看" : "启动失败：\(error?.localizedDescription ?? "请确认手表已配对并安装 App")"
            }
        }
    }
}
