import Foundation

/// 上游 `yuhonas/free-exercise-db`（1970b4a8）精确 12 项器械枚举。
public enum EquipmentKind: String, CaseIterable, Codable, Sendable, Equatable {
    case bodyOnly = "body only"
    case barbell = "barbell"
    case other = "other"
    case dumbbell = "dumbbell"
    case cable = "cable"
    case machine = "machine"
    case kettlebells = "kettlebells"
    case bands = "bands"
    case medicineBall = "medicine ball"
    case exerciseBall = "exercise ball"
    case foamRoll = "foam roll"
    case ezCurlBar = "e-z curl bar"

    /// 将 VLM 输出或常见别称归一化到精确 12 项小写枚举。
    public static func normalize(_ raw: String) -> EquipmentKind? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        if let exact = EquipmentKind(rawValue: cleaned) {
            return exact
        }
        switch cleaned {
        case "bodyweight", "body weight", "none", "no equipment":
            return .bodyOnly
        case "dumbbells":
            return .dumbbell
        case "kettlebell":
            return .kettlebells
        case "band", "resistance band", "resistance bands":
            return .bands
        case "ez curl bar", "ez bar", "e-z bar":
            return .ezCurlBar
        case "foam roller":
            return .foamRoll
        case "stability ball", "swiss ball":
            return .exerciseBall
        case "cables":
            return .cable
        case "machines":
            return .machine
        default:
            return nil
        }
    }
}

/// 6 大 3D 角色命名材质区。
public enum AvatarMuscleZone: String, CaseIterable, Codable, Sendable, Equatable {
    case chest = "mat_chest"
    case shoulders = "mat_shoulders"
    case back = "mat_back"
    case abs = "mat_abs"
    case legs = "mat_legs"
    case arms = "mat_arms"

    /// 将上游 17 项肌群名称映射到 6 大 3D 材质区。
    public static func fromUpstreamMuscle(_ raw: String) -> AvatarMuscleZone? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "chest":
            return .chest
        case "shoulders":
            return .shoulders
        case "lats", "middle back", "lower back", "traps", "neck":
            return .back
        case "abdominals":
            return .abs
        case "quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors":
            return .legs
        case "biceps", "triceps", "forearms":
            return .arms
        default:
            return nil
        }
    }
}

/// 动作计量口径（对齐力量次数、平板支撑时长秒数与跑步距离米数）。
public enum ExerciseMetricKind: String, Codable, Sendable, Equatable {
    case reps
    case durationSeconds
    case distanceMeters
}

/// 动作目录条目（离线确定性元数据）。
public struct ExerciseDefinition: Sendable, Codable, Equatable {
    public let id: String
    public let version: Int
    public let upstreamID: String?
    public let displayName: String
    public let equipment: EquipmentKind
    public let primaryZone: AvatarMuscleZone
    public let metricKind: ExerciseMetricKind
    public let cues: [String]
    public let commonMistakes: [String]
    public let supportsCameraCounter: Bool

    public init(
        id: String,
        version: Int = 1,
        upstreamID: String?,
        displayName: String,
        equipment: EquipmentKind,
        primaryZone: AvatarMuscleZone,
        metricKind: ExerciseMetricKind = .reps,
        cues: [String],
        commonMistakes: [String],
        supportsCameraCounter: Bool
    ) {
        self.id = id
        self.version = version
        self.upstreamID = upstreamID
        self.displayName = displayName
        self.equipment = equipment
        self.primaryZone = primaryZone
        self.metricKind = metricKind
        self.cues = cues
        self.commonMistakes = commonMistakes
        self.supportsCameraCounter = supportsCameraCounter
    }
}

/// 离线标准动作库（含徒手深蹲回归基线 + `exercise-rules-v1.md` 锁定的 8 个重点动作）。
public enum ExerciseCatalog {
    public static let bodyweightSquatID = "bodyweight-squat"

