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
    @ObservationIgnored private let agent: (any PhonePersonalAgent)?
    @ObservationIgnored var onCardProposed: ((AgentDecisionCard) -> Void)?
    @ObservationIgnored var onCardApplied: ((DecisionCardApplyOutcome) -> Void)?
    @ObservationIgnored var onPlateauDiscussed: ((String) -> Void)?
    private var loadFailed = false
    @ObservationIgnored private var reply: Task<Void, Never>?
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    private(set) var busy = false
    private(set) var statusPhase: String?
    private(set) var pendingCards: [AgentDecisionCard] = []
    var cardNotice: String?
    var openRequested = false
    var readingPosition: UUID?
    var error: String?
    var messages: [MochiMessage] { history.messages }
    var unread: [MochiMessage] { messages.filter(\.unread) }
    var failedID: UUID? { busy ? nil : history.pending }
    var schedule: MochiSchedule { history.schedule }
    var lastDay: Date? { history.lastDay }
    var supportsMemoryManagement: Bool { agent != nil }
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

    init(folder: URL? = nil, preview: Bool = false, agent: (any PhonePersonalAgent)? = nil) {
        self.agent = agent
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
        if let agent {
            Task { [weak self] in
                let cards = (try? await agent.pendingCards()) ?? []
                await MainActor.run { self?.pendingCards = cards }
            }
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
        if let agent {
            history.lastDay = now
            save()
            let localDate = SportDates.key(now, calendar: calendar)
            let localHour = calendar.component(.hour, from: now)
            Task { [weak self] in
                let trigger = ProactiveTrigger(
                    kind: .dailyBrief,
                    localDate: localDate,
                    localHour: localHour
                )
                if let outcome = try? await agent.evaluateProactive(trigger: trigger) {
                    guard outcome.decision == .notify, let text = outcome.message?.text, !text.isEmpty else {
                        return
                    }
                    await MainActor.run {
                        self?.history.messages.append(MochiMessage(date: now, kind: .daily, text: text, unread: true))
                        self?.save()
                    }
                }
            }
            return
        }
        let morning = ["今天想在家练，还是去健身房？", "今天有多少时间留给运动？", "今天想练力量，还是做点有氧？"]
        let evening = ["今天哪一段训练最有意思？", "明天想动一动，还是留给自己休息？", "今晚有空聊聊明天的安排吗？"]
        let prompts = calendar.component(.hour, from: now) < 17 ? morning : evening
        history.messages.append(MochiMessage(date: now, kind: .daily,
            text: prompts[calendar.component(.day, from: now) % prompts.count], unread: true))
        history.lastDay = now
        save()
    }

    func askMochi(_ prompt: String) {
        openRequested = true
        send(prompt)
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
        statusPhase = nil
        cardNotice = nil
        save()
        let context = Array(messages.suffix(8))
        let lastUser = context.last(where: \.mine)
        let currentAgent = agent
        reply = Task { [weak self] in
            var answer = ""
            var proposedCards: [AgentDecisionCard] = []

            if let currentAgent, let lastUser {
                let scene = Self.inferScene(from: lastUser.text)
                let inputKind: AgentMessageInputKind = lastUser.kind == .spoken ? .voiceTranscript : .text
                let stream = await currentAgent.sendTurn(
                    scene: scene,
                    prompt: lastUser.text,
                    inputKind: inputKind,
                    idempotencyKey: id.uuidString
                )
                for await event in stream {
                    if Task.isCancelled {
                        await currentAgent.cancelActiveTurn()
                        return
                    }
                    switch event {
                    case .phase(let code):
                        self?.statusPhase = Self.phaseDisplay(code)
                    case .textDelta(let delta):
                        answer += delta
                    case .cardProposed(let card):
                        if !proposedCards.contains(where: { $0.id == card.id }) {
                            proposedCards.append(card)
                        }
                    case .completed(_, let msg):
                        if answer.isEmpty { answer = msg.text }
                    case .degraded(_, let fallbackMsg, let fallbackCards):
                        if answer.isEmpty { answer = fallbackMsg.text }
                        for card in fallbackCards where !proposedCards.contains(where: { $0.id == card.id }) {
                            proposedCards.append(card)
                        }
                    }
                }
            }

            if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                answer = await MochiReplies.answer(context)
            }
            guard !Task.isCancelled, let self, history.pending == id else { return }
            history.messages.append(MochiMessage(kind: .answer, text: answer, unread: true))
            if !proposedCards.isEmpty {
                for card in proposedCards {
                    if let idx = pendingCards.firstIndex(where: { $0.id == card.id }) {
                        pendingCards[idx] = card
                    } else {
                        pendingCards.insert(card, at: 0)
                    }
                    onCardProposed?(card)
                }
            }
            if let userPrompt = lastUser?.text, Self.isPlateauPrompt(userPrompt) {
                onPlateauDiscussed?(answer)
            }
            history.pending = nil
            busy = false
            statusPhase = nil
            save()
            onAnswer(answer)
        }
    }

    func applyCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal = .none) {
        guard let agent else { return }
        Task { [weak self] in
            do {
                let outcome = try await agent.applyCard(card, feedback: feedback)
                await MainActor.run {
                    guard let self else { return }
                    self.pendingCards.removeAll { $0.id == card.id }
                    switch outcome {
                    case .appliedCalendarSchedule:
                        self.cardNotice = "已写入健康日历（共 \(card.calendarPlans.count) 天安排，已实时同步）"
                    case .appliedWorkoutCart(let cart):
                        self.cardNotice = "已同步至训练计划车（共 \(cart.items.count) 个动作）"
                    case .appliedMealPlan(let meals):
                        self.cardNotice = "已写入一周排餐（共 \(meals.count) 餐，已实时同步）"
                    case .appliedMealSwap:
                        self.cardNotice = "已更新排餐并实时同步至一周排餐"
                    default:
                        self.cardNotice = "已确认并应用「\(card.title)」"
                    }
                    self.onCardApplied?(outcome)
                }
            } catch {
                await MainActor.run {
                    self?.error = "计划版本已更新或卡片已过期，请让墨驰重新生成草案。"
                    self?.pendingCards.removeAll { $0.id == card.id }
                }
            }
        }
    }

    func dismissCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal = .notNeeded) {
        guard let agent else {
            pendingCards.removeAll { $0.id == card.id }
            return
        }
        Task { [weak self] in
            try? await agent.dismissCard(card, feedback: feedback)
            await MainActor.run {
                self?.pendingCards.removeAll { $0.id == card.id }
                self?.cardNotice = "已忽略该建议，墨驰会记住你的偏好"
            }
        }
    }

    private static func isPlateauPrompt(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["平台期", "掉秤", "体重不动", "瘦不下来", "plateau"].contains { lowered.contains($0) }
    }

    private static func inferScene(from text: String) -> AgentScene {
        let lowered = text.lowercased()
        if lowered.contains("平台期") || lowered.contains("掉秤") || lowered.contains("体重不动")
            || lowered.contains("复盘") || lowered.contains("总结") || lowered.contains("plateau") {
            return .weeklyReview
        }
        if lowered.contains("吃") || lowered.contains("餐") || lowered.contains("蛋白")
            || lowered.contains("饮食") || lowered.contains("菜谱") || lowered.contains("meal") || lowered.contains("diet") {
            return .nutrition
        }
        if lowered.contains("日历") || lowered.contains("排期") || lowered.contains("排课")
            || lowered.contains("薄弱") || lowered.contains("练得少") || lowered.contains("短板")
            || lowered.contains("计划") || lowered.contains("安排") || lowered.contains("哑铃")
            || lowered.contains("练什么") || lowered.contains("calendar") || lowered.contains("schedule") {
            return .planCoach
        }
        if lowered.contains("本周") {
            return .weeklyReview
        }
        if lowered.contains("刚练完") || lowered.contains("练后") || lowered.contains("酸痛") {
            return .postWorkout
        }
        return .general
    }

    private static func phaseDisplay(_ code: String) -> String {
        switch code {
        case "projecting_context": "正在整理脱敏训练背景…"
        case "retrieving_memory": "正在回忆你的训练习惯…"
        case "reasoning": "墨驰正在思考…"
        case "validating_card": "正在校验计划草案…"
        default: "墨驰正在回复…"
        }
    }

    func stop() {
        reply?.cancel()
        if let agent {
            Task { await agent.cancelActiveTurn() }
        }
        busy = false
        statusPhase = nil
        save()
    }

    func removePending(edit: Bool) {
        guard let id = failedID, let index = messages.firstIndex(where: { $0.id == id }) else { return }
        let original = history.messages.remove(at: index)
        if edit { draft = [draft, original.text].filter { !$0.isEmpty }.joined(separator: "\n") }
        history.pending = nil
        save()
    }

    func loadMemorySnapshot() async -> AgentMemorySnapshot? {
        guard let agent else { return nil }
        return try? await agent.memorySnapshot()
    }

    func deleteMemoryEntry(targetType: String, targetID: String) async -> Bool {
        guard let agent else { return false }
        do {
            try await agent.deleteMemoryEntry(targetType: targetType, targetID: targetID)
            return true
        } catch {
            self.error = "当前离线或服务暂不可用，未能删除该记忆条目。"
            return false
        }
    }

    func clearCloudMemory() async -> Bool {
        guard let agent else { return false }
        do {
            try await agent.clearCloudMemory()
            return true
        } catch {
            self.error = "当前离线或服务暂不可用，未能清空云端记忆。"
            return false
        }
    }

    func clear() {
        reply?.cancel()
        if let agent {
            Task {
                await agent.cancelActiveTurn()
                try? await agent.clearConversation()
            }
        }
        busy = false
        statusPhase = nil
        pendingCards.removeAll()
        cardNotice = nil
        history.messages.removeAll()
        readingPosition = nil
        history.pending = nil
        history.draft = ""
        save()
    }
}
