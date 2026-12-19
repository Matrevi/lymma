import Foundation

/// 只表示和本人近期同动作相比的记录量，不推断心率或生理负荷。
enum TrainingIntensity: Equatable {
    case missing, future, rest, learning, light, moderate, strong, high

    init(ratio: Double) {
        switch ratio {
        case ..<0.6: self = .light
        case ..<1.1: self = .moderate
        case ..<1.5: self = .strong
        default: self = .high
        }
    }
}

struct TrainingYear {
    struct Day: Identifiable {
        let date: Date
        let month: Int
        let level: TrainingIntensity
        var id: Date { date }
    }

    let year: Int
    let leading: Int
    let days: [Day]
    let count: Int?
    var columns: Int { (leading + days.count + 6) / 7 }

    init(year: Int, today: Date, records: [SavedSet]?, timeZone: TimeZone = .autoupdatingCurrent,
         profileDays: [Date: TrainingIntensity] = [:]) {
        self.year = year
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
        leading = (calendar.component(.weekday, from: start) + 5) % 7
        let length = calendar.range(of: .day, in: .year, for: start)!.count

        // 负索引保留跨年基线。用自然日而非秒数跨过夏令时。
        let latest = Dictionary((records ?? []).map { ($0.draft.setID, $0) }, uniquingKeysWith: {
            $0.revision >= $1.revision ? $0 : $1
        })
        var totals: [Int: [String: Double]] = [:]
        for row in latest.values where row.confirmedReps > 0 && row.draft.finishedAt <= today {
            let day = calendar.startOfDay(for: row.draft.finishedAt)
            guard let index = calendar.dateComponents([.day], from: start, to: day).day,
                  (-28..<length).contains(index) else { continue }
            totals[index, default: [:]][row.draft.exerciseID, default: 0] += Double(row.confirmedReps)
        }
        let todayStart = calendar.startOfDay(for: today)
        days = (0..<length).map { index in
            let date = calendar.date(byAdding: .day, value: index, to: start)!
            let level: TrainingIntensity
            if date > today {
                level = .future
            } else if records == nil {
                level = .missing
            } else if let current = totals[index] {
                let ratios = current.compactMap { movement, reps -> Double? in
                    let previous = ((index - 28)..<index).compactMap { totals[$0]?[movement] }
                    guard previous.count >= 3 else { return nil }
                    return reps / Self.median(previous)
                }
                level = ratios.isEmpty ? .learning : TrainingIntensity(ratio: Self.median(ratios))
            } else {
                // 陈列只补过去的空格，不能参与上面计算实测强度的 28 天基线。
                level = date < todayStart ? profileDays[date] ?? .rest : .rest
            }
            return Day(date: date, month: calendar.component(.month, from: date), level: level)
        }
        count = records == nil ? nil : days.count {
            $0.level != .rest && $0.level != .missing && $0.level != .future
        }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    func month(at fraction: CGFloat) -> Int {
        let column = Int(max(0, min(1, fraction)) * CGFloat(columns))
        let index = min(days.count - 1, max(0, column * 7 + 3 - leading))
        return days[index].month
    }
}
