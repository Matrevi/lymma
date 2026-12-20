import Foundation
import TrainingCore

/// 单账号物理隔离的 Personal Agent 受保护原子本地存储。
///
/// 职责：
/// - 持久化单账号唯一私人墨驰对话（含消息幂等去重、未读锚点、未发送草稿）；
/// - 独立持久化每日主动留言日程与同日去重标记（清空对话绝不关闭每日留言）；
/// - 持久化待决/已决类型化决策卡状态、本地 `learned_rules` 镜像与 `feedback_outbox.json` 离线反馈队列；
/// - 统一使用 `.atomic` + `.completeFileProtectionUnlessOpen` + `isExcludedFromBackup = true`。
actor LocalAgentStore {
    private static let currentSchema = 1

    private struct ConversationBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var sessionID: String?
        var messages: [AgentSessionMessage]
        var draftText: String
    }

    private struct ScheduleBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var schedule: DailyBriefSchedule
    }

    private struct CardsBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var cards: [AgentDecisionCard]
    }

    private struct RulesMirrorBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var rules: [LearnedRuleSnapshot]
    }

    private struct FeedbackOutboxBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var items: [PendingCardFeedback]
    }

    private let sessionOnly: Bool
    private var sessionBoxes: [URL: Data] = [:]
    private let folder: URL
    private let accountKey: String

    private var conversationFile: URL { folder.appending(path: "conversation.json") }
    private var scheduleFile: URL { folder.appending(path: "daily_brief_schedule.json") }
    private var cardsFile: URL { folder.appending(path: "decision_cards.json") }
    private var rulesMirrorFile: URL { folder.appending(path: "learned_rules_mirror.json") }
    private var feedbackOutboxFile: URL { folder.appending(path: "feedback_outbox.json") }

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "Agent"),
        accountKey: String = LocalAchievementStore.defaultAccountID,
        sessionOnly: Bool = false
    ) {
        self.sessionOnly = sessionOnly
        self.folder = folder
        self.accountKey = accountKey
    }

    var currentAccountKey: String { accountKey }

    // MARK: - Conversation, Draft & Unread

    func sessionID() throws(TrainingFailure) -> String? {
        try readConversationBox().sessionID
    }

    func saveSessionID(_ sessionID: String) throws(TrainingFailure) {
        var box = try readConversationBox()
        box.sessionID = sessionID
        box.generation += 1
        try writeBox(box, to: conversationFile)
    }

    func messages() throws(TrainingFailure) -> [AgentSessionMessage] {
        try readConversationBox().messages
    }

    /// 幂等追加消息：若同一 `idempotencyKey` 已存在，直接返回已有消息且不重复写入。
    @discardableResult
    func appendMessage(_ message: AgentSessionMessage) throws(TrainingFailure) -> AgentSessionMessage {
        var box = try readConversationBox()
        if let existing = box.messages.first(where: { $0.idempotencyKey == message.idempotencyKey }) {
            return existing
        }
        box.messages.append(message)
        box.generation += 1
        try writeBox(box, to: conversationFile)
        return message
    }

    func updateMessage(id: UUID, status: AgentMessageStatus, text: String? = nil) throws(TrainingFailure) {
        var box = try readConversationBox()
        guard let index = box.messages.firstIndex(where: { $0.id == id }) else { return }
        box.messages[index].status = status
        if let text {
            box.messages[index].text = text
        }
        box.generation += 1
        try writeBox(box, to: conversationFile)
    }

    func unreadCount() throws(TrainingFailure) -> Int {
        try readConversationBox().messages.filter { !$0.isRead && $0.role != .user }.count
    }

    func markRead(upTo messageID: UUID) throws(TrainingFailure) {
        var box = try readConversationBox()
        guard let targetIndex = box.messages.firstIndex(where: { $0.id == messageID }) else { return }
        var changed = false
        for i in 0...targetIndex where !box.messages[i].isRead {
            box.messages[i].isRead = true
            changed = true
        }
        guard changed else { return }
        box.generation += 1
        try writeBox(box, to: conversationFile)
    }

    func draftText() throws(TrainingFailure) -> String {
        try readConversationBox().draftText
    }

    func saveDraftText(_ text: String) throws(TrainingFailure) {
        var box = try readConversationBox()
        box.draftText = text
        box.generation += 1
        try writeBox(box, to: conversationFile)
    }

    /// 清空对话、草稿与未读；不影响每日留言日程与开关（对齐 `pf-mochi-conversation.md`）。
    func clearConversation() throws(TrainingFailure) {
        var box = try readConversationBox()
        box.sessionID = nil
        box.messages = []
        box.draftText = ""
        box.generation += 1
        try writeBox(box, to: conversationFile)
    }

    // MARK: - Daily Brief Schedule

    func dailyBriefSchedule() throws(TrainingFailure) -> DailyBriefSchedule {
        if let box: ScheduleBox = try readBox(from: scheduleFile) {
            return box.schedule
        }
        return DailyBriefSchedule()
    }

    func saveDailyBriefSchedule(_ schedule: DailyBriefSchedule) throws(TrainingFailure) {
        let existingGen: Int64 = (try readBox(from: scheduleFile) as ScheduleBox?)?.generation ?? 0
        let box = ScheduleBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: existingGen + 1,
            schedule: schedule
        )
        try writeBox(box, to: scheduleFile)
    }

    func markDailyBriefDelivered(localDate: String) throws(TrainingFailure) {
        var schedule = try dailyBriefSchedule()
        schedule.lastDeliveredLocalDate = localDate
        try saveDailyBriefSchedule(schedule)
    }

    func hasDeliveredDailyBrief(on localDate: String) throws(TrainingFailure) -> Bool {
        try dailyBriefSchedule().lastDeliveredLocalDate == localDate
    }

    // MARK: - Decision Cards

    func allCards() throws(TrainingFailure) -> [AgentDecisionCard] {
        if let box: CardsBox = try readBox(from: cardsFile) {
            return box.cards
        }
        return []
    }

    func pendingCards(now: Date = .now) throws(TrainingFailure) -> [AgentDecisionCard] {
        try allCards().filter { card in
            guard card.kind != .retiredCartEdit, card.status == .pending else { return false }
            if let expiresAt = card.expiresAt, expiresAt <= now {
                return false
            }
            return true
        }
    }

    func upsertCard(_ card: AgentDecisionCard) throws(TrainingFailure) {
        var box = try readCardsBox()
        if let index = box.cards.firstIndex(where: { $0.id == card.id || $0.idempotencyKey == card.idempotencyKey }) {
            guard box.cards[index].status == .pending || card.status != .pending else { return }
            box.cards[index] = card
        } else {
            box.cards.append(card)
        }
        box.generation += 1
        try writeBox(box, to: cardsFile)
    }

    func updateCardStatus(id: UUID, status: DecisionCardStatus) throws(TrainingFailure) {
        var box = try readCardsBox()
        guard let index = box.cards.firstIndex(where: { $0.id == id }) else { return }
        box.cards[index].status = status
        box.generation += 1
        try writeBox(box, to: cardsFile)
    }

    // MARK: - Learned Rules Mirror & Feedback Outbox

    func learnedRulesMirror() throws(TrainingFailure) -> [LearnedRuleSnapshot] {
        if let box: RulesMirrorBox = try readBox(from: rulesMirrorFile) {
            return box.rules
        }
        return []
    }

    func saveLearnedRulesMirror(_ rules: [LearnedRuleSnapshot]) throws(TrainingFailure) {
        let existingGen: Int64 = (try readBox(from: rulesMirrorFile) as RulesMirrorBox?)?.generation ?? 0
        let box = RulesMirrorBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: existingGen + 1,
            rules: rules
        )
        try writeBox(box, to: rulesMirrorFile)
    }

    func pendingFeedbackItems() throws(TrainingFailure) -> [PendingCardFeedback] {
        if let box: FeedbackOutboxBox = try readBox(from: feedbackOutboxFile) {
            return box.items
        }
        return []
    }

    func enqueueFeedback(_ item: PendingCardFeedback) throws(TrainingFailure) {
        var box = try readFeedbackOutboxBox()
        guard !box.items.contains(where: { $0.idempotencyKey == item.idempotencyKey }) else { return }
        box.items.append(item)
        box.generation += 1
        try writeBox(box, to: feedbackOutboxFile)
    }

    func removeFeedback(id: UUID) throws(TrainingFailure) {
        var box = try readFeedbackOutboxBox()
        box.items.removeAll { $0.id == id }
        box.generation += 1
        try writeBox(box, to: feedbackOutboxFile)
    }

    // MARK: - Private Atomic I/O

    private func readConversationBox() throws(TrainingFailure) -> ConversationBox {
        if let box: ConversationBox = try readBox(from: conversationFile) {
            return box
        }
        return ConversationBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: 0,
            sessionID: nil,
            messages: [],
            draftText: ""
        )
    }

    private func readCardsBox() throws(TrainingFailure) -> CardsBox {
        if let box: CardsBox = try readBox(from: cardsFile) {
            return box
        }
        return CardsBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: 0,
            cards: []
        )
    }

    private func readFeedbackOutboxBox() throws(TrainingFailure) -> FeedbackOutboxBox {
        if let box: FeedbackOutboxBox = try readBox(from: feedbackOutboxFile) {
            return box
        }
        return FeedbackOutboxBox(
            schema: Self.currentSchema,
            minWriterSchema: Self.currentSchema,
            generation: 0,
            items: []
        )
    }

    private func readBox<T: Decodable>(from url: URL) throws(TrainingFailure) -> T? {
        do {
            let data: Data
            if sessionOnly && url != feedbackOutboxFile {
                guard let stored = sessionBoxes[url] else { return nil }
                data = stored
            } else {
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                data = try Data(contentsOf: url)
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(T.self, from: data)
        } catch {
            throw .damagedStore
        }
    }

    private func writeBox<T: Encodable>(_ value: T, to url: URL) throws(TrainingFailure) {
        do {
            if sessionOnly && url != feedbackOutboxFile {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                sessionBoxes[url] = try encoder.encode(value)
                return
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var dirURL = folder
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            try? dirURL.setResourceValues(dirValues)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(value)

            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            #else
            try data.write(to: url, options: [.atomic])
            #endif

            var fileURL = url
            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            try? fileURL.setResourceValues(fileValues)
        } catch {
            throw .saveFailed
        }
    }
}
