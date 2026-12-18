import Charts
import MotionKit
import SwiftUI

struct SessionDetailView: View {
    let report: SessionReport
    @State private var sharing = false

    enum Channel: String, CaseIterable, Identifiable {
        case acc = "加速度", gyro = "陀螺仪", attitude = "姿态", wrist = "手腕"
        var id: String { rawValue }
    }

    @State private var channel: Channel = .acc

    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: cols, spacing: 8) {
                    StatTile(title: "时长", value: Fmt.duration(report.meta.duration))
                    StatTile(title: "组 / 次", value: "\(report.sets.count) / \(report.totalReps)", color: .orange)
                    StatTile(title: "有效运动", value: Fmt.duration(report.activeTime))
                    StatTile(title: "步数", value: "\(report.meta.steps)", color: .cyan)
                    StatTile(title: "距离", value: Fmt.km(report.meta.distanceMeters), unit: "公里", color: .green)
                    StatTile(title: "平均心率", value: report.meta.averageHeartRate.map { "\(Int($0))" } ?? "—", color: .red)
                    StatTile(title: "手部总行程", value: Fmt.f1(report.totalHandTravel), unit: "米")
                    StatTile(title: "爆发峰值", value: "\(Int(report.peakExplosiveness))", unit: "分", color: .yellow)
                    StatTile(title: "采样", value: "\(Int(report.meta.sampleRate))", unit: "Hz")
                }

                if report.totalReps > 0 {
                    TrajectoryReplayCard(report: report)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("动作波形").font(.title3.bold())
                    Picker("通道", selection: $channel) {
                        ForEach(Channel.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    WaveformChart(report: report, channel: channel)
                        .frame(height: 220)
                    Text("橙色底色为自动识别出的训练组").font(.caption).foregroundStyle(.secondary)
                }

                if !report.sets.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("组与动作").font(.title3.bold())
                        ForEach(report.sets) { set in
                            SetCard(report: report, set: set)
                        }
                    }
                } else {
                    ContentUnavailableView("未识别到训练组", systemImage: "waveform.path.ecg",
                                           description: Text("这次记录里没有明显的重复动作，波形仍可查看。"))
                }

                if report.meta.isDemo {
                    Label("这是合成的演示数据", systemImage: "wand.and.stars")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .navigationTitle(report.meta.activityName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $sharing) { ComposePostView(workout: WorkoutSummary(report: report)) }
        .toolbar {
            Button { sharing = true } label: { Label("分享到朋友圈", systemImage: "person.2") }
            // 导出原始数据给 Mac 端 scripts/ls-analyze.sh 深度分析（AirDrop / 文件）
            ShareLink(items: [SessionLibrary.dataURL(report.id), SessionLibrary.metaURL(report.id), SessionLibrary.reportURL(report.id)]
                .filter { FileManager.default.fileExists(atPath: $0.path) }) {
                Image(systemName: "square.and.arrow.up")
            }
        }
    }
}

struct WaveformChart: View {
    let report: SessionReport
    let channel: SessionDetailView.Channel

    private struct Pt: Identifiable {
        let id: Int
        let t: Double
        let v: Double
        let series: String
    }

    private var points: [Pt] {
        let w = report.waveform
        let channels: [(String, [Double])]
        switch channel {
        case .acc: channels = [("X", w.accX), ("Y", w.accY), ("Z", w.accZ), ("模长", w.accMag)]
        case .gyro: channels = [("X", w.gyroX), ("Y", w.gyroY), ("Z", w.gyroZ), ("模长", w.gyroMag)]
        case .wrist: channels = [("前臂抬角", w.elevation), ("腕部旋转", w.roll)]
        case .attitude: channels = [("横滚", w.attRoll), ("俯仰", w.attPitch), ("偏航", w.attYaw)]
        }
        var out: [Pt] = []
        out.reserveCapacity(w.t.count * channels.count)
        for (c, (name, vals)) in channels.enumerated() {
            for i in 0..<min(vals.count, w.t.count) {
                out.append(Pt(id: c * 100_000 + i, t: w.t[i], v: vals[i], series: name))
            }
        }
        return out
    }

    var body: some View {
        Chart {
            ForEach(report.sets) { set in
                RectangleMark(xStart: .value("t", set.startTime), xEnd: .value("t", set.endTime))
                    .foregroundStyle(.orange.opacity(0.12))
            }
            ForEach(points) { p in
                LineMark(x: .value("时间", p.t), y: .value("值", p.v))
                    .foregroundStyle(by: .value("通道", p.series))
                    .lineStyle(StrokeStyle(lineWidth: p.series == "模长" ? 1.6 : 1))
            }
        }
        .chartForegroundStyleScale(domain: seriesNames, range: seriesColors)
        .chartXAxisLabel("秒")
        .chartYAxisLabel(unit)
    }

