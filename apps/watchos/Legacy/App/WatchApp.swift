import HealthKit
import SwiftUI
import WatchKit

@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    private static var isUITestIsolated: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-test-foreground-timer")
            || args.contains("-test-watch-stub")
            || args.contains("-test-watch-stub-denied")
            || args.contains("-test-watch-stub-rest")
            || args.contains("-test-watch-stub-link")
            || args.contains("-test-watch-stub-interrupted")
            || args.contains("-test-watch-stub-running")
            || args.contains("-test-watch-stub-candidate")
        #else
        return false
        #endif
    }

    func applicationDidFinishLaunching() {
        guard !Self.isUITestIsolated else { return }
        Task {
            await WatchConnectivityAdapter.shared.activate()
            await HealthKitWorkoutAdapter.live.recoverIfNeeded()
        }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        guard !Self.isUITestIsolated else { return }
        let launchConfig = WorkoutLaunchConfig(workoutConfiguration)
        Task {
            await HealthKitWorkoutAdapter.live.handleRemoteWorkoutLaunch(launchConfig)
        }
    }
}

@main
struct WatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    private let training: any WatchTraining

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-foreground-timer") {
            training = ForegroundTimer()
            return
        }
        if args.contains("-test-watch-stub-denied") {
            training = WorkoutStub(scenario: .denied)
            return
        }
        if args.contains("-test-watch-stub-rest") {
            training = WorkoutStub(scenario: .restActive)
            return
        }
        if args.contains("-test-watch-stub-link") {
            training = WorkoutStub(scenario: .linkProposed)
            return
        }
        if args.contains("-test-watch-stub-interrupted") {
            training = WorkoutStub(scenario: .interrupted)
            return
        }
        if args.contains("-test-watch-stub-running") {
            training = WorkoutStub(scenario: .runningCardio)
            return
        }
        if args.contains("-test-watch-stub-candidate") {
            training = WorkoutStub(scenario: .strengthCandidate)
            return
        }
        if args.contains("-test-watch-stub") {
            training = WorkoutStub(scenario: .interactive)
            return
        }
        #endif
        training = HealthKitWorkoutAdapter.live
    }

    var body: some Scene {
        WindowGroup {
            WorkoutView(training: training)
        }
    }
}
