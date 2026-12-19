import Foundation

/// 2D 相机实时叠加支持的人体 14 个命名关节点（与 Vision 2D 采集点一一对应）。
public enum PoseJointKind2D: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case leftEar = "left_ear"
    case rightEar = "right_ear"
    case leftShoulder = "left_shoulder"
    case rightShoulder = "right_shoulder"
    case leftElbow = "left_elbow"
    case rightElbow = "right_elbow"
    case leftWrist = "left_wrist"
    case rightWrist = "right_wrist"
    case leftHip = "left_hip"
    case rightHip = "right_hip"
    case leftKnee = "left_knee"
    case rightKnee = "right_knee"
    case leftAnkle = "left_ankle"
    case rightAnkle = "right_ankle"
}

/// 关节点展示状态（遵循 `docs/modules/coach.md`：绿色已观测、珊瑚色注意、灰色未知）。
public enum PoseJointStatus2D: String, Codable, Sendable, Equatable {
    case observed
    case attention
    case unknown
}

/// 单个 2D 关节点的归一化位置、置信度与高亮状态（Vision 归一化坐标系：左下为原点 `(0, 0)`）。
public struct PoseOverlayJoint2D: Sendable, Codable, Equatable {
    public let kind: PoseJointKind2D
    public let x: Double
    public let y: Double
    public let confidence: Double
    public let status: PoseJointStatus2D

    public init(
        kind: PoseJointKind2D,
        x: Double,
        y: Double,
        confidence: Double,
        status: PoseJointStatus2D
    ) {
        self.kind = kind
        self.x = x
        self.y = y
        self.confidence = confidence
        self.status = status
    }
}

/// 2D 骨架骨骼连线端点对。
public struct PoseBoneConnection2D: Sendable, Codable, Equatable, Hashable {
    public let from: PoseJointKind2D
    public let to: PoseJointKind2D

    public init(from: PoseJointKind2D, to: PoseJointKind2D) {
        self.from = from
        self.to = to
    }

    /// 14 关节点的标准 2D 骨架拓扑连线（肩颈、双臂、躯干、骨盆与双腿）。
    public static let standardSkeleton: [PoseBoneConnection2D] = [
        PoseBoneConnection2D(from: .leftEar, to: .leftShoulder),
        PoseBoneConnection2D(from: .rightEar, to: .rightShoulder),
        PoseBoneConnection2D(from: .leftShoulder, to: .rightShoulder),
        PoseBoneConnection2D(from: .leftShoulder, to: .leftElbow),
        PoseBoneConnection2D(from: .leftElbow, to: .leftWrist),
        PoseBoneConnection2D(from: .rightShoulder, to: .rightElbow),
        PoseBoneConnection2D(from: .rightElbow, to: .rightWrist),
        PoseBoneConnection2D(from: .leftShoulder, to: .leftHip),
        PoseBoneConnection2D(from: .rightShoulder, to: .rightHip),
        PoseBoneConnection2D(from: .leftHip, to: .rightHip),
        PoseBoneConnection2D(from: .leftHip, to: .leftKnee),
        PoseBoneConnection2D(from: .leftKnee, to: .leftAnkle),
        PoseBoneConnection2D(from: .rightHip, to: .rightKnee),
        PoseBoneConnection2D(from: .rightKnee, to: .rightAnkle)
    ]
}

/// 投影至屏幕视图坐标系（左上角为原点）的 2D 点。
public struct PoseProjectedPoint2D: Sendable, Codable, Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// 单帧 2D 实时关节点骨架叠加快照（仅驻留内存渲染，不落盘、不上传）。
public struct PoseOverlaySnapshot2D: Sendable, Codable, Equatable {
    public static let defaultPortraitAspectRatio: Double = 9.0 / 16.0
    public static let totalTrackedJoints: Int = PoseJointKind2D.allCases.count

    public let timestampMs: Int64
    public let personCount: Int
    public let imageAspectRatio: Double
    public let joints: [PoseOverlayJoint2D]
    public let activeCueID: CoachingCueID?
    public let activeCueRegion: String?

