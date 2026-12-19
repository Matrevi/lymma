import Foundation

/// 三维向量（双精度）。
public struct Vec3: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x; self.y = y; self.z = z
    }

    public static let zero = Vec3(0, 0, 0)

    public var length: Double { (x * x + y * y + z * z).squareRoot() }
    public var normalized: Vec3 {
        let l = length
        return l > 1e-12 ? self / l : .zero
    }

    public func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }
    public func cross(_ o: Vec3) -> Vec3 {
        Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
    }

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vec3, s: Double) -> Vec3 { Vec3(a.x * s, a.y * s, a.z * s) }
    public static func * (s: Double, a: Vec3) -> Vec3 { a * s }
    public static func / (a: Vec3, s: Double) -> Vec3 { Vec3(a.x / s, a.y / s, a.z / s) }
    public static prefix func - (a: Vec3) -> Vec3 { Vec3(-a.x, -a.y, -a.z) }
}

/// 单位四元数，`rotate` 计算 q·v·q*。
public struct Quat: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var w: Double

    public init(x: Double, y: Double, z: Double, w: Double) {
        self.x = x; self.y = y; self.z = z; self.w = w
    }

    public static let identity = Quat(x: 0, y: 0, z: 0, w: 1)

    public var conjugate: Quat { Quat(x: -x, y: -y, z: -z, w: w) }

    public var normalized: Quat {
        let n = (x * x + y * y + z * z + w * w).squareRoot()
        guard n > 1e-12 else { return .identity }
        return Quat(x: x / n, y: y / n, z: z / n, w: w / n)
    }

    public func rotate(_ v: Vec3) -> Vec3 {
        let u = Vec3(x, y, z)
        let t = u.cross(v) * 2
        return v + t * w + u.cross(t)
    }

    public static func axisAngle(_ axis: Vec3, _ angle: Double) -> Quat {
        let a = axis.normalized
        let s = sin(angle / 2)
        return Quat(x: a.x * s, y: a.y * s, z: a.z * s, w: cos(angle / 2))
    }

    public static func * (a: Quat, b: Quat) -> Quat {
        Quat(
            x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        )
    }

    /// 绕竖直轴的航向角（弧度）。
    public var yaw: Double { atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)) }
}

/// 3×3 协方差矩阵的主特征向量（幂迭代）。
enum PCA {
    static func dominantAxis(_ vs: [Vec3]) -> Vec3 {
        guard !vs.isEmpty else { return Vec3(0, 0, 1) }
        var c = [[Double]](repeating: [0, 0, 0], count: 3)
        let n = Double(vs.count)
        let m = vs.reduce(Vec3.zero, +) / n
        for v in vs {
            let d = v - m
            let a = [d.x, d.y, d.z]
            for i in 0..<3 { for j in 0..<3 { c[i][j] += a[i] * a[j] } }
        }
        var e = Vec3(0.3, 0.3, 0.9).normalized
        for _ in 0..<60 {
            let next = Vec3(
                c[0][0] * e.x + c[0][1] * e.y + c[0][2] * e.z,
                c[1][0] * e.x + c[1][1] * e.y + c[1][2] * e.z,
                c[2][0] * e.x + c[2][1] * e.y + c[2][2] * e.z
            )
            let nn = next.normalized
            if nn == .zero { break }
            e = nn
        }
        // 有明显竖直分量时让轴朝上，便于区分向心/离心阶段
        if abs(e.z) > 0.3, e.z < 0 { e = -e }
        return e
    }
}
