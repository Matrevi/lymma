import SwiftUI
import UserNotifications

@MainActor @Observable final class MochiReminderLink: NSObject, UNUserNotificationCenterDelegate {
    static let shared = MochiReminderLink()
    var destination: String?

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await MainActor.run { self.destination = id }
    }

    static func key(_ account: UUID) -> String { "lymma.mochi.daily." + account.uuidString }

    static func cancel(_ account: UUID) {
        let ids = [key(account)]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    static func update(_ value: MochiSchedule, account: UUID) async throws {
        cancel(account)
        guard value.enabled, value.notify else { return }
        let content = UNMutableNotificationContent()
        content.title = "墨驰"
        content.body = "打开 Lymma，和墨驰聊聊"
        let time = DateComponents(hour: value.minute / 60, minute: value.minute % 60)
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: key(account), content: content, trigger: trigger))
        if Task.isCancelled { cancel(account) }
    }
}

struct MochiDailyDelivery: ViewModifier {
    let chat: MochiConversation
    let today: Date
    let accountID: UUID?
    @Environment(\.scenePhase) private var phase
    @Environment(\.timeZone) private var zone

    private struct Wake: Equatable {
        let date: Date
        let zone: TimeZone
        let schedule: MochiSchedule
        let active: Bool
    }

    func body(content: Content) -> some View {
        content
            .task(id: Wake(date: today, zone: zone, schedule: chat.schedule, active: phase == .active)) {
                guard phase == .active, chat.schedule.enabled else { return }
                while !Task.isCancelled {
                    chat.deliverIfDue()
                    guard let next = chat.schedule.next(after: .now, lastDay: chat.lastDay) else { return }
                    do { try await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow))) }
                    catch { return }
                }
            }
            .task(id: chat.schedule) {
                let schedule = chat.schedule
                guard let id = accountID else { return }
                do { try await MochiReminderLink.update(schedule, account: id) }
                catch {
                    if !Task.isCancelled {
                        chat.error = "通知未设置成功，仍可在对话里查看留言。"
                    }
                }
            }
            .onChange(of: phase) { if phase != .active { chat.save() } }
            .onDisappear { chat.stop() }
    }
}

struct MochiReminderSettings: View {
    let chat: MochiConversation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var choice: MochiSchedule
    @State private var saving = false
    @State private var denied = false

    init(chat: MochiConversation) {
        self.chat = chat
        _choice = State(initialValue: chat.schedule)
    }

    private var time: Binding<Date> {
        Binding(get: { choice.time(on: .now, calendar: .current) ?? .now }, set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            choice.minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }

    var body: some View {
        Form {
            Section {
                Toggle("每日留言", isOn: $choice.enabled).accessibilityIdentifier("mochi.daily.enabled")
                if choice.enabled {
                    DatePicker("留言时间", selection: time, displayedComponents: .hourAndMinute)
                    Toggle("通知我", isOn: $choice.notify).accessibilityIdentifier("mochi.daily.notify")
                }
            } footer: {
                if let next = choice.next(after: .now, lastDay: chat.lastDay) {
                    Text("下一次 \(next.formatted(.dateTime.month().day().hour().minute()))")
                }
            }
        }
        .animation(reduced ? nil : .snappy(duration: 0.26), value: choice.enabled)
        .navigationTitle("每日留言")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    if !choice.enabled { choice.notify = false }
                    if choice.notify { saving = true }
                    else { chat.configure(choice); dismiss() }
                }
                .disabled(saving)
                .accessibilityIdentifier("mochi.daily.save")
            }
        }
        .task(id: saving) {
            guard saving else { return }
            let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
            guard !Task.isCancelled else { return }
            saving = false
            choice.notify = allowed == true
            chat.configure(choice)
            if choice.notify { dismiss() } else { denied = true }
        }
        .alert("已开启站内留言", isPresented: $denied) {
            Button("好") { dismiss() }
            Button("打开设置") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
        } message: { Text("系统通知未开启。你可以随时在墨驰的对话里查看留言。") }
    }
}
