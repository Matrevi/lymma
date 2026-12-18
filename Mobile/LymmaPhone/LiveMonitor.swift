import Charts
import MotionKit
import SwiftUI
import WatchConnectivity

/// 接收手表 10 Hz 实时数据包，保留最近 10 秒用于绘图，全部记录可导出 CSV。
@MainActor
final class LiveMonitor: ObservableObject {
    static let shared = LiveMonitor()

    @Published private(set) var latest: LivePacket?
    @Published private(set) var window: [LivePacket] = []
    @Published private(set) var lastReceived: Date?
    @Published private(set) var received = 0
    private(set) var log: [LivePacket] = []
    private var lastPrint = Date.distantPast

    func ingest(_ p: LivePacket) {
        latest = p
        lastReceived = Date()
        received += 1
        window.append(p)
        if window.count > 100 { window.removeFirst(window.count - 100) }
        log.append(p)
        if log.count > 72_000 { log.removeFirst(log.count - 72_000) } // 约 2 小时
        if Date().timeIntervalSince(lastPrint) >= 1 {
            lastPrint = Date()
            print("[LS-PHONE] 收到 \(p.summary)")
        }
    }

    func clear() {
        window = []; log = []; received = 0; latest = nil
    }

    func exportCSV() -> URL? {
        guard !log.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("live-\(Int(Date().timeIntervalSince1970)).csv")
        let body = ([LivePacket.csvHeader] + log.map(\.csvRow)).joined(separator: "\n")
        try? body.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct LiveMonitorView: View {
    @ObservedObject private var monitor = LiveMonitor.shared
    @State private var csvURL: URL?
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                connectionCard

                if let p = monitor.latest {
                    LazyVGrid(columns: cols, spacing: 8) {
                        StatTile(title: "采样率", value: "\(Int(p.rate))", unit: "Hz", color: p.rate > 85 ? .green : .orange)
                        StatTile(title: "动作", value: "\(p.reps)", unit: "次 · \(p.sets)组", color: .orange)
                        StatTile(title: "主轴速度", value: Fmt.f2(p.velocity), unit: "m/s")
                        StatTile(title: "步数", value: "\(p.steps)", color: .cyan)
                        StatTile(title: "距离", value: "\(Int(p.distance))", unit: "m", color: .green)
                        StatTile(title: "心率", value: p.heartRate > 0 ? "\(Int(p.heartRate))" : "—", color: .red)
                        StatTile(title: "前臂抬角", value: "\(Int(p.elevation))", unit: "°")
                        StatTile(title: "腕部旋转", value: "\(Int(p.wristRoll))", unit: "°")
                        StatTile(title: "上次爆发", value: Fmt.f1(p.lastPeakAccel), unit: "m/s²", color: .yellow)
                    }
                    chart("姿态（横滚 / 俯仰 / 偏航）", "°", [
                        ("横滚", .red, { $0.attitude.roll }), ("俯仰", .green, { $0.attitude.pitch }), ("偏航", .blue, { $0.attitude.yaw }),
                    ])
                    chart("陀螺仪", "°/s", [
                        ("x", .red, { $0.gyro.x }), ("y", .green, { $0.gyro.y }), ("z", .blue, { $0.gyro.z }),
                    ])
                    chart("用户加速度", "g", [
                        ("x", .red, { $0.acc.x }), ("y", .green, { $0.acc.y }), ("z", .blue, { $0.acc.z }),
                    ])
                    chart("手腕角度 · 主轴速度×100", "°", [
                        ("前臂抬角", .orange, { $0.elevation }), ("腕部旋转", .cyan, { $0.wristRoll }), ("速度×100", .purple, { $0.velocity * 100 }),
                    ])
                } else {
                    ContentUnavailableView("等待手表数据", systemImage: "applewatch.radiowaves.left.and.right",
                                           description: Text("在手表上打开「传感器自检」或开始一次训练，并保持本页面在前台。"))
                }
            }
            .padding()
        }
        .navigationTitle("实时监测")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup {
                if let csvURL {
                    ShareLink(item: csvURL) { Image(systemName: "square.and.arrow.up") }
                }
                Menu {
                    Button("生成 CSV（\(monitor.log.count) 行）", systemImage: "tablecells") { csvURL = monitor.exportCSV() }
                    Button("清空", systemImage: "trash", role: .destructive) { monitor.clear(); csvURL = nil }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .onReceive(timer) { now = $0 }
    }

    private var connectionCard: some View {
        let s = WCSession.isSupported() ? WCSession.default : nil
        let age = monitor.lastReceived.map { now.timeIntervalSince($0) }
        let live = (age ?? 99) < 2
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(live ? Color.green : Color.gray).frame(width: 10, height: 10)
                Text(live ? "实时连接中 · \(monitor.latest?.mode == "workout" ? "训练" : "自检")模式" : "未收到数据").font(.headline)
                Spacer()
                Text("\(monitor.received) 包").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text("已配对:\(yn(s?.isPaired)) · 手表App:\(yn(s?.isWatchAppInstalled)) · 可达:\(yn(s?.isReachable)) · 激活:\(yn(s?.activationState == .activated))")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func yn(_ b: Bool?) -> String { b == true ? "是" : "否" }

    private func chart(_ title: String, _ unit: String, _ series: [(String, Color, (LivePacket) -> Double)]) -> some View {
        struct Pt: Identifiable { let id: Int; let t: Double; let v: Double; let s: String }
        var pts: [Pt] = []
        for (k, (name, _, f)) in series.enumerated() {
            for (i, p) in monitor.window.enumerated() { pts.append(Pt(id: k * 1000 + i, t: p.t, v: f(p), s: name)) }
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Chart(pts) { p in
                LineMark(x: .value("s", p.t), y: .value(unit, p.v))
                    .foregroundStyle(by: .value("通道", p.s))
            }
            .chartForegroundStyleScale(domain: series.map(\.0), range: series.map(\.1))
            .chartYAxisLabel(unit)
            .frame(height: 130)
        }
    }
}
