import CoreMotion
import HealthKit
import SwiftUI

@MainActor
final class WorkoutRecorder: NSObject, ObservableObject {
    enum State { case ready, starting, running, paused, saving }

    @Published private(set) var state = State.ready
    @Published private(set) var bpm: Int?
    @Published private(set) var kcal: Int?
    @Published private(set) var rotation: Int?
    @Published private(set) var notice: String?
    private let store = HKHealthStore()
    private let motion = CMMotionManager()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private let heart = HKQuantityType(.heartRate)
    private let energy = HKQuantityType(.activeEnergyBurned)

    func start() async {
        guard state == .ready else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            notice = "此设备无法使用健康数据"
            return
        }
        notice = nil
        state = .starting
        let workout = HKObjectType.workoutType()
        do {
            try await store.requestAuthorization(toShare: [workout], read: [heart, energy, workout])
            guard store.authorizationStatus(for: workout) == .sharingAuthorized else {
                reset("请在健康设置中允许写入体能训练")
                return
            }
            let config = HKWorkoutConfiguration()
            config.activityType = .traditionalStrengthTraining
            config.locationType = .indoor
            let current = try HKWorkoutSession(healthStore: store, configuration: config)
            let live = current.associatedWorkoutBuilder()
            live.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            current.delegate = self
            live.delegate = self
            session = current
            builder = live
            let date = Date()
            current.startActivity(with: date)
            try await live.beginCollection(at: date)
            if session === current, state == .starting {
                state = .running
                startMotion()
            }
        } catch {
            session?.end()
            reset("未能启动训练，请检查授权和其他训练应用")
        }
    }

    func togglePause() {
        if state == .running { session?.pause() }
        else if state == .paused { session?.resume() }
    }

    func finish() {
        guard state == .running || state == .paused else { return }
        state = .saving
        motion.stopDeviceMotionUpdates()
        session?.end()
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.2
        motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
            guard let self, self.state == .running else { return }
            guard let r = sample?.rotationRate else { self.rotation = nil; return }
            self.rotation = Int((sqrt(r.x*r.x + r.y*r.y + r.z*r.z) * 180 / .pi).rounded())
        }
    }

    private func reset(_ message: String) {
        motion.stopDeviceMotionUpdates()
        session = nil
        builder = nil
        rotation = nil
        bpm = nil
        kcal = nil
        notice = message
        state = .ready
    }
}

extension WorkoutRecorder: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ current: HKWorkoutSession, didChangeTo next: HKWorkoutSessionState,
                                     from old: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            guard session === current else { return }
            switch next {
            case .paused where state == .running:
                state = .paused
                motion.stopDeviceMotionUpdates()
                rotation = nil
            case .running where state == .paused:
                state = .running
                startMotion()
            case .ended:
                state = .saving
                motion.stopDeviceMotionUpdates()
                guard let builder else { reset("训练未能保存"); return }
                do {
                    try await builder.endCollection(at: date)
                    let workout = try await builder.finishWorkout()
                    guard session === current else { return }
                    reset(workout == nil ? "没有可保存的训练" : "已存到 Apple 健康")
                } catch {
                    if session === current { reset("保存失败，请检查健康设置") }
                }
            default: break
            }
        }
    }

    nonisolated func workoutSession(_ current: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            if session === current { reset("训练中断，请在健康中检查记录") }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ live: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        Task { @MainActor in
            guard builder === live else { return }
            if let value = live.statistics(for: heart)?.mostRecentQuantity() {
                bpm = Int(value.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
            }
            if let value = live.statistics(for: energy)?.sumQuantity() {
                kcal = Int(value.doubleValue(for: .kilocalorie()).rounded())
            }
        }
    }
}
