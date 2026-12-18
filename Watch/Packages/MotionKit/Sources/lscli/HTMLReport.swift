import Foundation
import MotionKit

/// 生成单文件 HTML 报告（内联 SVG，无外部依赖，可离线打开）。
enum HTMLReport {
    static func render(report: SessionReport, title: String, text: String) -> String {
        let w = report.waveform
        let bands = report.sets.map { ($0.startTime, $0.endTime) }
        var body = ""
        body += "<h1>LuckyStar 训练分析</h1><p class=sub>\(esc(title))</p>"
        body += tiles(report)
        body += "<h2>还原动作波形</h2>"
        body += chart("用户加速度 (g)", t: w.t, series: [("x", w.accX, "#e5484d"), ("y", w.accY, "#30a46c"), ("z", w.accZ, "#3e63dd"), ("模长", w.accMag, "#888")], bands: bands)
        body += chart("陀螺仪 (°/s)", t: w.t, series: [("x", w.gyroX, "#e5484d"), ("y", w.gyroY, "#30a46c"), ("z", w.gyroZ, "#3e63dd")], bands: bands)
        body += chart("姿态 (°)", t: w.t, series: [("横滚", w.attRoll, "#e5484d"), ("俯仰", w.attPitch, "#30a46c"), ("偏航", w.attYaw, "#3e63dd")], bands: bands)
        body += chart("手腕角度 (°)", t: w.t, series: [("前臂抬角", w.elevation, "#f76b15"), ("腕部旋转", w.roll, "#00a2c7")], bands: bands)

        for set in report.sets {
            body += "<h2>第 \(set.index) 组 · \(set.reps.count) 次 · 速度损失 \(Int(set.velocityLossPercent))%</h2>"
            body += bar("每次峰值速度 (m/s)", set.reps.map { ("\($0.index)", $0.peakVelocity) })
            body += "<div class=grid>"
            for r in set.reps {
                body += "<div class=card><b>#\(r.index)</b> 行程 \(String(format: "%.1f", r.rangeOfMotion * 100)) cm · 峰速 \(String(format: "%.2f", r.peakVelocity)) m/s · 爆发 \(Int(r.explosiveness))"
                body += trajectory(r.trajectory, axis: set.axis)
                body += mini(r.velocityCurve, color: "#30a46c", label: "主轴速度")
                body += "</div>"
            }
            body += "</div>"
        }
        body += "<h2>文本报告</h2><pre>\(esc(text))</pre>"
        return """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>训练分析 \(esc(title))</title>
        <style>
        :root{--bg:#fff;--fg:#1c1c1e;--mut:#6e6e73;--card:#f2f2f7;--grid:#e5e5ea}
        @media (prefers-color-scheme:dark){:root{--bg:#111;--fg:#f2f2f7;--mut:#98989d;--card:#1c1c1e;--grid:#2c2c2e}}
        body{background:var(--bg);color:var(--fg);font:14px -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;margin:0 auto;max-width:1100px;padding:16px}
        h1{margin:0}.sub{color:var(--mut);margin-top:4px}h2{margin-top:28px}
        .tiles{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:8px;margin-top:16px}
        .tile{background:var(--card);border-radius:10px;padding:10px}.tile small{color:var(--mut);display:block}.tile b{font-size:20px;font-variant-numeric:tabular-nums}
        .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:10px}
        .card{background:var(--card);border-radius:10px;padding:10px;font-size:12px}
        svg{width:100%;height:auto;display:block}svg text{fill:var(--mut);font-size:10px}
        .legend span{margin-right:12px;font-size:12px}.legend i{display:inline-block;width:10px;height:3px;margin-right:4px;vertical-align:middle}
        pre{background:var(--card);padding:12px;border-radius:10px;overflow-x:auto;font-size:12px}
        </style></head><body>\(body)</body></html>
        """
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    static func tiles(_ r: SessionReport) -> String {
        let m = r.meta
        let items: [(String, String)] = [
            ("时长", String(format: "%.0f s", m.duration)), ("组 / 次", "\(r.sets.count) / \(r.totalReps)"),
            ("步数", "\(m.steps)"), ("距离", String(format: "%.2f km", m.distanceMeters / 1000)),
            ("手部总行程", String(format: "%.2f m", r.totalHandTravel)), ("爆发峰值", "\(Int(r.peakExplosiveness)) 分"),
            ("平均心率", m.averageHeartRate.map { "\(Int($0))" } ?? "—"), ("采样", "\(Int(m.sampleRate)) Hz"),
        ]
        return "<div class=tiles>" + items.map { "<div class=tile><small>\($0.0)</small><b>\(esc($0.1))</b></div>" }.joined() + "</div>"
    }

    static func chart(_ title: String, t: [Double], series: [(String, [Double], String)], bands: [(Double, Double)]) -> String {
        guard let t0 = t.first, let t1 = t.last, t1 > t0 else { return "" }
        let W = 1000.0, H = 180.0, L = 40.0, B = 18.0
        let all = series.flatMap(\.1)
        var lo = all.min() ?? 0, hi = all.max() ?? 1
        if hi - lo < 1e-9 { hi += 1; lo -= 1 }
        func X(_ v: Double) -> Double { L + (v - t0) / (t1 - t0) * (W - L - 4) }
        func Y(_ v: Double) -> Double { 4 + (1 - (v - lo) / (hi - lo)) * (H - B - 8) }
        var s = "<h3>\(esc(title))</h3><div class=legend>" + series.map { "<span><i style='background:\($0.2)'></i>\(esc($0.0))</span>" }.joined() + "</div>"
        s += "<svg viewBox='0 0 \(Int(W)) \(Int(H))'>"
        for (a, b) in bands { s += "<rect x='\(X(a))' y='0' width='\(max(1, X(b) - X(a)))' height='\(H - B)' fill='#f76b15' opacity='0.1'/>" }
        for k in 0...4 {
            let v = lo + (hi - lo) * Double(k) / 4
            s += "<line x1='\(L)' x2='\(W)' y1='\(Y(v))' y2='\(Y(v))' stroke='var(--grid)'/><text x='2' y='\(Y(v) + 3)'>\(String(format: "%.1f", v))</text>"
        }
        for k in 0...5 {
            let v = t0 + (t1 - t0) * Double(k) / 5
            s += "<text x='\(X(v) - 10)' y='\(H - 4)'>\(String(format: "%.0fs", v))</text>"
        }
        for (_, ys, color) in series {
            let pts = zip(t, ys).map { String(format: "%.1f,%.1f", X($0), Y($1)) }.joined(separator: " ")
            s += "<polyline points='\(pts)' fill='none' stroke='\(color)' stroke-width='1'/>"
        }
        return s + "</svg>"
    }

    static func bar(_ title: String, _ items: [(String, Double)]) -> String {
        guard let mx = items.map(\.1).max(), mx > 0 else { return "" }
        let W = 1000.0, H = 120.0, bw = W / Double(items.count)
        var s = "<h3>\(esc(title))</h3><svg viewBox='0 0 \(Int(W)) \(Int(H))'>"
        for (i, (k, v)) in items.enumerated() {
            let h = v / mx * (H - 30)
            s += "<rect x='\(Double(i) * bw + bw * 0.15)' y='\(H - 16 - h)' width='\(bw * 0.7)' height='\(h)' rx='3' fill='#f76b15'/>"
            s += "<text x='\(Double(i) * bw + bw * 0.4)' y='\(H - 2)'>\(k)</text><text x='\(Double(i) * bw + bw * 0.3)' y='\(H - 20 - h)'>\(String(format: "%.2f", v))</text>"
        }
        return s + "</svg>"
    }

    /// 正面（水平主方向-竖直）与俯视两个投影。
    static func trajectory(_ pts: [Vec3], axis: Vec3) -> String {
        guard pts.count > 1 else { return "" }
        var h = Vec3(axis.x, axis.y, 0).normalized
        if h == .zero { h = Vec3(1, 0, 0) }
        let side = Vec3(-h.y, h.x, 0)
        let front = pts.map { ($0.dot(h), $0.z) }
        let top = pts.map { ($0.dot(h), $0.dot(side)) }
        let ext = max(0.05, pts.map(\.length).max() ?? 0.1)
        func proj(_ p: [(Double, Double)], _ label: String) -> String {
            let S = 110.0, c = S / 2, k = (S / 2 - 8) / ext
            var s = "<svg viewBox='0 0 \(Int(S)) \(Int(S))' style='width:49%;display:inline-block'>"
            s += "<line x1='0' x2='\(S)' y1='\(c)' y2='\(c)' stroke='var(--grid)'/><line y1='0' y2='\(S)' x1='\(c)' x2='\(c)' stroke='var(--grid)'/>"
            let n = p.count
            for i in 1..<n {
                let hue = Int(30 + 180 * Double(i) / Double(n))
                s += "<line x1='\(c + p[i - 1].0 * k)' y1='\(c - p[i - 1].1 * k)' x2='\(c + p[i].0 * k)' y2='\(c - p[i].1 * k)' stroke='hsl(\(hue),85%,50%)' stroke-width='2'/>"
            }
            s += "<circle cx='\(c + p[0].0 * k)' cy='\(c - p[0].1 * k)' r='3' fill='#30a46c'/><text x='3' y='10'>\(label)</text></svg>"
            return s
        }
        return proj(front, "正面") + proj(top, "俯视")
    }

    static func mini(_ v: [Double], color: String, label: String) -> String {
        guard v.count > 1, let mx = v.map(abs).max(), mx > 0 else { return "" }
        let W = 240.0, H = 50.0
        let pts = v.enumerated().map { String(format: "%.1f,%.1f", Double($0) / Double(v.count - 1) * W, H / 2 - $1 / mx * (H / 2 - 3)) }.joined(separator: " ")
        return "<svg viewBox='0 0 \(Int(W)) \(Int(H))'><line x1='0' x2='\(W)' y1='\(H / 2)' y2='\(H / 2)' stroke='var(--grid)'/><polyline points='\(pts)' fill='none' stroke='\(color)' stroke-width='1.5'/><text x='2' y='10'>\(label) 峰值 \(String(format: "%.2f", mx))</text></svg>"
    }
}
