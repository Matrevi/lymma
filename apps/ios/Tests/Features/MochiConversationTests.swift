import Foundation
import Testing
@testable import LymmaPhone

@Suite @MainActor struct MochiConversationTests {
    private let calendar = Calendar(identifier: .gregorian)

    @Test func scheduleMatchesTodayOnlyAndSkipsDuplicates() throws {
        let chat = MochiConversation()
        let day = calendar.startOfDay(for: .now)
        let time = try #require(calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day))
        chat.configure(MochiSchedule(enabled: true), now: time.addingTimeInterval(-30))
        chat.deliverIfDue(now: time.addingTimeInterval(-1), calendar: calendar)
        #expect(chat.messages.isEmpty)
        chat.deliverIfDue(now: time, calendar: calendar)
        chat.deliverIfDue(now: time, calendar: calendar)
        #expect(chat.unread.count == 1)
        chat.configure(MochiSchedule(enabled: true, minute: 540), now: time)
        chat.deliverIfDue(now: time.addingTimeInterval(3700), calendar: calendar)
        #expect(chat.unread.count == 1)
        let later = try #require(calendar.date(byAdding: .day, value: 4, to: time))
        chat.deliverIfDue(now: later.addingTimeInterval(5400), calendar: calendar)
        #expect(chat.unread.count == 2)
        chat.markRead([chat.messages[1].id])
        #expect(chat.unread.map(\.id) == [chat.messages[0].id])
        chat.clear()
        chat.deliverIfDue(now: later.addingTimeInterval(7100), calendar: calendar)
        #expect(chat.messages.isEmpty)
    }

    @Test func lateOptInAndCancellation() throws {
        let chat = MochiConversation()
        let time = try #require(calendar.date(bySettingHour: 12, minute: 0, second: 0, of: .now))
        chat.configure(MochiSchedule(enabled: true), now: time)
        chat.deliverIfDue(now: time, calendar: calendar)
        #expect(chat.messages.isEmpty)
        let next = try #require(chat.schedule.next(after: time, lastDay: nil, calendar: calendar))
        #expect(!calendar.isDate(next, inSameDayAs: time))
        chat.configure(MochiSchedule(), now: time)
        chat.deliverIfDue(now: next, calendar: calendar)
        #expect(chat.messages.isEmpty)
    }

    @Test func isolatedStorageAndDraft() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let chat = MochiConversation(folder: folder)
        chat.draft = "想去跑步"
        chat.readAloud = true
        let restored = MochiConversation(folder: folder)
        #expect(restored.readAloud && restored.draft == "想去跑步")
        #expect(MochiConversation(folder: folder.appending(path: "another")).draft.isEmpty)
        #expect(MochiConversation(preview: true).unread.count == 1)
        restored.clear()
        #expect(MochiConversation(folder: folder).draft.isEmpty)
    }

    @Test func interruptionAndClearNeverRecreateReplies() async {
        let chat = MochiConversation()
        chat.send("  ")
        #expect(chat.messages.isEmpty)
        chat.draft = "草稿"
        chat.send("哑铃", spoken: true)
        chat.send("重复")
        #expect(chat.messages.count == 1 && chat.draft == "草稿")
        chat.stop()
        #expect(chat.failedID == chat.messages.first?.id)
        chat.removePending(edit: true)
        #expect(chat.draft.contains("哑铃"))
        chat.send(chat.draft)
        chat.clear()
        await Task.yield()
        #expect(chat.messages.isEmpty && !chat.busy && chat.failedID == nil)
    }

    @Test func spokenAndTypedTurnsShareContext() {
        let messages = [MochiMessage(kind: .spoken, text: "一对哑铃"), MochiMessage(kind: .typed, text: "二十分钟")]
        #expect(MochiReplies.local(messages).contains("哑铃"))
    }
}
