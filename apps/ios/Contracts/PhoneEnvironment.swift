import Foundation
import TrainingCore

/// 天气现象枚举（对齐 v3 `Sky`）。
enum LocalWeatherSky: String, Codable, Sendable, Equatable {
    case sunny
    case cloudy
    case rain
    case snow
    case wind
}

/// 只读本地天气快照（无权限、关闭开关或离线时整体返回 `nil`，绝不推断晴雨）。
struct LocalWeatherSnapshot: Sendable, Codable, Equatable {
    let temperatureCelsius: Int?
    let sky: LocalWeatherSky
    let fetchedAt: Date
}

/// 首页只读天气提供者契约（PB → PF）。
protocol PhoneWeatherProvider: Sendable {
    func currentWeather(enabled: Bool) async -> LocalWeatherSnapshot?
    func invalidateCache() async
}

/// 饮水定时提醒本地通知调度契约（PB → PF）。
protocol PhoneHydrationReminderScheduler: Sendable {
    /// 按饮水计划同步每日本地提醒；传 `nil` 或空分钟列表仅清理旧饮水通知、不请求通知权限。
    func syncReminders(for plan: HydrationPlanRecord?) async throws(TrainingFailure)
    func clearReminders() async
}
