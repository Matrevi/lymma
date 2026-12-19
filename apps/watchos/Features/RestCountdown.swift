import Foundation

/// 组间休息倒计时的纯计算：由“已休息多久”和“目标休息时长”得出剩余、超时和进度。
/// 记录与回传 iPhone 的仍是真实休息时长（正计时），这里只决定界面怎么显示。
struct RestCountdown: Equatable {
    static let defaultSeconds: Double = 60
    static let minSeconds: Double = 10
    static let maxSeconds: Double = 600
    /// 剩余不足这个秒数时提醒（强调色）
    static let warnSeconds: Double = 10

    /// 目标时长：缺失、非数字、0 或负数回到默认 60 秒；其余限制在 10 到 600 秒。
    static func sanitizedTarget(_ value: Double?) -> Double {
        guard let value, value.isFinite, value > 0 else { return defaultSeconds }
        return min(maxSeconds, max(minSeconds, value))
    }

    let target: Double
    /// 剩余秒数，最小为 0
    let remaining: Double
    /// 超出目标的秒数，没超时为 0
    let overtime: Double

    init(elapsed: Double, target: Double?) {
        let t = Self.sanitizedTarget(target)
        let e = elapsed.isFinite ? max(0, elapsed) : 0
        self.target = t
        self.remaining = max(0, t - e)
        self.overtime = max(0, e - t)
    }

    /// 边缘倒计时线的语义色调：倒数全程（含剩余不足 10 秒）保持活跃色（日光黄），走到 0（含超时）切为已达成色（已保存绿）。
    enum LineTone: Equatable {
        case active
        case reached
    }

    /// 倒计时主数字的语义色调：倒数阶段保持白色，走到 0（含超时）切为已达成色（已保存绿）。
    enum DigitTone: Equatable {
        case active
        case reached
    }

    /// 已经倒数到 0（含超时）
    var reached: Bool { remaining <= 0 }
    var isOvertime: Bool { overtime > 0 }
    /// 剩余不足提醒线但还没到 0
    var isWarning: Bool { !reached && remaining <= Self.warnSeconds }
    /// 环形进度：满圈 1 走到空 0
    var progress: Double { target > 0 ? min(1, remaining / target) : 0 }
    var lineTone: LineTone { reached ? .reached : .active }
    var digitTone: DigitTone { reached ? .reached : .active }
}
