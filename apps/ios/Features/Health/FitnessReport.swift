import Foundation
import TrainingCore

/// 手机确认的组和手表整场数据各有唯一来源。手表的自动候选不计入确认次数。
struct FitnessReport {
    struct Movement: Identifiable {
        let id: String
        let sets: [SavedSet]
        var title: String { definition?.displayName ?? Exercise.recordTitle(for: id) }
        var definition: ExerciseDefinition? { ExerciseCatalog.definition(for: id) }
        var demo: Exercise? { Exercise.allCases.first { $0.cameraExerciseID == id } }
        var reviews: [CameraSetReview] { sets.compactMap(\.draft.cameraReview) }
        var reps: Int { sets.reduce(0) { $0 + $1.confirmedReps } }
    }

    struct Region: Identifiable {
        let id: AvatarMuscleZone
        let movements: [Movement]
        var count: Int { movements.reduce(0) { $0 + $1.sets.count } }
        var title: String {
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
    var hasTraining: Bool { !sets.isEmpty || !watches.isEmpty }
    var runningOnly: Bool { sets.isEmpty && !watches.isEmpty && watches.allSatisfy { $0.meta.resolvedKind == .route } }
    var reps: Int { sets.reduce(0) { $0 + $1.confirmedReps } }
    var movements: [Movement] {
        let groups = Dictionary(grouping: sets) { record in
            let id = record.draft.exerciseID
            return FreeExerciseCatalog.canonicalJournalID(for: id)?.id ?? id
        }
        return groups.map { Movement(id: $0.key, sets: $0.value) }.sorted {
            let a = $0.sets.last?.draft.finishedAt ?? .distantPast
            let b = $1.sets.last?.draft.finishedAt ?? .distantPast
            return a == b ? $0.id < $1.id : a > b
        }
    }
    var regions: [Region] {
        let all = movements
        return AvatarMuscleZone.allCases.compactMap { zone -> Region? in
            let matches = all.filter { FreeExerciseCatalog.primaryZone(for: $0.id) == zone }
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
    var duration: TimeInterval? { sum { $0.meta.trainingDuration } }
    /// 健身时手腕动作会被计步器误判，只统计跑步 / 步行场次。
    var steps: Int? { sum { $0.meta.resolvedKind == .route ? Double($0.meta.steps) : 0 }.flatMap { Int(exactly: $0) } }
    var meters: Double? { sum { $0.meta.resolvedKind == .route ? $0.preferredDistance : 0 } }

    /// 手表健身场次的自动计数，未经本人确认，只在没有确认组时展示，不进入汇总、奖励或训练部位。
    var watchCount: (sets: Int?, reps: Int)? {
        let motions = watches.filter { $0.meta.resolvedKind == .motion }
        let reps = motions.reduce(0) { $0 + max(0, $1.meta.liveRepCount > 0 ? $1.meta.liveRepCount : $1.totalReps) }
        guard reps > 0 else { return nil }
        let setCounts = motions.map { $0.meta.setCount ?? ($0.totalSets > 0 ? $0.totalSets : nil) }
        let sets = setCounts.allSatisfy { $0 != nil } ? setCounts.reduce(0) { $0 + max(0, $1 ?? 0) } : nil
        return (sets.flatMap { $0 > 0 ? $0 : nil }, reps)
    }

    var heartRate: Int? {
        var beats = 0.0
        var seconds = 0.0
        for watch in watches {
            let meta = watch.meta
            guard let rate = meta.averageHeartRate, rate.isFinite, rate > 0, meta.duration > 0 else { continue }
            beats += rate * meta.duration
            seconds += meta.duration
        }
        return seconds > 0 ? Int(exactly: (beats / seconds).rounded()) : nil
    }
}
