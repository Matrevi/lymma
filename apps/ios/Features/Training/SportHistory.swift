import Foundation
import TrainingCore

enum SportMetric: String, CaseIterable, Identifiable {
    case weight = "体重", fat = "体脂率"
    case duration = "训练时长", volume = "负重训练量", days = "训练天数", reps = "动作次数"
    var id: Self { self }
    var isBody: Bool { self == .weight || self == .fat }
    var unit: String {
        switch self {
        case .weight: "kg"
        case .fat: "%"
        case .duration: "分钟"
        case .volume: "kg·次"
        case .days: "天"
        case .reps: "次"
        }
    }

    func formatted(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(isBody ? 1 : 0)))
    }
}

struct SportPoint: Identifiable {
    let id: Int
    let date: Date
    let end: Date
    let value: Double?

    var label: String {
        let start = SportDates.dateLabel(date)
        return date == end ? start : start + "至" + SportDates.dateLabel(end)
    }
}

struct SportHistory {
    struct Muscle: Identifiable {
        let name: String
        let sets: Int
        var id: String { name }
    }

    private struct Day {
        let date: Date
        var readings: [SportMetric: Double] = [:]
        var sets: [String: Int] = [:]
    }

    private let days: [Day]
    private let liveSnapshot: TrainingTrendsSnapshot?
    let journalAvailable: Bool

    static func confirmedDays(_ records: [SavedSet]?, today: Date, calendar: Calendar) -> Set<Date> {
        Set(repetitions(records, through: today, calendar: calendar).keys)
    }

    static func confirmedSets(_ records: [SavedSet]?, through today: Date) -> [SavedSet] {
        let latest = Dictionary((records ?? []).map { ($0.draft.setID, $0) }, uniquingKeysWith: {
            $0.revision >= $1.revision ? $0 : $1
        })
        return latest.values.filter { $0.confirmedReps > 0 && $0.draft.finishedAt <= today }
    }

    private static func repetitions(_ records: [SavedSet]?, through today: Date, calendar: Calendar) -> [Date: Double] {
        var counts = [Date: Double]()
        for record in confirmedSets(records, through: today) {
            counts[calendar.startOfDay(for: record.draft.finishedAt), default: 0] += Double(record.confirmedReps)
        }
        return counts
    }

