import MotionKit
import SwiftUI

// MARK: - 开始

struct StartView: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        NavigationStack {
            List {
                ForEach(WorkoutMode.all) { mode in
                    Button {
                        Task { await workout.start(mode: mode) }
                    } label: {
                        Label(mode.title, systemImage: mode.symbol)
                            .font(.headline)
                            .padding(.vertical, 6)
                    }
                    .disabled(workout.phase == .starting)
                }
                NavigationLink {
                    DiagnosticsView()
                } label: {
                    Label("传感器自检", systemImage: "stethoscope")
                        .padding(.vertical, 6)
                }
                .disabled(workout.phase == .starting)
                if let err = workout.errorMessage {
                    Text(err).font(.footnote).foregroundStyle(.red)
                }
                Toggle("组结束轻触提示", isOn: $workout.hapticOnSetEnd)
                    .font(.footnote)
                Toggle("实时推送到 iPhone", isOn: Binding(
                    get: { LiveStreamer.shared.streamToPhone },
                    set: { LiveStreamer.shared.streamToPhone = $0 }
                ))
                .font(.footnote)
            }
            .navigationTitle("LuckyStar")
        }
        .task { await workout.requestAuthorization() }
    }
}

// MARK: - 训练中（横向翻页：控制 / 指标 / 波形 / 手腕）

struct SessionView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @State private var page = 1

    var body: some View {
        TabView(selection: $page) {
            ControlsPage().tag(0)
            if workout.kind == .route {
                RunMetricsPage().tag(1)
            } else {
                MetricsPage().tag(1)
                WaveformPage().tag(2)
                WristPage().tag(3)
            }
        }
        .tabViewStyle(.page)
    }
}

struct ControlsPage: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        VStack(spacing: 12) {
            Button {
                workout.end()
            } label: {
                Label("结束", systemImage: "xmark")
            }
            .tint(.red)
            .disabled(workout.phase == .finishing)

            Button {
                workout.togglePause()
            } label: {
                Label(workout.phase == .paused ? "继续" : "暂停",
                      systemImage: workout.phase == .paused ? "play.fill" : "pause.fill")
            }
            .tint(.yellow)
            if workout.phase == .finishing {
                ProgressView("保存中…")
            }
        }
        .padding()
    }
}

struct MetricsPage: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower

    var body: some View {
        TimelineView(.periodic(from: .now, by: lowPower ? 1 : 0.5)) { ctx in
            VStack(alignment: .leading, spacing: 2) {
                Text(elapsed(at: ctx.date))
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.yellow)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(workout.live.repCount)")
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    Text("次 · 第\(workout.live.setCount + (workout.live.inSet ? 1 : 0))组")
                        .font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Circle()
                        .fill(workout.live.inSet ? Color.green : Color.gray)
                        .frame(width: 8, height: 8)
                }
                metric("heart.fill", .red, "\(Int(workout.heartRate))", "次/分")
                metric("figure.walk", .cyan, "\(workout.steps)", "步")
                metric("point.topleft.down.to.point.bottomright.curvepath", .green,
                       String(format: "%.2f", workout.distance / 1000), "公里")
                metric("bolt.fill", .orange,
                       String(format: "%.1f", workout.live.lastRepPeakAccel), "m/s² 上次爆发")
                LinkBadge()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
        }
    }

    private func elapsed(at date: Date) -> String {
        guard let start = workout.startDate else { return "00:00" }
        let s = Int(date.timeIntervalSince(start))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private func metric(_ symbol: String, _ color: Color, _ value: String, _ unit: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 16)
            Text(value).font(.system(.body, design: .rounded).monospacedDigit())
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// 跑步 / 步行：距离、配速、心率、步频、GPS 状态（不记录手部轨迹）。
struct RunMetricsPage: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower

    var body: some View {
        TimelineView(.periodic(from: .now, by: lowPower ? 1 : 0.5)) { ctx in
            VStack(alignment: .leading, spacing: 2) {
                Text(elapsed(at: ctx.date))
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.yellow)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.2f", workout.distance / 1000))
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    Text("公里").font(.footnote).foregroundStyle(.secondary)
                }
                row("speedometer", .green, RouteAnalyzer.formatPace(workout.currentPace), "当前配速")
                row("gauge.with.needle", .mint, RouteAnalyzer.formatPace(workout.averagePace), "平均配速")
                row("heart.fill", .red, "\(Int(workout.heartRate))", "次/分")
                row("shoeprints.fill", .cyan, "\(Int(workout.cadence))", "步/分 · \(workout.steps) 步")
                Text("\(workout.gpsStatus) · \(workout.gpsPoints) 点")
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                LinkBadge()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
        }
    }

    private func elapsed(at date: Date) -> String {
        guard let start = workout.startDate else { return "00:00" }
        let s = Int(date.timeIntervalSince(start))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private func row(_ symbol: String, _ color: Color, _ value: String, _ unit: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 16)
            Text(value).font(.system(.body, design: .rounded).monospacedDigit())
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// 实时推送到 iPhone 的状态。
struct LinkBadge: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        let ok = workout.linkSent > 0 || workout.kind == .route
        HStack(spacing: 3) {
            Image(systemName: "iphone.radiowaves.left.and.right")
            Text(workout.kind == .motion ? "实时 \(workout.linkSent) 块" + (workout.linkDropped > 0 ? " · 丢 \(workout.linkDropped)" : "") : "实时推送中")
        }
        .font(.system(size: 10))
        .foregroundStyle(ok ? Color.green : Color.secondary)
    }
}

