import Foundation
import Observation
import TrainingCore

struct MochiMessage: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable { case typed, spoken, answer, daily }
    var id = UUID()
    var date = Date.now
    let kind: Kind
    let text: String
    var unread = false
    var cardIDs: [UUID]?
    var sourceMode: AgentSourceMode?
    var toolTrace: AgentToolTrace?

    var plateauResult: AgentToolTrace? {
        guard kind == .answer, let toolTrace, toolTrace.isPlateauAnalysis,
              FatLossPlateauStatus(rawValue: toolTrace.plateauStatus) != nil else { return nil }
        return toolTrace
    }

    func calendarReceipt(on today: Date = .now) -> String? {
        guard kind == .answer, let trace = toolTrace, trace.name == "read_training_calendar",
              trace.invokedBy == "server", !trace.callId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let day = trace.localDate, CalendarDayPlan.isValidLocalDateKey(day) else { return nil }
        let result: String
        switch trace.status {
        case "empty": result = "暂无安排"
        case "rest": result = "休息日"
        case "training": result = "有训练安排"
        default: return nil
        }
        let title = day == SportDates.key(today) ? "已查看今日日历" : "已查看 \(day) 日历"
        return title + " · " + result
    }

    var displayText: String {
        let legacy = "规则回复 · "
        guard kind == .answer, sourceMode == nil, text.hasPrefix(legacy) else { return text }
        return String(text.dropFirst(legacy.count))
    }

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
    @ObservationIgnored private let localAgent: (any PhonePersonalAgent)?
    private var agent: (any PhonePersonalAgent)? { isCloud ? service?.active?.agent : localAgent }
    @ObservationIgnored var onCardProposed: ((AgentDecisionCard) -> Void)?
    @ObservationIgnored var onCardApplied: ((DecisionCardApplyOutcome) -> Void)?
    @ObservationIgnored var onPlateauDiscussed: ((String) -> Void)?
    private var loadFailed = false
    @ObservationIgnored private var reply: Task<Void, Never>?
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    private(set) var busy = false
    private(set) var statusPhase: String?
    private(set) var pendingCards: [AgentDecisionCard] = []
    private var deciding = Set<UUID>()
    var cardNotice: String?
    var openRequested = false
    var readingPosition: UUID?
    var error: String?
    var service: MochiService? {
        didSet {
            // 旧版本的本机待发消息只能恢复为草稿，不能阻塞在线会话或被自动投递。
            if service != nil, !isCloud, history.pending != nil { removePending(edit: true) }
        }
    }
    private(set) var cloudSession: LANConnection?
    var isCloud: Bool { cloudSession != nil }
    private var parked: (messages: [MochiMessage], cards: [AgentDecisionCard])?
    private var awaitingService = false
    var canSubmit: Bool { !busy && !awaitingService && history.pending == nil && !syncing }
    var replyStatus: String? {
        if awaitingService { return "正在连接墨驰…" }
        if busy { return "墨驰正在回复…" }
        if failedID != nil { return "未收到完整回复，点此查看或重试" }
        return nil
    }

    static let weakMusclePrompt = "帮我看看最近哪些肌群比较薄弱，怎么补强？"
    static let plateauPrompt = "帮我分析最近的减脂趋势，有没有进入平台期？"

    func prepareService() async {
        guard let service, let session = await service.prepare(),
              !Task.isCancelled, self.service === service, !isCloud,
              !busy, !syncing, history.pending == nil, deciding.isEmpty else { return }
        parked = (history.messages, pendingCards)
        history.messages.removeAll()
        pendingCards.removeAll()
        cloudSession = session.link
        do {
            try await syncCloud()
            if isCloud { await session.agent.flushPendingFeedback() }
        } catch {
            restoreLocal()
        }
    }

    private func restoreLocal() {
        guard let parked else { return }
        history.messages = parked.messages
        pendingCards = parked.cards
        self.parked = nil
        cloudSession = nil
        messageIDs.removeAll()
        readingPosition = nil
        cardNotice = nil
        save()
    }

    func endService() {
        stop()
        service?.shutdown()
        service = nil
        cloudSession = nil
    }

    private(set) var syncing = false
    private var messageIDs: [String: UUID] = [:]

    func syncCloud(clear: Bool = false, afterQuestion: UUID? = nil) async throws {
        guard !busy, !syncing, let cloudSession else { return }
        syncing = true
        defer { syncing = false }
        let result = try await cloudSession.history(clear: clear)
        guard !Task.isCancelled, !busy, self.cloudSession === cloudSession else { return }
        mergeCloudHistory(result, clear: clear, afterQuestion: afterQuestion)
        if clear { try await agent?.clearConversation() }
    }

    func mergeCloudHistory(_ result: LANConnection.History, clear: Bool = false, afterQuestion: UUID? = nil) {
        // 自动回读可能晚于新回复。主动刷新、清空和初次加载仍以服务端为准。
        if let afterQuestion, !result.turns.contains(where: { $0.messageID == afterQuestion }) { return }
        var answers = [UUID: MochiMessage]()
        for (question, answer) in zip(history.messages, history.messages.dropFirst())
                where question.mine && answer.kind == .answer {
            answers[question.id] = answer
        }
        let original = history.pending.flatMap { id in messages.first { $0.id == id } }
        history.messages = result.turns.flatMap { turn in
            let kind: MochiMessage.Kind = turn.inputKind == "voice_transcript" ? .spoken : .typed
            let questionID = turn.messageID ?? messageIDs[turn.runId] ?? UUID()
            let previous = answers[questionID]
            let answerID = previous?.id ?? messageIDs[turn.runId + ":reply"] ?? UUID()
            messageIDs[turn.runId] = questionID
            messageIDs[turn.runId + ":reply"] = answerID
            return [MochiMessage(id: questionID, date: turn.at, kind: kind, text: turn.question),
                    MochiMessage(id: answerID, date: turn.at, kind: .answer, text: turn.reply,
                                 unread: previous?.unread ?? (original?.id == questionID),
                                 cardIDs: pendingCards.filter { $0.runID == turn.runId }.map(\.id),
                                 sourceMode: turn.sourceMode, toolTrace: turn.toolTrace)]
        }
        if !clear, let original, !messages.contains(where: { $0.id == original.id }) {
            history.messages.append(original)
        } else {
            history.pending = nil
        }
        let retained = Set(result.turns.map(\.runId))
        pendingCards.removeAll { !retained.contains($0.runID ?? "") }
        if clear {
            messageIDs.removeAll()
            cardNotice = nil
        }
    }

    func refreshCloud(clear: Bool = false) {
        Task {
            do { try await syncCloud(clear: clear) }
            catch { self.error = "在线操作未确认。请先刷新对话，再确认是否清除。" }
        }
    }
    var messages: [MochiMessage] { history.messages }

    func cards(for message: MochiMessage) -> [AgentDecisionCard] {
        guard let ids = message.cardIDs, !ids.isEmpty else { return [] }
        return pendingCards.filter { ids.contains($0.id) }
    }

    /// 旧版本的本机消息没有关联信息，单独展示，避免把待办误归给新回复。
    var unlinkedCards: [AgentDecisionCard] {
        guard !isCloud, !pendingCards.isEmpty else { return [] }
        let linked = Set(messages.flatMap { $0.cardIDs ?? [] })
        return pendingCards.filter { !linked.contains($0.id) }
    }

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
        self.localAgent = agent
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
                await MainActor.run {
                    if self?.isCloud == true { self?.parked?.cards = cards }
                    else { self?.pendingCards = cards }
                }
            }
        }
    }

    func save() {
        draftSave?.cancel()
        guard let file, !loadFailed else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var local = history
            if let parked {
                local.messages = parked.messages
                local.pending = nil
            }
            try JSONEncoder().encode(local).write(to: file, options: [.atomic, .completeFileProtection])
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
        if let agent = localAgent {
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
                        let message = MochiMessage(date: now, kind: .daily, text: text, unread: true)
                        if self?.isCloud == true { self?.parked?.messages.append(message) }
                        else { self?.history.messages.append(message) }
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

    func send(_ text: String, spoken: Bool = false,
              startWorkout: (PhoneWorkoutMode) -> Bool = { _ in false },
              onAnswer: @escaping (String) -> Void = { _ in }) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !awaitingService, history.pending == nil else {
            if spoken {
                keepUnsentTranscript(trimmed)
                error = "上一条消息尚未处理完，这次语音已转成草稿。"
            }
            return
        }
        // 仅处理本次用户输入。重放、历史同步和模型输出都不经过这条启动路径。
        if let mode = PhoneWorkoutMode.command(trimmed) {
            guard startWorkout(mode) else { error = "暂时无法开练，请稍后重试。"; return }
            if !spoken { history.draft = "" }
            save()
            return
        }
        if syncing {
            if spoken { keepUnsentTranscript(trimmed) }
            error = "对话正在同步，请稍后再发。"
            return
        }
        if let service, !isCloud {
            awaitingService = true
            Task { [weak self] in
                guard let self else { return }
                await prepareService()
                awaitingService = false
                guard self.service === service else { return }
                guard isCloud else {
                    if spoken { keepUnsentTranscript(trimmed) }
                    else if draft.isEmpty { draft = trimmed }
                    error = "暂时无法连接墨驰，消息未发送。请稍后重试。"
                    return
                }
                send(trimmed, spoken: spoken, onAnswer: onAnswer)
            }
            return
        }
        let message = MochiMessage(kind: spoken ? .spoken : .typed, text: trimmed)
        if !spoken { history.draft = "" }
        history.messages.append(message)
        history.pending = message.id
        respond(onAnswer: onAnswer)
    }

    private func keepUnsentTranscript(_ text: String) {
        draft = [draft, text].filter { !$0.isEmpty }.joined(separator: "\n")
        save()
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
            var confirmedAnswer = false
            var answerSource: AgentSourceMode?
            var toolTrace: AgentToolTrace?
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
                    case .completed(let source, let msg):
                        answerSource = source
                        toolTrace = msg.toolTrace
                        if self?.isCloud == true {
                            confirmedAnswer = !msg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            answer = msg.text
                        }
                        if answer.isEmpty { answer = msg.text }
                    case .degraded(_, let fallbackMsg, let fallbackCards):
                        if self?.isCloud == true {
                            self?.busy = false
                            self?.statusPhase = nil
                            self?.error = fallbackMsg.text
                            return
                        }
                        answerSource = fallbackMsg.sourceMode
                        if answer.isEmpty { answer = fallbackMsg.text }
                        for card in fallbackCards where !proposedCards.contains(where: { $0.id == card.id }) {
                            proposedCards.append(card)
                        }
                    }
                }
            }

            guard !Task.isCancelled, self?.history.pending == id else { return }
            if self?.isCloud == true, !confirmedAnswer {
                self?.busy = false
                self?.statusPhase = nil
                self?.error = "没有收到完整回复。请刷新对话，如果仍没有回答，可以重试这条消息。"
                return
            }
            if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                answer = await MochiReplies.answer(context)
            }
            guard !Task.isCancelled, let self, history.pending == id else { return }
            let response = MochiMessage(kind: .answer, text: answer, unread: true,
                                        cardIDs: proposedCards.map(\.id), sourceMode: answerSource, toolTrace: toolTrace)
            history.messages.append(response)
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
                onPlateauDiscussed?(response.displayText)
            }
            history.pending = nil
            busy = false
            statusPhase = nil
            save()
            onAnswer(response.displayText)
            if isCloud { try? await syncCloud(afterQuestion: id) }
        }
    }

    func applyCard(_ card: AgentDecisionCard, feedback: CardFeedbackSignal = .none) {
        guard let agent, deciding.insert(card.id).inserted else { return }
        Task { [weak self] in
            defer { self?.deciding.remove(card.id) }
            do {
                let outcome = try await agent.applyCard(card, feedback: feedback)
                await MainActor.run {
                    guard let self else { return }
                    self.pendingCards.removeAll { $0.id == card.id }
                    switch outcome {
                    case .appliedCalendarSchedule:
                        self.cardNotice = "已写入健康日历（共 \(card.calendarPlans.count) 天安排，已实时同步）"
                    case .appliedMealPlan(let meals):
                        self.cardNotice = "已写入一周排餐（共 \(meals.count) 餐，已实时同步）"
                    case .appliedMealSwap:
                        self.cardNotice = "已更新排餐并实时同步至一周排餐"
                    default:
                        self.cardNotice = "已确认并应用「\(card.title)」"
                    }
                    self.onCardApplied?(outcome)
                }
            } catch TrainingFailure.unavailable {
                self?.error = "尚未核对卡片。请检查网络并刷新。"
            } catch {
                await MainActor.run {
                    self?.error = "未能确认这张卡片。请核对本机安排，必要时重新生成。"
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
        guard deciding.insert(card.id).inserted else { return }
        Task { [weak self] in
            defer { self?.deciding.remove(card.id) }
            do { try await agent.dismissCard(card, feedback: feedback) }
            catch { self?.error = "忽略操作未确认，请刷新。"; return }
            await MainActor.run {
                self?.pendingCards.removeAll { $0.id == card.id }
                self?.cardNotice = "已在本机忽略这条建议"
            }
        }
    }

    private static func isPlateauPrompt(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["平台期", "掉秤", "体重不动", "瘦不下来", "plateau"].contains { lowered.contains($0) }
    }

    private static func inferScene(from text: String) -> AgentScene {
        if CloudAgentAdapter.isAnalysisOnly(text) { return .weeklyReview }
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
            || lowered.contains("计划") || lowered.contains("排表")
            || lowered.contains("calendar") || lowered.contains("schedule") {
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
        let restoreDraft = isCloud && busy
        reply?.cancel()
        if let agent {
            Task { await agent.cancelActiveTurn() }
        }
        busy = false
        statusPhase = nil
        if restoreDraft { removePending(edit: true) }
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