    init(today: Date, records: [SavedSet]?, calendar: Calendar = SportDates.calendar,
         fixtures: Bool = true, liveSnapshot: TrainingTrendsSnapshot? = nil, fatLossTrend: FatLossTrend? = nil) {
        self.liveSnapshot = liveSnapshot
        journalAvailable = liveSnapshot?.journalAvailable ?? (records != nil)
        let end = calendar.startOfDay(for: today)
        let counts = Self.repetitions(records, through: today, calendar: calendar)
        // 详情可独立切换天数。体征按日合并，避免离开原快照窗口时清空已经读取的日期。
        var weight = [String: Double]()
        var fat = [String: Double]()
        if let trend = fatLossTrend {
            for row in trend.including(liveSnapshot) {
                if let value = row.weightKg { weight[row.localDate] = value }
                if let value = row.bodyFatPercent { fat[row.localDate] = value }
            }
        } else {
            for point in liveSnapshot?.points(for: .weight) ?? [] { weight[point.startLocalDate] = point.value }
            for point in liveSnapshot?.points(for: .fat) ?? [] { fat[point.startLocalDate] = point.value }
        }
        days = (0..<90).reversed().compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: end) else { return nil }
            var day = Day(date: date)
            if let count = counts[date] {
                day.readings[.reps] = count
                day.readings[.days] = 1
            }
            #if DEBUG
            if fixtures && liveSnapshot == nil { Self.populate(&day, offset: offset) }
            #endif
            if fatLossTrend != nil || liveSnapshot != nil {
                let key = SportDates.key(date, calendar: calendar)
                day.readings[.weight] = weight[key]
                day.readings[.fat] = fat[key]
            }
            return day
        }
    }

    func points(_ metric: SportMetric, days range: Int) -> [SportPoint] {
        if let liveSnapshot, liveSnapshot.windowDays == range, !metric.isBody {
            let coreMetric: SportTrendMetric = switch metric {
            case .weight: .weight
            case .fat: .fat
            case .duration: .duration
            case .volume: .volume
            case .days: .days
            case .reps: .reps
            }
            let raw = liveSnapshot.points(for: coreMetric)
            if !raw.isEmpty {
                return raw.map { pt in
                    SportPoint(
                        id: pt.id,
                        date: Self.parseLocalDate(pt.startLocalDate) ?? .now,
                        end: Self.parseLocalDate(pt.endLocalDate) ?? .now,
                        value: pt.value
                    )
                }
            }
        }
        let window = Array(days.suffix(range))
        let step = metric.isBody || range <= 30 ? 1 : 7
        return stride(from: 0, to: window.count, by: step).map { lower in
            let upper = min(window.count, lower + step)
            let values = window[lower..<upper].compactMap { $0.readings[metric] }
            return SportPoint(id: lower / step, date: window[lower].date, end: window[upper - 1].date,
                              value: values.isEmpty ? nil : values.reduce(0, +))
        }
    }

    /// 只有确认没有训练时，累计量才从零开始。有训练但未采集的指标仍然缺测。
    func hasNoTraining(days range: Int) -> Bool {
        if let liveSnapshot, liveSnapshot.windowDays == range {
            return liveSnapshot.hasNoTraining
        }
        return journalAvailable && days.suffix(range).allSatisfy { $0.readings[.days] == nil }
    }

    func muscles(days range: Int) -> [Muscle] {
        if let liveSnapshot, liveSnapshot.windowDays == range {
            return liveSnapshot.muscleSets.map { Muscle(name: $0.displayName, sets: $0.sets) }.sorted {
                $0.sets == $1.sets ? $0.name < $1.name : $0.sets > $1.sets
            }
        }
        var sets = [String: Int]()
        for day in days.suffix(range) {
            for (muscle, count) in day.sets { sets[muscle, default: 0] += count }
        }
        return sets.map { Muscle(name: $0.key, sets: $0.value) }.sorted {
            $0.sets == $1.sets ? $0.name < $1.name : $0.sets > $1.sets
        }
    }

    private static func parseLocalDate(_ ymd: String) -> Date? {
        let parts = ymd.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return SportDates.calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    #if DEBUG
    // 调试界面的独立数据源，不给本机日记补天数、次数或完成状态。
    private static func populate(_ day: inout Day, offset: Int) {
        let i = 6 - offset % 7
        let weeks = offset / 7
        // 保留近期的原始读数。长区间的曲线包含不同周期的波动。
        let t = Double(offset)
        let weight = 68.4 + t * 0.013 + 0.25 * sin(t * 0.51) - 0.14 * sin(t * 1.25)
        let fat = 17.8 + t * 0.009 - 0.18 * sin(t * 0.33) + 0.13 * sin(t * 1.16)
        day.readings[.weight] = weeks == 0 ? [68.1, 68.3, 68.5, 68.2, 68.1, 68.3, 68.4][i] : (weight * 10).rounded() / 10
        day.readings[.fat] = weeks == 0 ? [18.2, 18.0, 18.1, 17.8, 17.9, 17.7, 17.8][i] : (fat * 10).rounded() / 10
        let durations = [24, 16, 45, 32, 20, 58, 31]
        if weeks > 0 && (offset % 4 == 0 || offset % 9 == 0) { return }
        day.readings[.duration] = Double(durations[i] + (weeks * (i + 1)) % 14)
        let work: [[(String, Int, Int, Double?)]] = [
            [("胸", 4, 10, 20), ("肩", 3, 12, 10)],
            [("核心", 3, 14, nil)],
            [("背", 5, 10, 18), ("臂", 3, 10, 12)],
            [("腿", 4, 12, 24), ("核心", 3, 15, nil)],
            [("肩", 2, 12, 8), ("臂", 3, 12, 10)],
            [("腿", 6, 10, 24), ("背", 3, 10, 18)],
            [("胸", 3, 12, 20), ("核心", 3, 12, nil)]
        ]
        for (name, sets, reps, load) in work[i] {
            day.sets[name, default: 0] += sets
            if let load { day.readings[.volume, default: 0] += load * Double(sets * reps) }
        }
    }
    #endif
}
