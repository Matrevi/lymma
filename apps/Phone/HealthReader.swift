import Foundation
import HealthKit
import SwiftUI

@MainActor
final class HealthReader: ObservableObject {
    private let store = HKHealthStore()
    private let steps = HKQuantityType(.stepCount)
    private let distance = HKQuantityType(.distanceWalkingRunning)
    private let energy = HKQuantityType(.activeEnergyBurned)
    private let heart = HKQuantityType(.heartRate)
    private let workout = HKObjectType.workoutType()

    @Published private(set) var connected = false
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var totals: [Double?] = [nil, nil, nil]
    @Published private(set) var latestHeart: (bpm: Int, date: Date)?
    @Published private(set) var recent: [HKWorkout] = []

    func connect() async {
        guard !loading else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            message = "此设备无法使用 Apple 健康，可直接手记。"
            return
        }
        loading = true
        do {
            try await store.requestAuthorization(toShare: [], read: [steps, distance, energy, heart, workout])
            connected = true
        } catch {
            message = "无法完成授权流程，请稍后重试。"
        }
        loading = false
        if connected { await refresh() }
    }

    func refresh() async {
        guard connected, !loading else { return }
        loading = true
        defer { loading = false }
        totals = [nil, nil, nil]
        latestHeart = nil
        recent = []
        message = nil
        let now = Date()
        let today = HKQuery.predicateForSamples(
            withStart: Calendar.current.startOfDay(for: now), end: now, options: .strictStartDate
        )
        let quantities: [(HKQuantityType, HKUnit)] = [
            (steps, .count()), (distance, .meterUnit(with: .kilo)), (energy, .kilocalorie())
        ]
        for (index, item) in quantities.enumerated() {
            do {
                let query = HKStatisticsQueryDescriptor(
                    predicate: .quantitySample(type: item.0, predicate: today), options: .cumulativeSum
                )
                let value = try await query.result(for: store)
                totals[index] = value?.sumQuantity()?.doubleValue(for: item.1)
            } catch { message = "部分数据暂时不可用，可稍后刷新。" }
        }
        do {
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: heart, predicate: today)],
                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1
            )
            if let sample = try await query.result(for: store).first {
                let value = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                latestHeart = (Int(value.rounded()), sample.endDate)
            }
        } catch { message = "部分数据暂时不可用，可稍后刷新。" }
        do {
            let filter = HKQuery.predicateForWorkouts(with: .traditionalStrengthTraining)
            let query = HKSampleQueryDescriptor(
                predicates: [.workout(filter)], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 5
            )
            recent = try await query.result(for: store)
        } catch { message = "暂时无法读取训练记录，请稍后重试。" }
    }
}
