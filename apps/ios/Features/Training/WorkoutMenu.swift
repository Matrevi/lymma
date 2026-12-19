import SwiftUI
import TrainingCore

enum PhoneWorkoutMode: CaseIterable {
    case training, running

    var title: String { self == .training ? "开始训练" : "开始跑步" }
    var icon: String { self == .training ? "dumbbell.fill" : "figure.run" }
    var watchKind: WorkoutActivityKind { self == .training ? .strength : .running }
    var usesCamera: Bool { self == .training }

    func send(to watch: (any PhoneWatchConnectivity)?) async -> String {
        do {
            guard let watch else { throw TrainingFailure.unavailable }
            try await watch.launchWatchWorkout(kind: watchKind)
            return "已请求手表开始\(watchKind.displayName)，请在手表上查看。"
        } catch TrainingFailure.unavailable {
            return "未能唤起手表。请检查配对和手表上的 Lymma 安装状态。"
        } catch {
            return WatchLinkFormatter.message(for: error, fallback: "未能唤起手表，请稍后重试。")
        }
    }
}

struct WorkoutMenu<Label: View>: View {
    @Environment(FrontendSession.self) private var session
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu {
            ForEach(PhoneWorkoutMode.allCases, id: \.self) { mode in
                Button(mode.title, systemImage: mode.icon) {
                    guard session.pendingWorkout == nil else { return }
                    session.pendingWorkout = mode
                }
            }
        } label: {
            label()
        }
        .menuOrder(.fixed)
        .disabled(session.pendingWorkout != nil)
        .accessibilityLabel("开练")
        .accessibilityHint("开始训练会打开前置相机计次，跑步仅唤起手表")
    }
}
