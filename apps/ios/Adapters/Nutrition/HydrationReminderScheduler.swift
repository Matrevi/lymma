import Foundation
import TrainingCore
#if canImport(UserNotifications)
import UserNotifications
#endif

/// 单条待注册的每日饮水本地通知规格。
struct ScheduledHydrationNotification: Sendable, Equatable {
    let identifier: String
    let hour: Int
    let minute: Int
    let title: String
    let body: String
}

/// 可注入测试替身的本地通知中心端口。
protocol HydrationNotificationCenter: Sendable {
    func requestAuthorization() async throws(TrainingFailure) -> Bool
    func pendingIdentifiers(withPrefix prefix: String) async -> [String]
    func removePending(identifiers: [String]) async
    func scheduleDaily(_ notification: ScheduledHydrationNotification) async throws(TrainingFailure)
}

/// 饮水定时提醒本地通知调度器（P1-5）。
/// - 仅在用户主动配置非空提醒分钟列表时申请通知权限；
/// - 每次更新仅替换 `lymma.hydration.` 前缀通知，不触碰应用其他通知；
/// - 清空计划时不弹权限请求，静默移除已有饮水通知。
actor HydrationReminderScheduler: PhoneHydrationReminderScheduler {
    static let identifierPrefix = "lymma.hydration."

    private let center: any HydrationNotificationCenter

    init(center: any HydrationNotificationCenter) {
        self.center = center
    }

    #if canImport(UserNotifications)
    init() {
        self.center = SystemHydrationNotificationCenter()
    }
    #endif

    func syncReminders(for plan: HydrationPlanRecord?) async throws(TrainingFailure) {
        guard let plan, !plan.reminderMinutes.isEmpty else {
            await clearReminders()
            return
        }
        guard plan.isValid else { throw .invalidInput }

        let granted = try await center.requestAuthorization()
        guard granted else { throw .denied }

        await clearReminders()

        for minuteOfDay in plan.reminderMinutes {
            let hour = minuteOfDay / 60
            let minute = minuteOfDay % 60
            let notification = ScheduledHydrationNotification(
                identifier: "\(Self.identifierPrefix)\(minuteOfDay)",
                hour: hour,
                minute: minute,
                title: "该喝水了",
                body: "喝一杯水，稳步达成今日 \(plan.goalMilliliters) mL 饮水目标。"
            )
            try await center.scheduleDaily(notification)
        }
    }

    func clearReminders() async {
        let existing = await center.pendingIdentifiers(withPrefix: Self.identifierPrefix)
        guard !existing.isEmpty else { return }
        await center.removePending(identifiers: existing)
    }
}

#if canImport(UserNotifications)
struct SystemHydrationNotificationCenter: HydrationNotificationCenter {
    func requestAuthorization() async throws(TrainingFailure) -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            throw .unavailable
        }
    }

    func pendingIdentifiers(withPrefix prefix: String) async -> [String] {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
    }

    func removePending(identifiers: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func scheduleDaily(_ notification: ScheduledHydrationNotification) async throws(TrainingFailure) {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default

        var components = DateComponents()
        components.hour = notification.hour
        components.minute = notification.minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: notification.identifier,
            content: content,
            trigger: trigger
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            throw .saveFailed
        }
    }
}
#endif
