import Foundation

/// 训练的记录方式。
public enum SessionKind: String, Codable, Sendable, CaseIterable {
    /// 健身：默认用户原地不动，记录 200 Hz 动作数据，还原手部轨迹、计次与爆发
    case motion
    /// 跑步 / 步行：不记录手部轨迹，记录 GPS 路线（地图上的位移）
    case route

    public var title: String { self == .motion ? "健身" : "跑步 / 步行" }
}

/// GPS 路线上的一个点。
public struct RoutePoint: Codable, Hashable, Sendable {
    /// 距训练开始的秒数
    public var t: Double
    public var lat: Double
    public var lon: Double
    /// 海拔（米）
    public var alt: Double
    /// 水平精度（米，越小越准；< 0 表示无效）
    public var hAcc: Double
    /// 速度（m/s，< 0 表示无效）
    public var speed: Double
    /// 航向（°，< 0 表示无效）
    public var course: Double

    public init(t: Double, lat: Double, lon: Double, alt: Double, hAcc: Double, speed: Double, course: Double) {
        self.t = t; self.lat = lat; self.lon = lon; self.alt = alt; self.hAcc = hAcc; self.speed = speed; self.course = course
    }
}

/// 每公里分段。
public struct RouteSplit: Codable, Hashable, Sendable, Identifiable {
    public var index: Int
    /// 本段距离（米，最后一段可能不足 1 km）
    public var meters: Double
    public var seconds: Double
    /// 配速（秒 / 公里）
    public var pace: Double { meters > 1 ? seconds / meters * 1000 : 0 }
    public var id: Int { index }
}

/// 路线统计。
public struct RouteSummary: Codable, Hashable, Sendable {
    public var distance: Double = 0
    public var movingTime: Double = 0
    public var totalTime: Double = 0
    /// 平均配速（秒 / 公里），按移动时间计算
    public var averagePace: Double = 0
    public var bestSplitPace: Double = 0
    public var maxSpeed: Double = 0
    public var elevationGain: Double = 0
    public var elevationLoss: Double = 0
    public var splits: [RouteSplit] = []
    /// 参与统计的有效点数 / 总点数
    public var validPoints = 0
    public var totalPoints = 0
    public init() {}
}

public enum RouteAnalyzer {
    /// 精度差于该值（米）的点不参与统计
    public static let maxHorizontalAccuracy = 30.0

    public static func haversine(_ a: RoutePoint, _ b: RoutePoint) -> Double {
        let r = 6_371_000.0, k = Double.pi / 180
        let dLat = (b.lat - a.lat) * k, dLon = (b.lon - a.lon) * k
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * k) * cos(b.lat * k) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, h.squareRoot()))
    }

    public static func valid(_ points: [RoutePoint]) -> [RoutePoint] {
        points.filter { $0.hAcc >= 0 && $0.hAcc <= maxHorizontalAccuracy }.sorted { $0.t < $1.t }
    }

    public static func summarize(_ points: [RoutePoint]) -> RouteSummary {
        var s = RouteSummary()
        s.totalPoints = points.count
        let p = valid(points)
        s.validPoints = p.count
        guard p.count >= 2 else { return s }
        s.totalTime = p.last!.t - p.first!.t

        var splitStartT = p[0].t, splitMeters = 0.0
        var altRef = p[0].alt
        for i in 1..<p.count {
            let d = haversine(p[i - 1], p[i]), dt = p[i].t - p[i - 1].t
            guard dt > 0 else { continue }
            let v = d / dt
            // 过滤 GPS 跳点（> 12 m/s 视为异常）
            guard v < 12 else { continue }
            s.distance += d
            if v > 0.5 { s.movingTime += dt }
            s.maxSpeed = max(s.maxSpeed, p[i].speed >= 0 ? p[i].speed : v)
            // 海拔用 3 米滞回，抑制噪声
            let dz = p[i].alt - altRef
            if dz > 3 { s.elevationGain += dz; altRef = p[i].alt } else if dz < -3 { s.elevationLoss -= dz; altRef = p[i].alt }

            splitMeters += d
            while splitMeters >= 1000 {
                let over = splitMeters - 1000
                let tAtKm = p[i].t - (d > 0 ? over / d * dt : 0)
                s.splits.append(RouteSplit(index: s.splits.count + 1, meters: 1000, seconds: tAtKm - splitStartT))
                splitStartT = tAtKm
                splitMeters = over
            }
        }
        if splitMeters > 50 {
            s.splits.append(RouteSplit(index: s.splits.count + 1, meters: splitMeters, seconds: p.last!.t - splitStartT))
        }
        s.averagePace = s.distance > 10 ? s.movingTime / s.distance * 1000 : 0
        s.bestSplitPace = s.splits.filter { $0.meters >= 1000 }.map(\.pace).min() ?? 0
        return s
    }

    /// 最近一段时间（秒）的实时配速（秒 / 公里）。
    public static func recentPace(_ points: [RoutePoint], window: Double = 20) -> Double {
        let p = valid(points)
        guard let last = p.last else { return 0 }
        let recent = p.filter { last.t - $0.t <= window }
        guard recent.count >= 2 else { return 0 }
        var d = 0.0
        for i in 1..<recent.count { d += haversine(recent[i - 1], recent[i]) }
        let dt = recent.last!.t - recent.first!.t
        return d > 5 && dt > 0 ? dt / d * 1000 : 0
    }

    public static func formatPace(_ secPerKm: Double) -> String {
        guard secPerKm > 0, secPerKm.isFinite, secPerKm < 3600 else { return "--'--\"" }
        let s = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"", s / 60, s % 60)
    }
}
