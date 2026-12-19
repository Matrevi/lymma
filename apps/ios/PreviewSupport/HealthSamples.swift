import Foundation

/// 体验会话的历史日汇总。不会生成训练记录、餐食或提醒事件。
enum HealthSamples {
    static func reading(on date: Date, today: Date) -> (energy: Int, intake: Int, water: Int)? {
        guard let offset = SportDates.calendar.dateComponents([.day], from: date, to: today).day,
              (1..<90).contains(offset) else { return nil }
        return (240 + offset * 137 % 420, 1250 + offset * 211 % 720, 1250 + (offset * 3 % 5) * 250)
    }
}