    private var seriesNames: [String] {
        switch channel {
        case .wrist: ["前臂抬角", "腕部旋转"]
        case .attitude: ["横滚", "俯仰", "偏航"]
        default: ["X", "Y", "Z", "模长"]
        }
    }
    private var seriesColors: [Color] {
        switch channel {
        case .wrist: [.orange, .cyan]
        case .attitude: [.red, .green, .blue]
        default: [.red.opacity(0.7), .green.opacity(0.7), .blue.opacity(0.7), .primary]
        }
    }
    private var unit: String {
        switch channel { case .acc: "g"; case .gyro: "°/s"; case .wrist, .attitude: "°" }
    }
}

struct SetCard: View {
    let report: SessionReport
    let set: SetReport

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("第 \(set.index) 组").font(.headline)
                Text("\(set.reps.count) 次").foregroundStyle(.orange).font(.headline)
                Spacer()
                Text("\(Fmt.duration(set.duration)) · 节奏 \(Fmt.f1(set.period))s")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                StatTile(title: "平均行程", value: Fmt.cm(set.averageRangeOfMotion), unit: "cm")
                StatTile(title: "平均峰速", value: Fmt.f2(set.averagePeakVelocity), unit: "m/s")
                StatTile(title: "速度损失", value: "\(Int(set.velocityLossPercent))", unit: "%",
                         color: set.velocityLossPercent > 25 ? .red : .primary)
            }

            // 逐次峰值速度：速度下降说明疲劳累积
            Chart(set.reps) { r in
                BarMark(x: .value("次", "\(r.index)"), y: .value("峰值速度", r.peakVelocity))
                    .foregroundStyle(Color.orange.gradient)
                    .annotation(position: .top) {
                        Text(Fmt.f2(r.peakVelocity)).font(.system(size: 8)).foregroundStyle(.secondary)
                    }
            }
            .chartYAxisLabel("m/s")
            .frame(height: 120)

            ForEach(set.reps) { r in
                NavigationLink {
                    RepDetailView(report: report, set: set, rep: r)
                } label: {
                    HStack {
                        Text("#\(r.index)").font(.subheadline.monospacedDigit()).frame(width: 30, alignment: .leading)
                        Text("行程 \(Fmt.cm(r.rangeOfMotion))cm")
                        Text("峰速 \(Fmt.f2(r.peakVelocity))")
                        Spacer()
                        ExplosiveBadge(score: r.explosiveness)
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.primary)
                }
            }
            Text("计次依据：\(set.signalKind.rawValue)").font(.caption2).foregroundStyle(.secondary)
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ExplosiveBadge: View {
    let score: Double
    var body: some View {
        Label("\(Int(score))", systemImage: "bolt.fill")
            .font(.caption.bold().monospacedDigit())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
    }
    private var color: Color { score >= 70 ? .red : score >= 45 ? .orange : .gray }
}

/// 训练详情顶部：逐次切换、回放手部轨迹。
struct TrajectoryReplayCard: View {
    let report: SessionReport
    @State private var index = 0
    @State private var token = 0

    private var items: [(set: SetReport, rep: RepReport)] {
        report.sets.flatMap { s in s.reps.map { (s, $0) } }
    }

    var body: some View {
        let all = items
        if !all.isEmpty {
            let i = min(index, all.count - 1)
            let (set, rep) = all[i]
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("手部轨迹").font(.title3.bold())
                    Spacer()
                    NavigationLink {
                        RepDetailView(report: report, set: set, rep: rep)
                    } label: {
                        Label("这次详情", systemImage: "chevron.right").labelStyle(.titleAndIcon).font(.callout)
                    }
                }
                TrajectoryReplay(rep: rep, axis: set.axis, replayToken: token)
                    .frame(height: 300)
                HStack(spacing: 14) {
                    Button { index = i - 1 } label: { Image(systemName: "chevron.left.circle.fill") }
                        .disabled(i == 0)
                    VStack(spacing: 2) {
                        Text("第 \(set.index) 组 · 第 \(rep.index) 次（共 \(all.count) 次）")
                            .font(.subheadline.bold())
                        Text("行程 \(Fmt.cm(rep.rangeOfMotion)) cm · 峰速 \(Fmt.f2(rep.peakVelocity)) m/s · 爆发 \(Int(rep.explosiveness))")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    Button { token += 1 } label: { Image(systemName: "play.circle.fill") }
                    Button { index = i + 1 } label: { Image(systemName: "chevron.right.circle.fill") }
                        .disabled(i >= all.count - 1)
                }
                .font(.title2)
                .buttonStyle(.borderless)
                Text("拖动旋转视角 · 双指缩放 · 绿点为起点，颜色由橙到青表示时间").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
