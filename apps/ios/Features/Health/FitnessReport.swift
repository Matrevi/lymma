import Foundation
import TrainingCore

/// 手机确认的组和手表整场数据各有唯一来源。手表的自动候选不计入确认次数。
struct FitnessReport {
    struct Movement: Identifiable, Sendable {
        let id: String
        let sets: [SavedSet]
        var title: String {
            definition?.displayName ?? FreeExerciseCatalog.record(forUpstreamID: id)?.displayName ?? Exercise.recordTitle(for: id)
        }
        var definition: ExerciseDefinition? { ExerciseCatalog.definition(for: id) }
        var zone: AvatarMuscleZone? { Self.primaryZone(for: id) }

        static func canonicalID(_ id: String) -> String {
            ExerciseCatalog.frontendJournalID(for: id) ?? FreeExerciseCatalog.canonicalJournalID(for: id)?.id ?? id
        }

        static func primaryZone(for rawID: String) -> AvatarMuscleZone? {
            let id = canonicalID(rawID)
            if let definition = ExerciseCatalog.definition(for: id) {
                return definition.metricKind == .reps ? definition.primaryZone : nil
            }
            return FreeExerciseCatalog.primaryZone(for: id)
        }
        var demo: Exercise? { Exercise.allCases.first { $0.cameraExerciseID == id } }
        var reviews: [CameraSetReview] { sets.compactMap(\.draft.cameraReview) }
        var reps: Int { sets.reduce(0) { $0 + $1.confirmedReps } }
    }

    struct Region: Identifiable {
        let id: AvatarMuscleZone
        let movements: [Movement]
        var count: Int { movements.reduce(0) { $0 + $1.sets.count } }
        var title: String { Self.title(for: id) }
        static func title(for id: AvatarMuscleZone) -> String {
            switch id {
            case .legs: "腿部"
            case .arms: "手臂"
            case .chest: "胸部"
            case .shoulders: "肩部"
            case .abs: "腹部"
            case .back: "背部"
            }
        }
    }

    let date: Date
    let sets: [SavedSet]
    let watches: [WatchStoredSessionSummary]
    private let representedWatchIDs: Set<UUID>
    private let weeklyProgress: MuscleProgress?
    var muscleProgress: MuscleProgress {
        weeklyProgress ?? MuscleProgress(confirmed: sets, day: date, now: date, allowReference: false)
    }

    init(date: Date, sets: [SavedSet], watches: [WatchStoredSessionSummary], representedWatchIDs: Set<UUID>? = nil,
         muscleProgress: MuscleProgress? = nil) {
        self.date = date
        self.sets = sets
        self.watches = watches
        weeklyProgress = muscleProgress
        self.representedWatchIDs = representedWatchIDs ?? Self.representedSessions(sets: sets, watches: watches)
    }

