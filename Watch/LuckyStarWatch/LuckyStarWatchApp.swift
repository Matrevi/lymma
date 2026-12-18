import HealthKit
import SwiftUI
import WatchKit

@main
struct LuckyStarWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @StateObject private var workout = WorkoutManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(workout)
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        PhoneConnector.shared.activate()
    }

    /// iPhone 端调用 HKHealthStore.startWatchApp 时，系统会唤醒手表 App 并走到这里——手表上无需任何操作。
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            await WorkoutManager.shared.start(configuration: workoutConfiguration)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        switch workout.phase {
        case .idle, .starting:
            StartView()
        case .running, .paused, .finishing:
            SessionView()
        case .summary:
            SummaryView()
        }
    }
}
