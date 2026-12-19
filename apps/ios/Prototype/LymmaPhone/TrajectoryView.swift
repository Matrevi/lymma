import MotionKit
import SwiftUI

/// 三维手部轨迹（世界系，z 竖直向上）。拖动旋转、双指缩放。
/// progress < 1 时只画到对应进度（用于回放），其余部分以淡色显示。
struct TrajectoryView: View {
    let points: [Vec3]
    let axis: Vec3
    var progress: Double = 1

    @State private var yaw = -0.6
    @State private var pitch = 0.35
    @State private var dragStart: (Double, Double)?
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let extent = max(0.05, points.map(\.length).max() ?? 0.1)
            let scale = Double(min(size.width, size.height)) * 0.38 / extent * zoom * pinch

            func project(_ p: Vec3) -> CGPoint {
                // 先绕 z 转 yaw，再绕 x 转 pitch，正交投影
                let cy = cos(yaw), sy = sin(yaw)
                let x1 = p.x * cy - p.y * sy
                let y1 = p.x * sy + p.y * cy
                let z2 = y1 * sin(pitch) + p.z * cos(pitch)
                return CGPoint(x: center.x + x1 * scale, y: center.y - z2 * scale)
            }

            // 坐标轴（10 cm）
            let axes: [(Vec3, Color, String)] = [(Vec3(0.1, 0, 0), .red, "X"), (Vec3(0, 0.1, 0), .green, "Y"), (Vec3(0, 0, 0.1), .blue, "Z↑")]
            for (v, c, name) in axes {
                var p = Path()
                p.move(to: project(.zero)); p.addLine(to: project(v))
                ctx.stroke(p, with: .color(c.opacity(0.6)), lineWidth: 1)
                ctx.draw(Text(name).font(.caption2).foregroundStyle(c), at: project(v * 1.15))
            }
            // 主运动轴
            var ax = Path()
            ax.move(to: project(axis * -extent)); ax.addLine(to: project(axis * extent))
            ctx.stroke(ax, with: .color(.orange.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            guard points.count > 1 else {
                ctx.draw(Text("这次动作没有轨迹数据").font(.footnote).foregroundStyle(.secondary), at: center)
                return
            }
            let last = Double(points.count - 1)
            let head = max(0, min(1, progress)) * last          // 回放到的位置（可为小数）

            // 未播放的部分：淡色整条
            if head < last {
                var ghost = Path()
                ghost.move(to: project(points[0]))
                for p in points.dropFirst() { ghost.addLine(to: project(p)) }
                ctx.stroke(ghost, with: .color(.secondary.opacity(0.25)), lineWidth: 2)
            }
            // 已播放的部分：按时间渐变
            let full = Int(head)
            for i in stride(from: 1, through: full, by: 1) {
                var seg = Path()
                seg.move(to: project(points[i - 1])); seg.addLine(to: project(points[i]))
                ctx.stroke(seg, with: .color(Self.color(Double(i) / last)), lineWidth: 3)
            }
            var tip = points[full]
            if full < points.count - 1 {
                let f = head - Double(full)
                tip = points[full] + (points[full + 1] - points[full]) * f
                var seg = Path()
                seg.move(to: project(points[full])); seg.addLine(to: project(tip))
                ctx.stroke(seg, with: .color(Self.color(head / last)), lineWidth: 3)
            }

            let s = project(points[0])
            ctx.fill(Path(ellipseIn: CGRect(x: s.x - 5, y: s.y - 5, width: 10, height: 10)), with: .color(.green))
            if head < last {
                let t = project(tip)
                ctx.fill(Path(ellipseIn: CGRect(x: t.x - 6, y: t.y - 6, width: 12, height: 12)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: t.x - 4, y: t.y - 4, width: 8, height: 8)), with: .color(Self.color(head / last)))
            }
            ctx.draw(Text("\(Fmt.cm(extent * 2)) cm 范围").font(.caption2).foregroundStyle(.secondary),
                     at: CGPoint(x: size.width - 50, y: size.height - 10))
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { g in
                    if dragStart == nil { dragStart = (yaw, pitch) }
                    yaw = dragStart!.0 + g.translation.width / 120
                    pitch = max(-1.5, min(1.5, dragStart!.1 + g.translation.height / 120))
                }
                .onEnded { _ in dragStart = nil }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .updating($pinch) { v, s, _ in s = v.magnification }
                .onEnded { v in zoom = max(0.3, min(5, zoom * v.magnification)) }
        )
    }

    /// 起点橙 → 终点青
    static func color(_ f: Double) -> Color { Color(hue: 0.08 + 0.5 * f, saturation: 0.9, brightness: 0.95) }
}

/// 轨迹回放：按真实节奏（放慢 1.5 倍，至少 1.5 秒）把一次动作画出来。
struct TrajectoryReplay: View {
    let rep: RepReport
    let axis: Vec3
    /// 外部改变这个值就重新播放一次
    var replayToken: Int = 0

    @State private var start: Date?

    private var length: Double { min(6, max(1.5, rep.duration * 1.5)) }

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { tl in
            let p = start.map { min(1, tl.date.timeIntervalSince($0) / length) } ?? 1
            TrajectoryView(points: rep.trajectory, axis: axis, progress: p)
        }
        .onAppear(perform: play)
        .onChange(of: rep.id) { play() }
        .onChange(of: replayToken) { play() }
    }

    private func play() {
        let begin = Date()
        start = begin
        let len = length
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(len + 0.05))
            if start == begin { start = nil }
        }
    }
}
