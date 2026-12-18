import HealthKit
import RepCore
import SwiftUI

@main
struct RepMateApp: App {
    @StateObject private var journal = SetJournal()
    @StateObject private var health = HealthReader()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView {
                TodayView(health: health, journal: journal)
                    .tabItem { Label("今日", systemImage: "calendar") }
                TrainingView(journal: journal)
                    .tabItem { Label("训练", systemImage: "figure.strengthtraining.traditional") }
                JournalView(journal: journal)
                    .tabItem { Label("复盘", systemImage: "list.bullet.rectangle") }
            }
            .tint(.teal)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await health.refresh() } }
            }
            .alert("本机记录", isPresented: Binding(get: { journal.error != nil }, set: { _ in journal.error = nil })) {
                Button("重试读取") { journal.load() }
                Button("关闭", role: .cancel) {}
            } message: { Text(journal.error ?? "") }
        }
    }
}

private struct TodayView: View {
    @ObservedObject var health: HealthReader
    @ObservedObject var journal: SetJournal

    var body: some View {
        NavigationStack {
            List {
                Section("今日深蹲 · 本机确认") {
                    let sets = journal.entries.filter { Calendar.current.isDateInToday($0.finishedAt) }
                    Text("\(sets.count) 组  ·  \(sets.reduce(0) { $0 + $1.confirmedReps }) 次")
                        .font(.title.bold().monospacedDigit())
                    Text("在「训练」中打开相机或手记一组。").foregroundStyle(.secondary)
                }
                Section {
                    if health.connected {
                        LabeledContent("步数", value: value(0, "步"))
                        LabeledContent("步行和跑步距离", value: value(1, "公里", places: 2))
                        LabeledContent("活动能量", value: value(2, "千卡"))
                        if let heart = health.latestHeart {
                            LabeledContent("最近心率 · \(heart.date.formatted(date: .omitted, time: .shortened))",
                                           value: "\(heart.bpm) 次/分")
                        } else { LabeledContent("最近心率", value: "—") }
                        Button("刷新数据") { Task { await health.refresh() } }.disabled(health.loading)
                    } else {
                        Button("连接 Apple 健康") { Task { await health.connect() } }.disabled(health.loading)
                    }
                    if health.loading { ProgressView() }
                    if let message = health.message { Text(message).font(.caption) }
                } header: { Text("今日活动 · Apple 健康") }
                  footer: { Text("只在本机读取。横线表示暂无可读数据。可在系统健康设置中管理权限。") }
                if health.connected {
                    Section("最近的传统力量训练 · Apple 健康") {
                        if health.recent.isEmpty { Text("暂无可读的训练").foregroundStyle(.secondary) }
                        ForEach(health.recent, id: \.uuid) { workout in
                            LabeledContent(workout.startDate.formatted(date: .abbreviated, time: .shortened),
                                           value: Duration.seconds(workout.duration).formatted(.time(pattern: .hourMinuteSecond)))
                        }
                    }
                }
            }
            .navigationTitle("练伴")
            .refreshable { await health.refresh() }
        }
    }

    private func value(_ index: Int, _ unit: String, places: Int = 0) -> String {
        guard let number = health.totals[index] else { return "—" }
        return number.formatted(.number.precision(.fractionLength(places))) + " " + unit
    }
}

private struct TrainingView: View {
    @ObservedObject var journal: SetJournal
    @State private var front = true
    @State private var shooting = false
    @State private var detected: Int?
    @State private var reps = 0
    @State private var saved: Int?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("相机", selection: $front) {
                        Text("前置").tag(true)
                        Text("后置").tag(false)
                    }.pickerStyle(.segmented)
                    Button { shooting = true; saved = nil } label: {
                        Label("开始相机计数", systemImage: "camera.fill")
                    }
                } header: { Text("侧身深蹲 · 实验功能") }
                  footer: { Text("竖放手机，侧身站立，让髋、膝、踝同时入镜。请保持单人入镜。画面只在本机处理。") }
                Section("核对或直接手记") {
                    if let detected { Text("相机识别到 \(detected) 次").foregroundStyle(.secondary) }
                    Stepper("\(reps) 次", value: $reps, in: 0...999).font(.title2.monospacedDigit())
                    Button("保存这一组") {
                        guard let entry = TrainingSet(detectedReps: detected, confirmedReps: reps),
                              journal.replace(with: [entry] + journal.entries) else { return }
                        saved = reps
                        reps = 0
                        detected = nil
                    }.disabled(reps == 0)
                    if let saved { Label("已保存 \(saved) 次，可在复盘查看", systemImage: "checkmark.circle") }
                }
                Section("常见训练部位") {
                    Text("大腿前侧、臀部")
                    Text("按动作标注，无法反映个人肌肉发力程度。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("徒手深蹲")
            .fullScreenCover(isPresented: $shooting) {
                CameraCoach(front: front) { count in
                    detected = count
                    reps = min(count, 999)
                }
            }
        }
    }
}

private struct JournalView: View {
    @ObservedObject var journal: SetJournal
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(journal.entries) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("徒手深蹲 · \(entry.confirmedReps) 次").font(.headline)
                            let source = entry.detectedReps.map { "相机初计 \($0) 次" } ?? "手记"
                            Text(entry.finishedAt.formatted() + " · " + source)
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }.onDelete { offsets in
                        var entries = journal.entries
                        entries.remove(atOffsets: offsets)
                        journal.replace(with: entries)
                    }
                } footer: { Text("左滑删除本机组记录，不影响 Apple 健康中的训练。") }
            }
            .overlay {
                if journal.entries.isEmpty {
                    ContentUnavailableView("还没有训练组", systemImage: "figure.strengthtraining.traditional",
                                           description: Text("在训练页保存第一组深蹲。"))
                }
            }
            .navigationTitle("训练复盘")
        }
    }
}
