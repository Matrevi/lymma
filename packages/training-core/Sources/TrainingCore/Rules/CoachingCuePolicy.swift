import Foundation

/// 组内反馈优先级（遵循 `docs/modules/coach.md`：中断 > 重校准 > 持续偏差 > 节奏 > 可选休息）。
public enum CoachingCuePriority: Int, Codable, Sendable, Equatable, Comparable {
    case optionalRest = 1
    case tempo = 2
    case persistentDeviation = 3
    case recalibrate = 4
    case deviceInterruption = 5

    public static func < (lhs: CoachingCuePriority, rhs: CoachingCuePriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// 首批 4 大哑铃动作的 16 条标准 `cueID`（严格对齐 `docs/specs/exercise-rules-v1.md`）。
public enum CoachingCueID: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    // 单臂哑铃划船
    case rowTorsoTwist = "row_torso_twist"
    case rowShortRom = "row_short_rom"
    case rowFastEcc = "row_fast_ecc"
    case rowWristCurl = "row_wrist_curl"

    // 哑铃侧平举
    case latLowHeight = "lat_low_height"
    case latWristTwist = "lat_wrist_twist"
    case latShrug = "lat_shrug"
    case latAsym = "lat_asym"

    // 哑铃卧推
    case benchWristExt = "bench_wrist_ext"
    case benchAsym = "bench_asym"
    case benchElbowFlare = "bench_elbow_flare"
    case benchShortRom = "bench_short_rom"

    // 哑铃弯举
    case curlElbowDrift = "curl_elbow_drift"
    case curlTorsoSwing = "curl_torso_swing"
    case curlWristSup = "curl_wrist_sup"
    case curlFastEcc = "curl_fast_ecc"

    // 徒手深蹲姿势纠偏（PB-P5）
    case squatShallowDepth = "squat_shallow_depth"
    case squatTooFast = "squat_too_fast"
    case squatAsymmetry = "squat_asymmetry"
    case squatKneeInward = "squat_knee_inward"

    public var spokenText: String {
        switch self {
        case .rowTorsoTwist: return "躯干稳住，别转身借力"
        case .rowShortRom: return "手肘再贴近身体往后拉高一点"
        case .rowFastEcc: return "下放慢一点，控制住回落"
        case .rowWristCurl: return "手腕放平，用手肘带动发力"
        case .latLowHeight: return "手部再抬高一些，到与肩平齐"
        case .latWristTwist: return "手腕微微外旋稳住，别往下倒水"
        case .latShrug: return "沉肩放松，不要耸肩"
        case .latAsym: return "两侧高度有点偏差，尽量同步抬起"
        case .benchWristExt: return "手腕立直别塌腕，拳眼朝上"
        case .benchAsym: return "双臂发力同步一点，别一高一低"
        case .benchElbowFlare: return "手肘微收一点，别完全向外张开"
        case .benchShortRom: return "推起和下放幅度再完整一点"
        case .curlElbowDrift: return "大臂夹紧贴身，别往前甩"
        case .curlTorsoSwing: return "收紧核心，别靠后仰借力"
        case .curlWristSup: return "手腕再外旋一点，顶峰挤一下"
        case .curlFastEcc: return "下放慢两秒，别直接丢下来"
        case .squatShallowDepth: return "再蹲深一点，大腿尽量接近平行地面"
        case .squatTooFast: return "放慢下蹲节奏，控制核心稳住膝盖"
        case .squatAsymmetry: return "双腿均匀发力，保持髋部水平"
        case .squatKneeInward: return "膝盖顺脚尖方向打开，不要内扣"
        }
    }

    public var priority: CoachingCuePriority {
        switch self {
        case .rowFastEcc, .curlFastEcc, .squatTooFast:
            return .tempo
        default:
            return .persistentDeviation
        }
    }

    public var targetRegion: String {
        switch self {
        case .rowTorsoTwist, .curlTorsoSwing: return "torso"
        case .rowShortRom, .benchElbowFlare, .curlElbowDrift: return "elbow"
        case .rowFastEcc, .curlFastEcc, .benchShortRom, .squatTooFast, .squatShallowDepth: return "tempo_rom"
        case .rowWristCurl, .latWristTwist, .benchWristExt, .curlWristSup: return "wrist"
        case .latLowHeight, .latShrug: return "shoulder"
        case .latAsym, .benchAsym, .squatAsymmetry: return "bilateral_symmetry"
        case .squatKneeInward: return "knee_alignment"
        }
    }
}

/// 单条可追溯的端侧短提示（回答来自哪一侧、哪一次、哪个可见信号与有效期）。
public struct CoachingCue: Sendable, Codable, Equatable {
    public let cueID: CoachingCueID
    public let priority: CoachingCuePriority
    public let targetRegion: String
    public let side: String
    public let repIndex: Int
    public let evidence: String
    public let spokenText: String
    public let issuedAtMs: Int64
    public let expiresAtMs: Int64