    public init(
        timestampMs: Int64,
        personCount: Int,
        imageAspectRatio: Double = PoseOverlaySnapshot2D.defaultPortraitAspectRatio,
        joints: [PoseOverlayJoint2D],
        activeCueID: CoachingCueID? = nil,
        activeCueRegion: String? = nil
    ) {
        self.timestampMs = timestampMs
        self.personCount = personCount
        self.imageAspectRatio = imageAspectRatio.isFinite && imageAspectRatio > 0
            ? imageAspectRatio
            : Self.defaultPortraitAspectRatio
        self.joints = joints
        self.activeCueID = activeCueID
        self.activeCueRegion = activeCueRegion
    }

    /// 清除骨架（用于无人、多人、相机中断、切后台或冻结核对时防止残留旧骨架）。
    public static func empty(
        timestampMs: Int64 = 0,
        personCount: Int = 0,
        imageAspectRatio: Double = PoseOverlaySnapshot2D.defaultPortraitAspectRatio
    ) -> PoseOverlaySnapshot2D {
        PoseOverlaySnapshot2D(
            timestampMs: timestampMs,
            personCount: personCount,
            imageAspectRatio: imageAspectRatio,
            joints: [],
            activeCueID: nil,
            activeCueRegion: nil
        )
    }

    /// 当前置信度达标（已观测或处于纠偏高亮）的关节点数量。
    public var observedJointCount: Int {
        joints.filter { $0.status != .unknown }.count
    }

    /// 是否存在处于纠偏注意状态的关节点。
    public var hasAttentionJoints: Bool {
        joints.contains { $0.status == .attention }
    }

    /// 按关节点类型快速查询（供骨架连线绘制使用）。
    public func jointsByKind() -> [PoseJointKind2D: PoseOverlayJoint2D] {
        Dictionary(uniqueKeysWithValues: joints.map { ($0.kind, $0) })
    }

    /// 从同步采集的 2D 上下肢帧与当前有效纠偏提示构建实时骨架叠加快照。
    public static func from(
        legs: PoseFrame2D,
        upper: UpperBodyPoseFrame2D,
        activeCue: CoachingCue? = nil,
        minConfidence: Double = 0.45,
        imageAspectRatio: Double = PoseOverlaySnapshot2D.defaultPortraitAspectRatio
    ) -> PoseOverlaySnapshot2D {
        let count = max(legs.personCount, upper.personCount)
        guard legs.personCount == 1, upper.personCount == 1 else {
            return .empty(
                timestampMs: max(legs.timestampMs, upper.timestampMs),
                personCount: count,
                imageAspectRatio: imageAspectRatio
            )
        }

        let validCue: CoachingCue?
        if let activeCue, legs.timestampMs <= activeCue.expiresAtMs {
            validCue = activeCue
        } else {
            validCue = nil
        }
        let attentionSet = validCue.map(Self.attentionJoints(for:)) ?? []

        let rawPoints: [(PoseJointKind2D, PosePoint2D?)] = [
            (.leftEar, upper.torso?.leftEar),
            (.rightEar, upper.torso?.rightEar),
            (.leftShoulder, pickBest(upper.leftArm?.shoulder, upper.torso?.leftShoulder)),
            (.rightShoulder, pickBest(upper.rightArm?.shoulder, upper.torso?.rightShoulder)),
            (.leftElbow, upper.leftArm?.elbow),
            (.rightElbow, upper.rightArm?.elbow),
            (.leftWrist, upper.leftArm?.wrist),
            (.rightWrist, upper.rightArm?.wrist),
            (.leftHip, pickBest(legs.left?.hip, upper.torso?.leftHip)),
            (.rightHip, pickBest(legs.right?.hip, upper.torso?.rightHip)),
            (.leftKnee, legs.left?.knee),
            (.rightKnee, legs.right?.knee),
            (.leftAnkle, legs.left?.ankle),
            (.rightAnkle, legs.right?.ankle)
        ]

        let resolvedJoints: [PoseOverlayJoint2D] = rawPoints.compactMap { kind, point in
            guard let point, point.x.isFinite, point.y.isFinite, point.confidence.isFinite else {
                return nil
            }
            let status: PoseJointStatus2D
            if point.confidence < minConfidence {
                status = .unknown
            } else if attentionSet.contains(kind) {
                status = .attention
            } else {
                status = .observed
            }
            return PoseOverlayJoint2D(
                kind: kind,
                x: point.x,
                y: point.y,
                confidence: point.confidence,
                status: status
            )
        }

        return PoseOverlaySnapshot2D(
            timestampMs: legs.timestampMs,
            personCount: 1,
            imageAspectRatio: imageAspectRatio,
            joints: resolvedJoints,
            activeCueID: validCue?.cueID,
            activeCueRegion: validCue?.targetRegion
        )
    }

