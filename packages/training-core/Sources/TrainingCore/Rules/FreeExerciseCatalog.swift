import Foundation

/// 上游 `yuhonas/free-exercise-db` 离线目录导入清单（保留提交号、许可与统计口径）。
public struct FreeExerciseManifest: Sendable, Codable, Equatable {
    public let schema: Int
    public let upstreamRepo: String
    public let upstreamCommit: String
    public let upstreamSourceFile: String
    public let license: String
    public let importedDate: String
    public let acceptedCount: Int
    public let rejectedCount: Int
    public let missingInstructionsCount: Int
    public let equipmentCounts: [String: Int]
    public let sha256: String
}

/// 离线全量 887 动作单条记录（仅保留纯 JSON 元数据，不含未清权配图）。
public struct FreeExerciseRecord: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let name: String
    public let force: String?
    public let level: String?
    public let mechanic: String?
    public let equipment: EquipmentKind
    public let primaryMuscles: [String]
    public let secondaryMuscles: [String]
    public let instructions: [String]
    public let category: String?

    public init(
        id: String,
        name: String,
        force: String? = nil,
        level: String? = nil,
        mechanic: String? = nil,
        equipment: EquipmentKind,
        primaryMuscles: [String],
        secondaryMuscles: [String],
        instructions: [String],
        category: String? = nil
    ) {
        self.id = id
        self.name = name
        self.force = force
        self.level = level
        self.mechanic = mechanic
        self.equipment = equipment
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.instructions = instructions
        self.category = category
    }

    /// 若该上游动作已映射到项目内精编重点动作，返回对应的 `ExerciseDefinition`。
    public var mappedInternalDefinition: ExerciseDefinition? {
        FreeExerciseCatalog.internalDefinition(forUpstreamID: id)
    }

    /// 用于训练日记与计划车的稳定动作标识（优先使用内部精编 ID）。
    public var effectiveID: String {
        mappedInternalDefinition?.id ?? id
    }

    /// 优先展示已译审的中文名称，其余回退上游英文名。
    public var displayName: String {
        mappedInternalDefinition?.displayName ?? name
    }

    /// 主练肌群对应的 3D 桌宠材质区（去重保序）。
    public var primaryZones: [AvatarMuscleZone] {
        Self.uniqueZones(from: primaryMuscles)
    }

    /// 辅助肌群对应的 3D 桌宠材质区（去重保序）。
    public var secondaryZones: [AvatarMuscleZone] {
        Self.uniqueZones(from: secondaryMuscles)
    }

    /// 离线全量目录均允许手动记组。
    public var canManualLog: Bool { true }

    /// 缺步骤且无精编口诀的内容不发布动作指导（遵循 `docs/modules/equipment.md`）。
    public var hasGuidance: Bool {
        mappedInternalDefinition != nil || !instructions.isEmpty
    }

    /// 仅经逐项验证开启的重点动作允许启用相机计次。
    public var supportsCameraCounter: Bool {
        mappedInternalDefinition?.supportsCameraCounter ?? false
    }

    /// 仅已接入 `DumbbellRepEngine` 纠错规则的动作允许启用实时纠偏提示。
    public var supportsCoachingCues: Bool {
        guard let internalID = mappedInternalDefinition?.id else { return false }
        return DumbbellRepEngine.Kind(rawValue: internalID) != nil
    }

    /// 前端示范与教学展示步骤：
    /// 已映射重点动作优先返回离线硬编码口诀（避免沿用上游如侧平举“倒水”等过时指令）。
    public var guidanceSteps: [String] {
        if let curated = mappedInternalDefinition, !curated.cues.isEmpty {
            return curated.cues
        }
        return instructions
    }

    private static func uniqueZones(from muscles: [String]) -> [AvatarMuscleZone] {
        var seen = Set<AvatarMuscleZone>()
        var result: [AvatarMuscleZone] = []
        for muscle in muscles {
            if let zone = AvatarMuscleZone.fromUpstreamMuscle(muscle), seen.insert(zone).inserted {
                result.append(zone)
            }
        }
        return result
    }
}

/// 离线 887 动作全量只读目录（打包于 `TrainingCore` 资源中，零网络依赖）。
public enum FreeExerciseCatalog {
    public static let upstreamCommit = "1970b4a8326c2e2f65d289aca7f9b7420fddf48e"