    /// 只影响自动计数的展示。旧相机组没有场次 ID，恰在交界时只覆盖刚结束的一场。
    static func representedSessions(sets: [SavedSet], watches: [WatchStoredSessionSummary]) -> Set<UUID> {
        guard !sets.isEmpty, !watches.isEmpty else { return [] }
        let motions = watches.filter { automaticReps($0) > 0 }.sorted { lhs, rhs in
            if lhs.meta.endDate != rhs.meta.endDate { return lhs.meta.endDate < rhs.meta.endDate }
            if lhs.meta.startDate != rhs.meta.startDate { return lhs.meta.startDate > rhs.meta.startDate }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        var ids = Set<UUID>()
        for set in sets {
            if let linked = set.draft.sessionID {
                ids.insert(linked)
            } else {
                let time = set.draft.finishedAt
                if let matching = motions.first(where: { $0.meta.startDate <= time && time <= $0.meta.endDate }) {
                    ids.insert(matching.id)
                }
            }
        }
        return ids
    }

    var hasTraining: Bool { !sets.isEmpty || !watches.isEmpty }
    var hasRoute: Bool { watches.contains { $0.meta.resolvedKind == .route } }
    var runningOnly: Bool { sets.isEmpty && !watches.isEmpty && watches.allSatisfy { $0.meta.resolvedKind == .route } }
    var reps: Int { sets.reduce(0) { $0 + $1.confirmedReps } }
    var movements: [Movement] { Self.movements(in: sets) }
    static func movements(in sets: [SavedSet]) -> [Movement] {
        let groups = Dictionary(grouping: sets) { record in
            Movement.canonicalID(record.draft.exerciseID)
        }
        return groups.map { pair in
            Movement(id: pair.key, sets: pair.value.sorted {
                let lhs = $0.draft, rhs = $1.draft
                return lhs.finishedAt == rhs.finishedAt ? lhs.setID.uuidString < rhs.setID.uuidString : lhs.finishedAt < rhs.finishedAt
            })
        }.sorted {
            let a = $0.sets.last?.draft.finishedAt ?? .distantPast
            let b = $1.sets.last?.draft.finishedAt ?? .distantPast
            return a == b ? $0.id < $1.id : a > b
        }
    }
    var regions: [Region] {
        let all = movements
        return AvatarMuscleZone.allCases.compactMap { zone -> Region? in
            let matches = all.filter { $0.zone == zone }
            return matches.isEmpty ? nil : Region(id: zone, movements: matches)
        }.sorted { $0.count > $1.count }
    }

    static func byDay(_ sessions: [WatchStoredSessionSummary], through now: Date) -> [Date: [WatchStoredSessionSummary]] {
        let valid = sessions.filter {
            !$0.meta.isDemo && $0.meta.startDate <= $0.meta.endDate && $0.meta.endDate <= now
        }
        let latest = Dictionary(valid.map { ($0.id, $0) }, uniquingKeysWith: { lhs, rhs in
            if lhs.isFinalFile != rhs.isFinalFile { return lhs.isFinalFile ? lhs : rhs }
            return lhs.storedAt > rhs.storedAt ? lhs : rhs
        })
        return Dictionary(grouping: latest.values.sorted { $0.meta.startDate < $1.meta.startDate }) {
            SportDates.calendar.startOfDay(for: $0.meta.startDate)
        }
    }

    // 老协议的步数、距离、训练消耗默认值为零，无法据此判定设备有实测。
    private func sum(_ reading: (WatchStoredSessionSummary) -> Double) -> Double? {
        let total = watches.map(reading).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
        return total.isFinite && total > 0 ? total : nil
    }

    var watchEnergy: Int? { sum { $0.meta.activeEnergyKcal }.flatMap { Int(exactly: $0.rounded()) } }
    /// 有效时长优先（扣除暂停），旧记录用开始到结束的跨度。
    var duration: TimeInterval? {
        if let total = sum({ $0.meta.trainingDuration }) { return total }
        return watches.contains { $0.meta.activeDuration == 0 } ? 0 : nil
    }
    var includesLegacyDuration: Bool {
        watches.contains { watch in
            guard let active = watch.meta.activeDuration else { return true }
            return !active.isFinite || active < 0
        }
    }
    /// 健身时手腕动作会被计步器误判，只统计跑步 / 步行场次。
    var steps: Int? { sum { $0.meta.resolvedKind == .route ? Double($0.meta.steps) : 0 }.flatMap { Int(exactly: $0) } }
    var meters: Double? { sum { $0.meta.resolvedKind == .route ? $0.preferredDistance : 0 } }

    var distanceReading: (value: String, unit: String)? {
        guard let meters else { return nil }
        if meters < 1 { return ("<1", "米") }
        if meters < 1_000 { return (meters.formatted(.number.precision(.fractionLength(0))), "米") }
        return ((meters / 1_000).formatted(.number.precision(.fractionLength(2))), "公里")
    }

    private static func automaticReps(_ watch: WatchStoredSessionSummary) -> Int {
        guard watch.meta.resolvedKind == .motion else { return 0 }
        return watch.meta.liveRepCount > 0 ? watch.meta.liveRepCount : max(0, watch.totalReps)
    }

    private static func automaticSets(_ watch: WatchStoredSessionSummary, reps: Int) -> Int? {
        func credible(_ groups: Int?) -> Int? {
            guard let groups, groups > 0, groups <= reps,
                  !WatchStoredSessionSummary.hasUncertainGrouping(reps: reps, sets: groups) else { return nil }
            return groups
        }

        let live = watch.meta.liveRepCount > 0
        let primary = live ? watch.meta.setCount : watch.totalSets
        if let groups = credible(primary) { return groups }

        // 旧摘要可能只存了一侧的组数。两侧都有次数时，须核对一致才能补组。
        let otherReps = live ? watch.totalReps : watch.meta.liveRepCount
        guard otherReps == reps || (otherReps == 0 && (primary ?? 0) == 0) else { return nil }
        return credible(live ? watch.totalSets : watch.meta.setCount)
    }

    /// 单场明细与全天总数共用同一份估计。已确认的场次只展示确认结果。
    private func watchCount(for watch: WatchStoredSessionSummary) -> (sets: Int?, reps: Int)? {
        guard !representedWatchIDs.contains(watch.id) else { return nil }
        let reps = Self.automaticReps(watch)
        guard reps > 0 else { return nil }
        return (Self.automaticSets(watch, reps: reps), reps)
    }

    /// 只展示尚未被手机确认组覆盖的场次，不进入正式汇总、奖励或训练部位。
    var watchCount: (sets: Int?, reps: Int)? {
        var reps = 0
        var sets: Int? = 0
        for watch in watches {
            guard let count = watchCount(for: watch) else { continue }
            let (sum, overflow) = reps.addingReportingOverflow(count.reps)
            guard !overflow else { return nil }
            reps = sum
            sets = sets.flatMap { subtotal in count.sets.map { subtotal + $0 } }
        }
        guard reps > 0 else { return nil }
        return (sets, reps)
    }

    func watchEstimate(for watch: WatchStoredSessionSummary) -> String? {
        guard let count = watchCount(for: watch) else { return nil }
        guard let sets = count.sets else { return "\(count.reps) 次" }
        return "\(sets)组 · \(count.reps)次"
    }

    var watchEstimate: String? {
        guard let count = watchCount else { return nil }
        guard let sets = count.sets else { return "累计 \(count.reps) 次" }
        return "\(sets)组 · \(count.reps)次"
    }

    var heartRate: Int? {
        var beats = 0.0
        var seconds = 0.0
        for watch in watches {
            let meta = watch.meta
            let active = meta.trainingDuration
            guard let rate = meta.averageHeartRate, rate.isFinite, rate > 0, active > 0 else { continue }
            beats += rate * active
            seconds += active
        }
        return seconds > 0 ? Int(exactly: (beats / seconds).rounded()) : nil
    }
}
