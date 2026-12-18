import Charts
import MotionKit
import SwiftUI

/// 正在进行的训练：手表实时推送，iPhone 边收边分析。
struct LiveSessionView: View {
    @ObservedObject private var store = LiveSessionStore.shared
    @EnvironmentObject private var library: SessionLibrary
    @State private var paused = false
    @State private var sending = false
    @State private var confirmEnd = false
    @State private var commandError: String?
    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let s = store.session {
                    header(s)
                    if !s.ended {
                        controls
                        if let commandError { Text(commandError).font(.caption).foregroundStyle(.orange) }
                    }
                    if s.kind == .route { runBody } else { motionBody }
                    if s.ended { endedCard(s) }
                } else {
                    ContentUnavailableView("没有正在进行的训练", systemImage: "applewatch",
                                           description: Text("在手表上开始训练，或在首页点「在 Apple Watch 上开始」。"))
                }
            }
            .padding()
        }
        .navigationTitle(store.session?.title ?? "实时训练")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: 头部

    private func header(_ s: LiveSessionStore.Session) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let age = store.lastData.map { ctx.date.timeIntervalSince($0) } ?? 99
            let elapsed = (s.ended ? s.endMeta?.endDate ?? ctx.date : ctx.date).timeIntervalSince(s.startDate)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.duration(max(0, elapsed))).font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    HStack(spacing: 6) {
                        Circle().fill(s.ended ? Color.gray : age < 3 ? Color.green : Color.orange).frame(width: 8, height: 8)
                        Text(s.ended ? "训练已结束" : age < 3 ? "实时接收中 · \(s.kind.title)" : "等待手表数据（\(Int(min(age, 99))) 秒）")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if s.kind == .motion {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(store.chunks) 块 · \(store.sampleCount) 帧").font(.caption.monospacedDigit())
                        Text(store.missingChunks > 0 ? "缺 \(store.missingChunks) 块（结束后以完整文件补齐）" : "无丢块")
                            .font(.caption2).foregroundStyle(store.missingChunks > 0 ? .orange : .secondary)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 远程控制手表

    private var controls: some View {
        HStack {
            Button { Task { await command(paused ? .resume : .pause) } } label: {
                Label(paused ? "继续" : "暂停", systemImage: paused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button(role: .destructive) { confirmEnd = true } label: {
                Label("结束", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .disabled(sending)
        .confirmationDialog("结束并保存这次训练？", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("结束训练", role: .destructive) { Task { await command(.end) } }
        }
    }

    private func command(_ c: LiveLink.Command) async {
        sending = true
        defer { sending = false }
        guard let st = await WatchConnector.shared.send(c) else {
            commandError = "手表没有响应：请确认手表在身边、LuckyStar 正在运行"
            return
        }
        paused = st.state == .paused
        commandError = st.ok ? nil : st.error
    }

    // MARK: 健身

    @ViewBuilder private var motionBody: some View {
        let r = store.report
        LazyVGrid(columns: cols, spacing: 8) {
            StatTile(title: "组 / 次", value: "\(r?.sets.count ?? 0) / \(r?.totalReps ?? 0)", color: .orange)
            StatTile(title: "手表计次", value: "\(store.stats.reps)", unit: store.stats.inSet ? "组中" : "")
            StatTile(title: "心率", value: store.stats.heartRate > 0 ? "\(Int(store.stats.heartRate))" : "—", color: .red)
            StatTile(title: "手部总行程", value: Fmt.f1(r?.totalHandTravel ?? 0), unit: "米")
            StatTile(title: "爆发峰值", value: "\(Int(r?.peakExplosiveness ?? 0))", unit: "分", color: .yellow)
            StatTile(title: "能量", value: "\(Int(store.stats.energy))", unit: "千卡")
        }

        if let set = r?.sets.last, let rep = set.reps.last {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("最新一次 · 第 \(set.index) 组第 \(rep.index) 次").font(.title3.bold())
                    Spacer()
                    Text("爆发 \(Int(rep.explosiveness))").font(.callout.monospacedDigit()).foregroundStyle(.yellow)
                }
                TrajectoryReplay(rep: rep, axis: set.axis)
                    .frame(height: 280)
                LazyVGrid(columns: cols, spacing: 8) {
                    StatTile(title: "行程", value: Fmt.cm(rep.rangeOfMotion), unit: "cm", color: .orange)
                    StatTile(title: "峰值速度", value: Fmt.f2(rep.peakVelocity), unit: "m/s", color: .green)
                    StatTile(title: "峰值加速度", value: Fmt.f1(rep.peakAcceleration), unit: "m/s²")
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "figure.strengthtraining.traditional").font(.largeTitle).foregroundStyle(.secondary)
                Text("开始做动作后，这里会实时画出每一次的手部轨迹").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 30)
        }

        if !store.recentElevation.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("最近 10 秒 · 前臂抬角").font(.headline)
                Chart(Array(store.recentElevation.enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("t", Double(i) / 20), y: .value("°", v)).foregroundStyle(.orange)
                }
                .chartXAxis(.hidden)
                .frame(height: 110)
            }
        }

        if let r, !r.sets.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("本次训练").font(.title3.bold())
                ForEach(r.sets.reversed()) { set in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("第 \(set.index) 组 · \(set.reps.count) 次 · 均行程 \(Fmt.cm(set.averageRangeOfMotion)) cm · 均峰速 \(Fmt.f2(set.averagePeakVelocity)) m/s")
                            .font(.callout)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(set.reps) { rep in
                                    VStack(spacing: 2) {
                                        Text("#\(rep.index)").font(.caption2).foregroundStyle(.secondary)
                                        Text(Fmt.f2(rep.peakVelocity)).font(.caption.monospacedDigit())
                                    }
                                    .padding(6)
                                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }
                Text(String(format: "实时数据 %.0f Hz · 分析耗时 %.2f s · 快速爆发动作的峰值加速度和爆发评分可能偏低，训练结束后以手表 200 Hz 完整数据为准",
                            store.session?.sampleRate ?? LiveLink.streamRate, store.analysisCost))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 跑步

    @ViewBuilder private var runBody: some View {
        RouteMapView(points: store.route, follow: store.session?.ended == false)
            .frame(height: 340)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        LazyVGrid(columns: cols, spacing: 8) {
            StatTile(title: "距离", value: Fmt.km(max(store.routeSummary.distance, store.stats.distance)), unit: "公里", color: .green)
            StatTile(title: "当前配速", value: RouteAnalyzer.formatPace(store.currentPace), color: .orange)
            StatTile(title: "平均配速", value: RouteAnalyzer.formatPace(store.routeSummary.averagePace))
            StatTile(title: "心率", value: store.stats.heartRate > 0 ? "\(Int(store.stats.heartRate))" : "—", color: .red)
            StatTile(title: "步频", value: "\(Int(store.stats.cadence))", unit: "步/分", color: .cyan)
            StatTile(title: "步数", value: "\(store.stats.steps)")
        }
        if !store.routeSummary.splits.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("分段").font(.headline)
                ForEach(store.routeSummary.splits) { s in
                    HStack {
                        Text(s.meters >= 1000 ? "第 \(s.index) 公里" : String(format: "当前 %.0f 米", s.meters))
                        Spacer()
                        Text(RouteAnalyzer.formatPace(s.pace)).monospacedDigit()
                    }
                    .font(.callout)
                }
            }
        }
        Text("GPS 点 \(store.route.count) 个 · 手表定位，iPhone 实时绘制").font(.caption2).foregroundStyle(.secondary)
    }

    // MARK: 结束

    private func endedCard(_ s: LiveSessionStore.Session) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("已保存到训练记录。手表的完整数据到达后会自动更新为最终版本。", systemImage: "checkmark.circle.fill")
                .font(.footnote).foregroundStyle(.green)
            HStack {
                if library.reports.contains(where: { $0.id == s.id }) {
                    NavigationLink(value: s.id) { Label("查看完整分析", systemImage: "chart.xyaxis.line") }
                        .buttonStyle(.borderedProminent)
                }
                Button("关闭") { store.dismiss() }.buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}
