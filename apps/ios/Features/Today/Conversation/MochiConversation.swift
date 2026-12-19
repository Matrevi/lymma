import Foundation
import Observation

struct MochiMessage: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable { case typed, spoken, answer, daily }
    var id = UUID()
    var date = Date.now
    let kind: Kind
    let text: String
    var unread = false
    var mine: Bool { kind == .typed || kind == .spoken }
}

struct MochiSchedule: Codable, Equatable, Sendable {
    var enabled = false
    var minute = 8 * 60
    var notify = false

    func time(on date: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                      of: date, matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    func next(after date: Date, lastDay: Date?, calendar: Calendar = .current) -> Date? {
        guard enabled, let today = time(on: date, calendar: calendar) else { return nil }
        if today > date, lastDay.map({ calendar.isDate($0, inSameDayAs: date) }) != true { return today }
        return calendar.date(byAdding: .day, value: 1, to: date).flatMap { time(on: $0, calendar: calendar) }
    }
}

/// 一次登录共享一个实例。标签页的滑动预览只能读取它，不触发回复或留言。
@MainActor @Observable final class MochiConversation {
    private struct History: Codable {
        var messages: [MochiMessage] = []
        var draft = ""
        var readAloud = false
        var schedule = MochiSchedule()
        var scheduledFrom = Date.distantPast
        var lastDay: Date?
        var pending: UUID?
    }

    private var history = History()
    private let file: URL?
    private var loadFailed = false
    @ObservationIgnored private var reply: Task<Void, Never>?
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    private(set) var busy = false
    var openRequested = false
    var readingPosition: UUID?
    var error: String?
    var messages: [MochiMessage] { history.messages }
    var unread: [MochiMessage] { messages.filter(\.unread) }
    var failedID: UUID? { busy ? nil : history.pending }
    var schedule: MochiSchedule { history.schedule }
    var lastDay: Date? { history.lastDay }
    var readAloud: Bool {
        get { history.readAloud }
        set { history.readAloud = newValue; save() }
    }
    var draft: String {
        get { history.draft }
        set {
            history.draft = newValue
            draftSave?.cancel()
            draftSave = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                self?.save()
            }
        }
    }

    init(folder: URL? = nil, preview: Bool = false) {
        file = folder?.appending(path: "mochi-conversation.json")
        if let file, FileManager.default.fileExists(atPath: file.path) {
            do { history = try JSONDecoder().decode(History.self, from: Data(contentsOf: file)) }
            catch {
                loadFailed = true
                self.error = "暂时无法读取对话，原记录已保留。请解锁后重新打开。"
            }
        } else if preview {
            history.messages = [MochiMessage(kind: .daily, text: "今天想在家练，还是去健身房？", unread: true)]
        }
    }

    func save() {
        draftSave?.cancel()
        guard let file, !loadFailed else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: file, options: [.atomic, .completeFileProtection])
        } catch { self.error = "本次更改还没保存到本机，请重试。" }
    }

    func markRead(_ ids: [UUID]) {
        let visible = Set(ids)
        var changed = false
        for index in history.messages.indices where history.messages[index].unread
                && visible.contains(history.messages[index].id) {
            history.messages[index].unread = false
            changed = true
        }
        if changed { save() }
    }

    func configure(_ schedule: MochiSchedule, now: Date = .now) {
        if schedule.enabled != history.schedule.enabled || schedule.minute != history.schedule.minute {
            history.scheduledFrom = now
        }
        history.schedule = schedule
        save()
    }

    func deliverIfDue(now: Date = .now, calendar: Calendar = .current) {
        guard schedule.enabled, let due = schedule.time(on: now, calendar: calendar),
              due <= now, due > history.scheduledFrom, calendar.isDate(due, inSameDayAs: now) else { return }
        let day = calendar.startOfDay(for: now)
        if let lastDay, calendar.startOfDay(for: lastDay) >= day { return }
        let morning = ["今天想在家练，还是去健身房？", "今天有多少时间留给运动？", "今天想练力量，还是做点有氧？"]
        let evening = ["今天哪一段训练最有意思？", "明天想动一动，还是留给自己休息？", "今晚有空聊聊明天的安排吗？"]
        let prompts = calendar.component(.hour, from: now) < 17 ? morning : evening
        history.messages.append(MochiMessage(date: now, kind: .daily,
            text: prompts[calendar.component(.day, from: now) % prompts.count], unread: true))
        history.lastDay = now
        save()
    }

    func send(_ text: String, spoken: Bool = false, onAnswer: @escaping (String) -> Void = { _ in }) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, history.pending == nil else { return }
        let message = MochiMessage(kind: spoken ? .spoken : .typed, text: trimmed)
        if !spoken { history.draft = "" }
        history.messages.append(message)
        history.pending = message.id
        respond(onAnswer: onAnswer)
    }

    func respond(onAnswer: @escaping (String) -> Void = { _ in }) {
        guard !busy, let id = history.pending else { return }
        busy = true
        save()
        let context = Array(messages.suffix(8))
        reply = Task { [weak self] in
            let answer = await MochiReplies.answer(context)
            guard !Task.isCancelled, let self, history.pending == id else { return }
            history.messages.append(MochiMessage(kind: .answer, text: answer, unread: true))
            history.pending = nil
            busy = false
            save()
            onAnswer(answer)
        }
    }

    func stop() {
        reply?.cancel()
        busy = false
        save()
    }

    func removePending(edit: Bool) {
        guard let id = failedID, let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let original = history.messages.remove(at: index)
        if edit { draft = [draft, original.text].filter { !$0.isEmpty }.joined(separator: "\n") }
        history.pending = nil
        save()
    }

    func clear() {
        reply?.cancel()
        busy = false
        history.messages.removeAll()
        readingPosition = nil
        history.pending = nil
        history.draft = ""
        save()
    }
}