    public static let all: [ExerciseDefinition] = [
        ExerciseDefinition(
            id: bodyweightSquatID,
            upstreamID: "Bodyweight_Squat",
            displayName: "徒手深蹲",
            equipment: .bodyOnly,
            primaryZone: .legs,
            cues: ["双脚站稳，屈髋屈膝向下蹲", "膝盖对准二三趾，全脚掌发力", "回到站立位完成一次"],
            commonMistakes: ["膝盖内扣", "脚跟离地", "下蹲深度不足"],
            supportsCameraCounter: true
        ),
        ExerciseDefinition(
            id: "single_arm_dumbbell_row",
            upstreamID: "One-Arm_Dumbbell_Row",
            displayName: "单臂哑铃划船",
            equipment: .dumbbell,
            primaryZone: .back,
            cues: ["三点支撑脊柱中立", "肘部贴身向髋拉", "沉肩收背顶峰停", "手腕中立慢放回"],
            commonMistakes: ["借力转体甩哑铃", "手腕勾曲二头代偿", "半程拉起猛砸回落"],
            supportsCameraCounter: true
        ),
        ExerciseDefinition(
            id: "dumbbell_lateral_raise",
            upstreamID: "Side_Lateral_Raise",
            displayName: "哑铃侧平举",
            equipment: .dumbbell,
            primaryZone: .shoulders,
            cues: ["微屈手肘肩前倾", "双肩下沉莫耸肩", "抬至肩平手腕正", "慢下控制保张力"],
            commonMistakes: ["耸肩斜方肌代偿", "手腕过度内旋倒水式", "借力晃腰左右高度不一"],
            supportsCameraCounter: true
        ),
        ExerciseDefinition(
            id: "dumbbell_bench_press",
            upstreamID: "Dumbbell_Bench_Press",
            displayName: "哑铃卧推",
            equipment: .dumbbell,
            primaryZone: .chest,
            cues: ["沉肩收胛五点稳", "大臂约四十五度", "小臂垂直腕不折", "双臂同步推至顶"],
            commonMistakes: ["手肘过度外展近 90°", "塌腕后仰压腕骨", "单侧偏斜或下放过浅"],
            supportsCameraCounter: true
        ),
        ExerciseDefinition(
            id: "dumbbell_bicep_curl",
            upstreamID: "Dumbbell_Bicep_Curl",
            displayName: "哑铃弯举",
            equipment: .dumbbell,
            primaryZone: .arms,
            cues: ["大臂夹紧贴体侧", "掌心上翻弯举满", "核心收紧腰不晃", "顶峰微停慢放直"],
            commonMistakes: ["手肘前移借肩力", "后仰甩腰借惯性", "半程急落丢离心控制"],
            supportsCameraCounter: true
        ),
        ExerciseDefinition(
            id: "plank",
            upstreamID: "Plank",
            displayName: "平板支撑",
            equipment: .bodyOnly,
            primaryZone: .abs,
            metricKind: .durationSeconds,
            cues: ["肘肩垂直推地面", "耳肩髋踝成直线", "夹臀收肋骨盆正", "均匀呼吸不憋气"],
            commonMistakes: ["塌腰掉髋", "撅臀过高", "耸肩塌胸低头"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "dumbbell_squat",
            upstreamID: "Dumbbell_Squat",
            displayName: "哑铃深蹲",
            equipment: .dumbbell,
            primaryZone: .legs,
            cues: ["站距同肩脚微开", "挺胸收腹髋膝同", "膝盖对准二三趾", "全脚掌蹬直起身"],
            commonMistakes: ["膝盖内扣", "脚跟离地", "弯腰弓背下蹲浅"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "dumbbell_romanian_deadlift",
            upstreamID: "Stiff-Legged_Dumbbell_Deadlift",
            displayName: "哑铃罗马尼亚硬拉",
            equipment: .dumbbell,
            primaryZone: .legs,
            cues: ["微屈膝盖锁角度", "屈髋后推背平直", "哑铃贴腿顺胫下", "夹臀前顶不超伸"],
            commonMistakes: ["圆背拱腰", "哑铃离腿重心前飘", "错做成深蹲或顶腰超伸"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "dumbbell_overhead_tricep_extension",
            upstreamID: "Standing_Dumbbell_Triceps_Extension",
            displayName: "站姿哑铃颈后臂屈伸",
            equipment: .dumbbell,
            primaryZone: .arms,
            cues: ["肋骨下压核心稳", "大臂贴耳肘朝前", "深放脑后充分拉", "固定大臂向上伸"],
            commonMistakes: ["手肘外八分太开", "挺肚塌腰代偿", "大臂前后晃动借肩推"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "jumping_jack",
            upstreamID: nil,
            displayName: "开合跳",
            equipment: .bodyOnly,
            primaryZone: .legs,
            metricKind: .reps,
            cues: ["前脚掌轻盈落地缓冲", "双臂伸直在头顶轻合", "核心微收保持节奏均匀"],
            commonMistakes: ["全脚掌重砸地面", "膝盖内扣", "憋气耸肩"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "dumbbell_shoulder_press",
            upstreamID: "Dumbbell_Shoulder_Press",
            displayName: "哑铃肩上推举",
            equipment: .dumbbell,
            primaryZone: .shoulders,
            metricKind: .reps,
            cues: ["坐稳或站稳收紧核心", "大臂略向前收不完全外展", "沿垂直轨迹推至头顶上方"],
            commonMistakes: ["顶腰过度后仰", "耸肩借斜方肌代偿", "手腕后折"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "jump_rope",
            upstreamID: "Rope_Jumping",
            displayName: "跳绳",
            equipment: .other,
            primaryZone: .legs,
            metricKind: .reps,
            cues: ["大臂贴身用手腕摇绳", "小幅度垂直轻跳缓冲", "目视前方保持呼吸节奏"],
            commonMistakes: ["双臂大甩动", "起跳过高重落地", "含胸低头"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "outdoor_running",
            upstreamID: nil,
            displayName: "跑步",
            equipment: .bodyOnly,
            primaryZone: .legs,
            metricKind: .distanceMeters,
            cues: ["保持身体自然微前倾", "步频稳定轻盈着地", "摆臂放松不跨过中线"],
            commonMistakes: ["步幅过大脚跟重刹", "耸肩僵硬", "呼吸紊乱"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "burpee",
            upstreamID: nil,
            displayName: "波比跳",
            equipment: .bodyOnly,
            primaryZone: .legs,
            metricKind: .reps,
            cues: ["屈髋下蹲撑地后跳成平板", "收紧核心不塌腰", "双脚收回后垂直纵跳"],
            commonMistakes: ["后跳时塌腰撞膝", "起身弓背借力", "落地未屈膝缓冲"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "crunch",
            upstreamID: "Crunches",
            displayName: "卷腹",
            equipment: .bodyOnly,
            primaryZone: .abs,
            metricKind: .reps,
            cues: ["仰卧屈膝双脚稳踩垫面", "呼气卷起肩胛骨轻离地面", "下背贴垫缓慢控制回落"],
            commonMistakes: ["双手抱头猛拉颈椎", "借惯性大幅起身坐起", "憋气拱腰"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "push_up",
            upstreamID: "Pushups",
            displayName: "俯卧撑",
            equipment: .bodyOnly,
            primaryZone: .chest,
            metricKind: .reps,
            cues: ["双手略宽于肩身体成一条直线", "屈肘约四十五度控制下放", "推起至双臂伸直核心不塌腰"],
            commonMistakes: ["塌腰撅臀核心松懈", "手肘过度外展近九十度", "半程借力反弹"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "standing_calf_raise",
            upstreamID: nil,
            displayName: "站姿提踵",
            equipment: .bodyOnly,
            primaryZone: .legs,
            metricKind: .reps,
            cues: ["双脚平行站稳收紧核心", "前脚掌发力抬高脚跟顶峰微停", "缓慢控制落下脚跟不猛砸"],
            commonMistakes: ["借屈膝弹震代偿", "脚踝内外翻失稳", "下放过快失去控制"],
            supportsCameraCounter: false
        ),
        ExerciseDefinition(
            id: "high_knees",
            upstreamID: nil,
            displayName: "高抬腿",
            equipment: .bodyOnly,
            primaryZone: .legs,
            metricKind: .reps,
            cues: ["上身保持直立核心微收", "双腿快速交替抬膝至髋部高度", "前脚掌轻盈落地手臂自然摆动"],
            commonMistakes: ["上身过度后仰", "全脚掌重砸地面", "步频忽快忽慢憋气"],
            supportsCameraCounter: false
        )
    ]

    /// v3 前端 `Exercise.rawValue` 枚举键到后端标准 `exerciseID` 的精确映射表。
    public static let frontendExerciseIDMap: [String: String] = [
        "rope": "jump_rope",
        "curl": "dumbbell_bicep_curl",
        "press": "dumbbell_bench_press",
        "crunch": "crunch",
        "row": "single_arm_dumbbell_row",
        "jack": "jumping_jack",
        "squat": bodyweightSquatID,
        "raise": "dumbbell_lateral_raise",
        "pushUp": "push_up",
        "calf": "standing_calf_raise",
        "highKnees": "high_knees"
    ]

    public static func frontendJournalID(for frontendKey: String) -> String? {
        let trimmed = frontendKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let mapped = frontendExerciseIDMap[trimmed] {
            return mapped
        }
        return byID[trimmed]?.id
    }

    private static let byID: [String: ExerciseDefinition] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    public static func definition(for id: String) -> ExerciseDefinition? {
        byID[id]
    }

    public static func isSupported(_ id: String, version: Int = 1) -> Bool {
        guard let item = byID[id] else { return false }
        return item.version == version
    }
}

/// 负重单位（F03 校验：未知单位不计入相对负荷）。
public enum WeightUnit: String, Codable, Sendable, Equatable {
    case kg
    case lb
    case unknown
}

/// 负重口径（单只单侧 / 单只双手合计 / 直接总重）。
public enum LoadScope: String, Codable, Sendable, Equatable {
    case perHandSingleArm
    case perHandBothArms
    case total
    case unknown
}

/// 相对负荷换算（单位：kg·次）。
public enum LoadCalculator {
    public static let kilogramsPerPound: Double = 0.45359237

    public static func volumeKgReps(
        value: Double,
        unit: WeightUnit,
        scope: LoadScope,
        confirmedReps: Int
    ) -> Double? {
        guard value.isFinite, value > 0, confirmedReps > 0 else { return nil }
        let unitFactor: Double
        switch unit {
        case .kg: unitFactor = 1.0
        case .lb: unitFactor = kilogramsPerPound
        case .unknown: return nil
        }
        let scopeFactor: Double
        switch scope {
        case .perHandSingleArm, .total: scopeFactor = 1.0
        case .perHandBothArms: scopeFactor = 2.0
        case .unknown: return nil
        }
        return value * unitFactor * scopeFactor * Double(confirmedReps)
    }
}