/// 最近 3 秒的实时波形：加速度、陀螺仪、主轴速度。
struct WaveformPage: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            trace("加速度 g", workout.waveform.acc, .orange, range: 0...max(0.5, workout.waveform.acc.max() ?? 0))
            trace("陀螺仪 °/s", workout.waveform.gyro, .cyan, range: 0...max(90, workout.waveform.gyro.max() ?? 0))
            let vmax = max(0.3, workout.waveform.vel.map(abs).max() ?? 0)
            trace("速度 m/s", workout.waveform.vel, .green, range: -vmax...vmax)
        }
        .padding(.horizontal, 4)
    }

    private func trace(_ title: String, _ values: [Double], _ color: Color, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            Canvas { ctx, size in
                guard values.count > 1 else { return }
                var path = Path()
                let span = range.upperBound - range.lowerBound
                for (i, v) in values.enumerated() {
                    let x = size.width * CGFloat(i) / CGFloat(LiveWaveform.capacity - 1)
                    let y = size.height * (1 - CGFloat((v - range.lowerBound) / span))
                    i == 0 ? path.move(to: .init(x: x, y: y)) : path.addLine(to: .init(x: x, y: y))
                }
                ctx.stroke(path, with: .color(color), lineWidth: 1.5)
            }
            .frame(height: 36)
        }
    }
}

/// 手腕角度：前臂抬角 + 腕部旋转，用一个可视化的“表盘姿态”指示。
struct WristPage: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(.gray.opacity(0.3), lineWidth: 2)
                Capsule()
                    .fill(.orange)
                    .frame(width: 70, height: 10)
                    .rotationEffect(.degrees(-workout.live.elevation))
                RoundedRectangle(cornerRadius: 6)
                    .stroke(.cyan, lineWidth: 3)
                    .frame(width: 28, height: 34)
                    .rotation3DEffect(.degrees(workout.live.roll), axis: (x: 1, y: 0, z: 0))
            }
            .frame(width: 90, height: 90)
            HStack {
                VStack {
                    Text(String(format: "%.0f°", workout.live.elevation)).font(.title3.monospacedDigit())
                    Text("前臂抬角").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                VStack {
                    Text(String(format: "%.0f°", workout.live.roll)).font(.title3.monospacedDigit())
                    Text("腕部旋转").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
        }
    }
}

// MARK: - 总结

struct SummaryView: View {
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("训练完成").font(.headline)
                if let m = workout.lastMeta {
                    row("时长", duration(m.duration))
                    if m.resolvedKind == .motion {
                        row("动作", "\(workout.live.repCount) 次 / \(workout.live.setCount) 组")
                    } else {
                        row("平均配速", RouteAnalyzer.formatPace(workout.averagePace))
                    }
                    row("步数", "\(m.steps)")
                    row("距离", String(format: "%.2f 公里", m.distanceMeters / 1000))
                    row("能量", String(format: "%.0f 千卡", m.activeEnergyKcal))
                    if let hr = m.averageHeartRate { row("平均心率", "\(Int(hr))") }
                    if m.resolvedKind == .motion {
                        row("采样", "采集 \(Int(m.captureRate ?? m.sampleRate)) Hz · 传输 \(Int(m.sampleRate)) Hz · \(m.sampleCount) 帧")
                    } else {
                        row("GPS", "\(m.sampleCount) 个点")
                    }
                }
                Label(workout.kind == .route ? "已同步到 iPhone，打开 iPhone 查看地图路线与配速" : "已同步到 iPhone，打开 iPhone 查看轨迹、波形与爆发分析",
                      systemImage: "iphone.and.arrow.forward")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("完成") { workout.dismissSummary() }
                    .padding(.top, 4)
            }
            .padding(.horizontal)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).monospacedDigit()
        }
        .font(.footnote)
    }

    private func duration(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