    /// 将 Vision 归一化点（左下原点，已按前后摄方向校正）按 `.resizeAspectFill` 映射至视图坐标（左上原点）。
    public static func project(
        normalizedX: Double,
        normalizedY: Double,
        imageAspectRatio: Double,
        containerWidth: Double,
        containerHeight: Double
    ) -> PoseProjectedPoint2D {
        guard containerWidth > 0, containerHeight > 0 else {
            return PoseProjectedPoint2D(x: 0, y: 0)
        }
        let videoAspect = (imageAspectRatio.isFinite && imageAspectRatio > 0)
            ? imageAspectRatio
            : defaultPortraitAspectRatio
        let viewAspect = containerWidth / containerHeight

        let renderedWidth: Double
        let renderedHeight: Double
        if viewAspect < videoAspect {
            renderedHeight = containerHeight
            renderedWidth = containerHeight * videoAspect
        } else {
            renderedWidth = containerWidth
            renderedHeight = containerWidth / videoAspect
        }

        let offsetX = (renderedWidth - containerWidth) * 0.5
        let offsetY = (renderedHeight - containerHeight) * 0.5
        let projectedX = normalizedX * renderedWidth - offsetX
        let projectedY = (1.0 - normalizedY) * renderedHeight - offsetY
        return PoseProjectedPoint2D(x: projectedX, y: projectedY)
    }

    private static func pickBest(_ a: PosePoint2D?, _ b: PosePoint2D?) -> PosePoint2D? {
        switch (a, b) {
        case (let first?, let second?):
            return first.confidence >= second.confidence ? first : second
        case (let first?, nil):
            return first
        case (nil, let second?):
            return second
        case (nil, nil):
            return nil
        }
    }

    /// 将纠偏提示映射至需要珊瑚色高亮的关节点集合。
    public static func attentionJoints(for cue: CoachingCue) -> Set<PoseJointKind2D> {
        let isLeft = cue.side == WorkingSide.left.rawValue
        let isRight = cue.side == WorkingSide.right.rawValue

        switch cue.targetRegion {
        case "knee_alignment":
            return [.leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
        case "torso":
            return [.leftShoulder, .rightShoulder, .leftHip, .rightHip]
        case "shoulder":
            return [.leftShoulder, .rightShoulder, .leftEar, .rightEar]
        case "elbow":
            if isLeft { return [.leftShoulder, .leftElbow, .leftWrist] }
            if isRight { return [.rightShoulder, .rightElbow, .rightWrist] }
            return [.leftShoulder, .leftElbow, .leftWrist, .rightShoulder, .rightElbow, .rightWrist]
        case "wrist":
            if isLeft { return [.leftElbow, .leftWrist] }
            if isRight { return [.rightElbow, .rightWrist] }
            return [.leftElbow, .leftWrist, .rightElbow, .rightWrist]
        case "bilateral_symmetry":
            if cue.cueID == .squatAsymmetry {
                return [.leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
            }
            return [.leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftWrist, .rightWrist]
        case "tempo_rom":
            if cue.cueID == .squatShallowDepth || cue.cueID == .squatTooFast {
                return [.leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
            }
            if isLeft { return [.leftShoulder, .leftElbow, .leftWrist] }
            if isRight { return [.rightShoulder, .rightElbow, .rightWrist] }
            return [.leftShoulder, .leftElbow, .leftWrist, .rightShoulder, .rightElbow, .rightWrist]
        default:
            return []
        }
    }
}
