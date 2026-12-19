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

    /// 响应系统后台快照刷新，配合 RootView 的离线纯黑遮罩，防止关闭后再次冷启动闪现旧页面缓存。
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            switch task {
            case let snapshotTask as WKSnapshotRefreshBackgroundTask:
                snapshotTask.setTaskCompleted(
                    restoredDefaultState: true,
                    estimatedSnapshotExpiration: .distantFuture,
                    userInfo: nil
                )
            default:
                task.setTaskCompletedWithSnapshot(false)
            }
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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var lowPower
    @State private var showSplash: Bool

    /// 离开前台且并非 Always-On 腕落时覆盖纯黑底（与冷启动动画首帧一致），
    /// 避免 watchOS 系统快照缓存关闭前的页面、导致二次冷启动先闪旧页面再跳开机动画。
    static func showsLaunchSnapshotBackdrop(scenePhase: ScenePhase, lowPower: Bool, showSplash: Bool) -> Bool {
        !showSplash && !lowPower && scenePhase != .active
    }

    init() {
        // 冷启动且没有开启「减弱动态效果」才播放。iPhone 远程唤起并开始训练时同样播放：
        // 训练在后台照常开始，动画盖在上面播完再露出训练页
        let play = !SplashOnce.played && !WKAccessibilityIsReduceMotionEnabled()
        if play { SplashOnce.played = true }
        _showSplash = State(initialValue: play)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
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
            if Self.showsLaunchSnapshotBackdrop(scenePhase: scenePhase, lowPower: lowPower, showSplash: showSplash) {
                Color.black
                    .ignoresSafeArea()
                    .zIndex(2)
                    .transaction { $0.animation = nil }
            }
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
