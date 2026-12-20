import Foundation
import TrainingCore

extension FitnessReport {
    /// 本地 7 日主练组数的独立刻度。与当天动作占比、48 小时负荷和 30 天分布分别计算。
    struct MuscleProgress: Sendable {
        enum Source: String, Sendable {
            case recorded, reference, noData, unavailable
        }

        enum Level: String, CaseIterable, Sendable {
            case green, yellow, orange, red

            init(percent: Int) {
                switch percent {
                case ..<25: self = .green
                case ..<50: self = .yellow
                case ..<75: self = .orange
                default: self = .red
                }
            }

            var title: String {
                switch self {
                case .green: "轻量"
                case .yellow: "适中"
                case .orange: "较高"
                case .red: "高"
                }
            }
        }

        struct Zone: Identifiable, Sendable {
            let id: AvatarMuscleZone
            let count: Int?
            let percent: Int?
            let movements: [Movement]
            let importedMovements: [ImportedMovement]
            var title: String { Region.title(for: id) }
            var level: Level? { percent.map(Level.init(percent:)) }
        }

        /// 独立的训练分布。按动作展示日期和组数，不能用于创建个人日记或评价姿势。
        struct ImportedMovement: Identifiable, Sendable {
            let id: String
            let title: String
            let date: Date
            let count: Int
        }

        private static let order: [AvatarMuscleZone] = [.chest, .shoulders, .back, .legs, .abs, .arms]
        private static let distribution: [(daysAgo: Int, id: String, count: Int)] = [
            (1, "crunch", 2), (1, "single_arm_dumbbell_row", 4), (1, "dumbbell_bicep_curl", 3),
            (2, "dumbbell_bench_press", 5), (2, "dumbbell_lateral_raise", 3),
            (3, ExerciseCatalog.bodyweightSquatID, 4), (3, "standing_calf_raise", 3),
            (5, "push_up", 4), (5, "dumbbell_shoulder_press", 3), (5, "dumbbell_overhead_tricep_extension", 2),
            (6, "dumbbell_squat", 3)
        ]

        private static func imported(on date: Date, calendar: Calendar) -> [AvatarMuscleZone: [ImportedMovement]] {
            var result = [AvatarMuscleZone: [ImportedMovement]]()
            for row in distribution {
                guard let action = ExerciseCatalog.definition(for: row.id),
                      let day = calendar.date(byAdding: .day, value: -row.daysAgo, to: date) else { continue }
                result[action.primaryZone, default: []].append(
                    ImportedMovement(id: action.id, title: action.displayName, date: day, count: row.count)
                )
            }
            return result
        }

        let source: Source
        let isRestDay: Bool
        let zones: [Zone]

        /// 输入来自 SportHistory.confirmedSets，已经按组 ID 保留最新有效修订并排除未来时刻。
        init(confirmed: [SavedSet]?, day: Date, now: Date, calendar: Calendar = SportDates.calendar,
             plannedRest: Bool = false, allowReference: Bool = true) {
            let selected = calendar.startOfDay(for: day)
            let today = calendar.startOfDay(for: now)
            let start = calendar.date(byAdding: .day, value: -6, to: selected) ?? selected
            let end = calendar.date(byAdding: .day, value: 1, to: selected) ?? selected
            let recent = (confirmed ?? []).filter { selected <= today && (start..<end).contains($0.draft.finishedAt) }
            let movements = FitnessReport.movements(in: recent).filter { $0.zone != nil }
            isRestDay = plannedRest && !recent.contains { $0.draft.finishedAt >= selected }
            let origin: Source
            if confirmed == nil {
                origin = .unavailable
            } else if !movements.isEmpty {
                origin = .recorded
            } else if allowReference, selected == today, !plannedRest,
                      !(confirmed ?? []).contains(where: {
                          $0.draft.finishedAt < start && Movement.primaryZone(for: $0.draft.exerciseID) != nil
                      }) {
                origin = .reference
            } else {
                origin = .noData
            }
            source = origin
            let imported = origin == .reference ? Self.imported(on: today, calendar: calendar) : [:]
            zones = Self.order.map { id in
                let matches = movements.filter { $0.zone == id }
                let rows = imported[id, default: []]
                let count: Int? = switch origin {
                case .recorded: matches.reduce(0) { $0 + $1.sets.count }
                case .reference: rows.reduce(0) { $0 + $1.count }
                case .noData, .unavailable: nil
                }
                let percent = count.map { (min(12, $0) * 100 + 6) / 12 }
                return Zone(id: id, count: count, percent: percent, movements: matches, importedMovements: rows)
            }
        }

        var confirmedCounts: [String: Int] {
            guard source == .recorded else { return [:] }
            return planningCounts?.filter { $0.value > 0 } ?? [:]
        }

        /// 展示与智能分析共用六区组数，个人训练历史只用 confirmedCounts。
        var planningCounts: [String: Int]? {
            guard source == .recorded || source == .reference else { return nil }
            return Dictionary(uniqueKeysWithValues: zones.compactMap { zone in
                zone.count.map { (zone.id.rawValue, $0) }
            })
        }

        var planningLevels: [String: String]? {
            guard source == .recorded || source == .reference else { return nil }
            return Dictionary(uniqueKeysWithValues: zones.compactMap { zone in
                zone.level.map { (zone.id.rawValue, $0.rawValue) }
            })
        }
    }
}