    public init(
        cueID: CoachingCueID,
        priority: CoachingCuePriority? = nil,
        targetRegion: String? = nil,
        side: String,
        repIndex: Int,
        evidence: String,
        issuedAtMs: Int64,
        validityMs: Int64 = 2_500
    ) {
        self.cueID = cueID
        self.priority = priority ?? cueID.priority
        self.targetRegion = targetRegion ?? cueID.targetRegion
        self.side = side
        self.repIndex = repIndex
        self.evidence = evidence
        self.spokenText = cueID.spokenText
        self.issuedAtMs = issuedAtMs
        self.expiresAtMs = issuedAtMs + max(0, validityMs)
    }
}

/// 端侧语音提示冷却与优先级门控（同类冷却 >= 2.50 秒，不适自评立即熔断激励）。
public struct CoachingCuePolicy: Sendable {
    public let cooldownMs: Int64
    public private(set) var userReportedDiscomfort: Bool = false
    private var lastIssuedMsByCue: [CoachingCueID: Int64] = [:]
    private var activeCue: CoachingCue?

    public init(cooldownMs: Int64 = 2_500) {
        self.cooldownMs = cooldownMs
    }

    public mutating func reset() {
        lastIssuedMsByCue.removeAll()
        activeCue = nil
    }

    /// 用户主动报告不适时停止激励与纠偏提示；解除后才允许恢复。
    public mutating func setUserReportedDiscomfort(_ discomfort: Bool) {
        userReportedDiscomfort = discomfort
        if discomfort {
            activeCue = nil
        }
    }

    /// 动作阶段改变时丢弃尚未播完的过期提示。
    public mutating func notifyPhaseChanged() {
        activeCue = nil
    }

    /// 评估候选提示是否允许播报；通过后刷新该 `cueID` 冷却时间。
    public mutating func admit(_ candidate: CoachingCue) -> CoachingCue? {
        guard !userReportedDiscomfort else { return nil }
        guard candidate.issuedAtMs <= candidate.expiresAtMs else { return nil }

        if let lastMs = lastIssuedMsByCue[candidate.cueID],
           candidate.issuedAtMs - lastMs < cooldownMs {
            return nil
        }

        if let current = activeCue,
           candidate.issuedAtMs < current.expiresAtMs,
           candidate.priority <= current.priority {
            return nil
        }

        lastIssuedMsByCue[candidate.cueID] = candidate.issuedAtMs
        activeCue = candidate
        return candidate
    }
}

/// 组内速度下降 VL% 计算器（遵循 `docs/modules/recording.md`：至少 2 次正值有效 MCV 才计算，不作疲劳诊断）。
public enum VelocityLossCalculator {
    /// 返回最近一次相对同组最快有效 MCV 的下降百分比（如 `22.0` 表示 22%）；条件不足返回 `nil`。
    public static func velocityLossPercent(concentricVelocitiesMetersPerSecond: [Double]) -> Double? {
        let valid = concentricVelocitiesMetersPerSecond.filter { $0.isFinite && $0 > 0 }
        guard valid.count >= 2, let best = valid.max(), best > 0, let latest = valid.last else {
            return nil
        }
        let loss = (1.0 - latest / best) * 100.0
        return max(0.0, loss)
    }
}
