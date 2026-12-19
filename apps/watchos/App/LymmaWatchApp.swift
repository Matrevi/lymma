import HealthKit
import SwiftUI
import WatchKit

@main
struct LymmaWatchApp: App {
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

/// 每个进程只播放一次启动动画。
private enum SplashOnce { static var played = false }

/// 表盘小组件与外部深链的 `lymma://` 路由定义。
enum WatchDeepLink: Equatable, Sendable {
    case open
    case startMode(String)

    private static let supportedModeIDs: Set<String> = ["strength", "run", "free"]

    static func parse(_ url: URL) -> WatchDeepLink? {
        guard url.scheme?.lowercased() == "lymma",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }

        let pathSegments = components.path
            .split(separator: "/")
            .map { String($0).lowercased() }

        switch host {
        case "open":
            guard pathSegments.isEmpty else { return nil }
            return .open

        case "start":
            let modeID: String?
            if pathSegments.count == 1 {
                modeID = pathSegments[0]
            } else if pathSegments.isEmpty {
                modeID = components.queryItems?
                    .first(where: { $0.name.lowercased() == "mode" })?
                    .value?
                    .lowercased()
            } else {
                modeID = nil
            }
            guard let modeID, supportedModeIDs.contains(modeID) else { return nil }
            return .startMode(modeID)

        default:
            return nil
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @State private var showSplash: Bool

    init() {
        // 冷启动、停在开始页、没有开启「减弱动态效果」才播放；启动时已有训练（iPhone 远程唤起）不播放
        let play = !SplashOnce.played
            && !WKAccessibilityIsReduceMotionEnabled()
            && WorkoutManager.shared.phase == .idle
        if play { SplashOnce.played = true }
        _showSplash = State(initialValue: play)
    }

    var body: some View {
        ZStack {
            switch workout.phase {
            case .idle, .starting:
                // 动画结束后才出现开始页，它自己的入场动画随后播放
                if !showSplash { StartView().transition(.opacity) }
            case .running, .paused, .finishing:
                SessionView()
            case .summary:
                SummaryView()
            }
            if showSplash {
                LaunchSplash(onFinish: dismissSplash)
                    .transition(.opacity.combined(with: .scale(scale: 1.12)))
                    .zIndex(1)
            }
        }
        // 播放中训练被远程开始：立即结束动画，进入训练页
        .onChange(of: workout.phase) { _, phase in
            if phase != .idle { showSplash = false }
        }
        .onOpenURL { handleDeepLink($0) }
    }

    private func dismissSplash() {
        guard showSplash else { return }
        withAnimation(.easeInOut(duration: 0.4)) { showSplash = false }
    }

    private func handleDeepLink(_ url: URL) {
        guard let link = WatchDeepLink.parse(url) else { return }
        SplashOnce.played = true
        showSplash = false
        switch link {
        case .open:
            break
        case .startMode(let modeID):
            guard workout.phase == .idle,
                  let mode = WorkoutMode.all.first(where: { $0.id == modeID }) else { return }
            Task { await workout.start(mode: mode) }
        }
    }
}
