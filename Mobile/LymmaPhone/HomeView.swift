import Charts
import HealthKit
import MotionKit
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var library: SessionLibrary
    @EnvironmentObject private var health: HealthService
    @ObservedObject private var live = LiveSessionStore.shared
    @State private var path = NavigationPath()
    /// 跑步目标距离（公里，0 表示不设），保存在本机并同步给手表
    @AppStorage("runTargetKm") private var runTargetKm = 0.0

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let s = live.session {
                    Section {
                        NavigationLink(value: "live") { LiveRow(session: s, store: live) }
                    } header: {
                        Text(s.ended ? "刚刚结束" : "正在训练 · 手表实时推送")
                    }
                }

                Section {
                    todayCard
                } header: {
                    Text("今日 · 全天自动记录")
                }

                Section {
                    startButtons
                    runTargetRow
                } header: {
                    Text("在 Apple Watch 上开始")
                } footer: {
                    Text("点一下即可，手表会自动唤起并开始采集，数据实时推送到 iPhone。力量训练记录手部动作与轨迹（默认原地）；跑步（含步行）记录地图路线、距离与配速，可在下方设定目标距离，手表上会显示离目标还有多远。")
                }

                Section {
                    NavigationLink {
                        LiveMonitorView()
                    } label: {
                        Label("实时监测（真机调试）", systemImage: "applewatch.radiowaves.left.and.right")
                    }
                }

                Section("训练记录") {
                    if library.reports.isEmpty && library.processing.isEmpty {
                        ContentUnavailableView("还没有训练记录", systemImage: "applewatch",
                                               description: Text("在手表上完成一次训练，或点右上角生成演示数据。"))
                    }
                    if !library.processing.isEmpty {
                        HStack { ProgressView(); Text("正在分析 \(library.processing.count) 条记录…").foregroundStyle(.secondary) }
                    }
                    ForEach(library.reports) { r in
                        NavigationLink(value: r.id) { SessionRow(report: r) }
                    }
                    .onDelete { idx in idx.map { library.reports[$0] }.forEach(library.delete) }
                }
            }
            .navigationTitle("Lymma")
            .navigationDestination(for: UUID.self) { id in
                if let r = library.reports.first(where: { $0.id == id }) {
                    if r.meta.resolvedKind == .route { RunDetailView(report: r) } else { SessionDetailView(report: r) }
                }
            }
            .navigationDestination(for: String.self) { _ in LiveSessionView() }
            .onChange(of: live.session?.id) { old, new in
                // 手表开始训练时自动打开实时页面
                if new != nil, new != old, live.isActive, path.isEmpty { path.append("live") }
            }
            .toolbar {
                Menu {
                    Button("生成演示数据", systemImage: "wand.and.stars") { library.makeDemo() }
                    Button("刷新健康数据", systemImage: "arrow.clockwise") { Task { await health.refresh() } }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            .refreshable { await health.refresh(); library.load() }
            .task {
                await health.requestAuthorization()
                await health.refresh()
            }
            .alert("提示", isPresented: Binding(get: { health.message != nil }, set: { if !$0 { health.message = nil } })) {
                Button("好") { health.message = nil }
            } message: { Text(health.message ?? "") }
            .alert("错误", isPresented: Binding(get: { library.lastError != nil }, set: { if !$0 { library.lastError = nil } })) {
                Button("好") { library.lastError = nil }
            } message: { Text(library.lastError ?? "") }
        }
    }

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                StatTile(title: "步数", value: "\(Int(health.todaySteps))", color: .cyan)
                StatTile(title: "距离", value: Fmt.km(health.todayMeters), unit: "公里", color: .green)
            }
            if !health.week.isEmpty {
                Chart(health.week) { d in
                    BarMark(x: .value("日期", d.day, unit: .day), y: .value("步数", d.steps))
                        .foregroundStyle(Calendar.current.isDateInToday(d.day) ? Color.orange : Color.cyan.opacity(0.6))
                        .cornerRadius(4)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) }
                }
                .frame(height: 110)
            }
        }
        .padding(.vertical, 4)
    }

    private var startButtons: some View {
        let modes: [(String, String, HKWorkoutActivityType, HKWorkoutSessionLocationType)] = [
            ("力量", "dumbbell.fill", .traditionalStrengthTraining, .indoor),
            ("跑步", "figure.run", .running, .outdoor),
        ]
        return HStack {
            ForEach(modes, id: \.0) { m in
                Button {
                    if m.2 == .running { WatchConnector.shared.sendRunTarget(km: runTargetKm) }
                    health.startOnWatch(activity: m.2, location: m.3)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: m.1).font(.title2)
                        Text(m.0).font(.footnote)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

extension HomeView {
    /// 跑步目标距离：步进器 + 快捷按钮。修改后立即发给手表，手表没开着时由系统稍后送达。
    var runTargetRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper(value: $runTargetKm, in: 0...100, step: 0.5) {
                HStack {
                    Label("目标距离", systemImage: "flag.checkered")
                    Spacer()
                    Text(runTargetKm > 0 ? String(format: "%g 公里", runTargetKm) : "不设目标")
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                ForEach([3.0, 5.0, 10.0], id: \.self) { km in
                    Button("\(Int(km)) 公里") { runTargetKm = km }
                        .buttonStyle(.bordered)
                        .tint(runTargetKm == km ? .orange : .secondary)
                }
                Spacer()
                Button("清除") { runTargetKm = 0 }
                    .buttonStyle(.bordered)
                    .disabled(runTargetKm == 0)
            }
            .font(.footnote)
        }
        .padding(.vertical, 4)
        .onChange(of: runTargetKm) { _, km in WatchConnector.shared.sendRunTarget(km: km) }
        .task { WatchConnector.shared.sendRunTarget(km: runTargetKm) }
    }
}

struct SessionRow: View {
    let report: SessionReport

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(report.meta.activityName).font(.headline)
                Spacer()
                Text(report.meta.startDate, format: .dateTime.month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                Label(Fmt.duration(report.meta.duration), systemImage: "timer")
                if report.meta.resolvedKind == .route {
                    Label("\(Fmt.km(report.meta.distanceMeters)) 公里", systemImage: "map")
                    Label(RouteAnalyzer.formatPace(report.meta.distanceMeters > 10 ? report.meta.duration / report.meta.distanceMeters * 1000 : 0),
                          systemImage: "speedometer")
                } else {
                    Label("\(report.sets.count) 组 \(report.totalReps) 次", systemImage: "repeat")
                    Label("\(report.meta.steps) 步", systemImage: "figure.walk")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
        }
        .padding(.vertical, 2)
    }
}

/// 首页上“正在训练”的一行。
struct LiveRow: View {
    let session: LiveSessionStore.Session
    @ObservedObject var store: LiveSessionStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 12) {
                Image(systemName: session.kind == .route ? "figure.run" : "dumbbell.fill")
                    .font(.title2).foregroundStyle(session.ended ? Color.secondary : Color.orange)
                    .symbolEffect(.pulse, isActive: !session.ended)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title).font(.headline)
                    Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer()
                Text(Fmt.duration(max(0, (session.ended ? session.endMeta?.endDate ?? ctx.date : ctx.date).timeIntervalSince(session.startDate))))
                    .font(.title3.monospacedDigit().weight(.semibold))
            }
        }
    }

    private var detail: String {
        if session.kind == .route {
            return "\(Fmt.km(max(store.routeSummary.distance, store.stats.distance))) 公里 · 配速 \(RouteAnalyzer.formatPace(store.currentPace))"
        }
        let r = store.report
        return "\(r?.sets.count ?? 0) 组 \(r?.totalReps ?? 0) 次 · 心率 \(store.stats.heartRate > 0 ? "\(Int(store.stats.heartRate))" : "—")"
    }
}
