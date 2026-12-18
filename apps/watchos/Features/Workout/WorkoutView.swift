import SwiftUI

struct WorkoutView: View {
    let training: any WatchTraining
    @State private var snapshot: WorkoutSnapshot?
    @State private var confirmingEnd = false
    @State private var ending = false

    nonisolated static func duration(_ milliseconds: Int64) -> String {
        let seconds = max(0, milliseconds / 1000)
        let minutes = String(format: "%02lld:%02lld", seconds % 3600 / 60, seconds % 60)
        return seconds < 3600 ? minutes : "\(seconds / 3600):\(minutes)"
    }

    private let sun = Color("Sun")
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let snapshot {
                    switch snapshot.phase {
                    case .idle:
                        Image(systemName: "stopwatch.fill").font(.largeTitle).foregroundStyle(sun)
                        Text("力量训练").font(.headline)
                        Text("仅计时，不写入健康").font(.footnote).foregroundStyle(.secondary)
                        Button { Task { await training.startStrength() } } label: {
                            Label("开始计时", systemImage: "play.fill").foregroundStyle(.black)
                        }
                        .buttonStyle(.borderedProminent).tint(sun)
                        .accessibilityIdentifier("startTimer")
                    case .running, .paused:
                        timer(snapshot)
                    case .requestingAccess: ProgressView("正在请求授权")
                    case .ending: ProgressView("正在结束")
                    case .saved: Text("已存到 Apple 健康")
                    case .failed, .interrupted: Text("训练中断，请核对记录")
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
        }
        .task {
            for await value in await training.snapshots() {
                snapshot = value
                if value.phase == .idle { ending = false }
            }
        }
        .sheet(isPresented: $confirmingEnd) {
            ScrollView {
                VStack(spacing: 6) {
                    Text("结束计时？").font(.headline)
                    Text(Self.duration(snapshot?.elapsedMs ?? 0)).monospacedDigit()
                    Button("结束计时", role: .destructive) {
                        guard !ending else { return }
                        ending = true
                        confirmingEnd = false
                        Task { await training.finishAndSave() }
                    }.accessibilityIdentifier("confirmEnd")
                    Button("取消") { confirmingEnd = false }.accessibilityIdentifier("cancelEnd")
                }
            }
        }
    }

    private func timer(_ current: WorkoutSnapshot) -> some View {
        let paused = current.phase == .paused
        return VStack(spacing: 5) {
            Text(paused ? "已暂停" : "计时中").font(.headline).foregroundStyle(sun)
            Text(Self.duration(current.elapsedMs))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Label {
                Text(current.heartRateBPM.map { "\(Int($0)) 次/分" } ?? "— 暂无读数")
                    .font(.footnote)
            } icon: {
                Image(systemName: "heart.fill").foregroundStyle(Color(red: 1, green: 0.42, blue: 0.53))
            }
            Button(paused ? "继续" : "暂停") {
                Task {
                    if paused { await training.resume() } else { await training.pause() }
                }
            }
            .accessibilityIdentifier(paused ? "resumeTimer" : "pauseTimer")
            Button("结束", role: .destructive) { confirmingEnd = true }
                .accessibilityIdentifier("endTimer")
        }
        .disabled(ending)
    }
}
