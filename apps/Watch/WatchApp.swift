import SwiftUI

@main
struct RepMateWatchApp: App {
    @StateObject private var recorder = WorkoutRecorder()
    @State private var confirming = false

    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(spacing: 9) {
                    Text("力量训练").font(.headline)
                    switch recorder.state {
                    case .ready:
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.largeTitle).foregroundStyle(.mint)
                        if let notice = recorder.notice { Text(notice).font(.caption) }
                        Button("开始训练") { Task { await recorder.start() } }.tint(.mint)
                    case .starting: ProgressView("准备中")
                    case .saving: ProgressView("正在保存")
                    case .running, .paused:
                        Label(recorder.bpm.map { "\($0) 次/分" } ?? "— 次/分", systemImage: "heart.fill")
                            .foregroundStyle(.pink).font(.title3.bold())
                        Text(recorder.kcal.map { "\($0) 千卡" } ?? "— 千卡")
                        Text("腕部角速度 " + (recorder.rotation.map { "\($0)°/秒" } ?? "—"))
                            .font(.caption2).foregroundStyle(.secondary)
                        Button(recorder.state == .running ? "暂停" : "继续") { recorder.togglePause() }
                            .tint(.mint)
                        Button("结束") { confirming = true }.tint(.orange)
                    }
                }
                .monospacedDigit()
            }
            .confirmationDialog("结束训练？", isPresented: $confirming) {
                Button("结束并保存") { recorder.finish() }
                Button("取消", role: .cancel) {}
            }
        }
    }
}