    public static let manifest: FreeExerciseManifest? = {
        guard let url = Bundle.module.url(forResource: "free-exercise-db-manifest", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(FreeExerciseManifest.self, from: data)
    }()

    public static let all: [FreeExerciseRecord] = {
        guard let url = Bundle.module.url(forResource: "free-exercise-db-v1", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([FreeExerciseRecord].self, from: data) else {
            return []
        }
        return decoded
    }()

    private static let byUpstreamID: [String: FreeExerciseRecord] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    private static let internalByUpstreamID: [String: ExerciseDefinition] = {
        var map: [String: ExerciseDefinition] = [:]
        for def in ExerciseCatalog.all {
            if let upstreamID = def.upstreamID {
                map[upstreamID] = def
            }
        }
        return map
    }()

    public static func internalDefinition(forUpstreamID upstreamID: String) -> ExerciseDefinition? {
        internalByUpstreamID[upstreamID]
    }

    public static func record(forUpstreamID upstreamID: String) -> FreeExerciseRecord? {
        byUpstreamID[upstreamID]
    }

    public static func record(forInternalID internalID: String) -> FreeExerciseRecord? {
        if let def = ExerciseCatalog.definition(for: internalID), let upstreamID = def.upstreamID {
            return byUpstreamID[upstreamID]
        }
        return byUpstreamID[internalID]
    }

    /// 解析任意合法动作标识（精编目录 18 项、v3 前端键或 887 上游全量库）为稳定的日记存储 `(id, version)`。
    /// 若上游 ID 已映射到精编内部动作（如 `"Pushups"` -> `"push_up"`），自动规范化为内部 ID。
    public static func canonicalJournalID(for rawID: String) -> (id: String, version: Int)? {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let curated = ExerciseCatalog.definition(for: trimmed) {
            return (curated.id, curated.version)
        }
        if let record = byUpstreamID[trimmed] {
            if let mapped = record.mappedInternalDefinition {
                return (mapped.id, mapped.version)
            }
            return (record.id, 1)
        }
        return nil
    }

    /// 校验 `(exerciseID, version)` 是否属于已支持的精编动作库或 887 离线动作全量库。
    public static func supportsForJournal(_ rawID: String, version: Int = 1) -> Bool {
        guard version > 0 else { return false }
        if let curated = ExerciseCatalog.definition(for: rawID) {
            return curated.version == version
        }
        if let record = byUpstreamID[rawID] {
            if let mapped = record.mappedInternalDefinition {
                return mapped.version == version
            }
            return version == 1
        }
        return false
    }

    /// 查找任意合法动作的主练 3D 肌群区（兼容精编库与 887 全量库）。
    public static func primaryZone(for exerciseID: String) -> AvatarMuscleZone? {
        if let curated = ExerciseCatalog.definition(for: exerciseID) {
            return curated.primaryZone
        }
        return byUpstreamID[exerciseID]?.primaryZones.first
    }

    /// 离线多条件筛选与搜索（支持器械、上游肌群名、6 大材质区、难度与中英文关键字）。
    public static func filter(
        equipment: EquipmentKind? = nil,
        muscle: String? = nil,
        zone: AvatarMuscleZone? = nil,
        level: String? = nil,
        query: String? = nil
    ) -> [FreeExerciseRecord] {
        let normalizedMuscle = muscle?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let normalizedLevel = level?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let normalizedQuery = query?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        return all.filter { item in
            if let equipment, item.equipment != equipment {
                return false
            }
            if let normalizedMuscle, !normalizedMuscle.isEmpty {
                let matchesMuscle = item.primaryMuscles.contains(normalizedMuscle)
                    || item.secondaryMuscles.contains(normalizedMuscle)
                if !matchesMuscle { return false }
            }
            if let zone {
                let matchesZone = item.primaryZones.contains(zone) || item.secondaryZones.contains(zone)
                if !matchesZone { return false }
            }
            if let normalizedLevel, !normalizedLevel.isEmpty {
                if item.level?.lowercased() != normalizedLevel { return false }
            }
            if let normalizedQuery, !normalizedQuery.isEmpty {
                let matches = item.name.lowercased().contains(normalizedQuery)
                    || item.id.lowercased().contains(normalizedQuery)
                    || item.displayName.lowercased().contains(normalizedQuery)
                    || item.effectiveID.lowercased().contains(normalizedQuery)
                if !matches { return false }
            }
            return true
        }
    }
}
