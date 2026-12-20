#if DEBUG
import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Suite("服务会话")
struct LANConnectionTests {
    @Test @MainActor func unavailableServiceKeepsQuestionForRetry() async throws {
        let chat = MochiConversation()
        chat.service = MochiService { throw LANConnection.Failure.offline }
        chat.draft = "合成草稿"
        chat.send(chat.draft)
        for _ in 0..<100 {
            if chat.error != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(chat.error != nil)
        #expect(chat.messages.isEmpty)
        #expect(chat.draft == "合成草稿")
        #expect(!chat.busy)
        #expect(!chat.isCloud)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_API_DEVICE_CHECK"] == "1"))
    @MainActor func automaticLoginAndRestore() async throws {
        let staged = URL.cachesDirectory.appending(path: "lymma-api-probe.json")
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try await LANConnection.importDeployment(staged: staged, destination: file)
        #expect(!FileManager.default.fileExists(atPath: staged.path))
        let account = UUID()
        let first = try await LANConnection.automatic(account: account, file: file)
        #expect(try await first.health().ready)
        let member = await first.member
        let saved = try JSONDecoder().decode(LANConnection.Setup.self, from: Data(contentsOf: file))
        #expect(saved.grant == nil)
        await first.close()
        let restored = try await LANConnection.automatic(account: account, file: file)
        #expect(await restored.member == member)
        #expect(try await restored.health().ready)
        let other = try await LANConnection.automatic(account: UUID(), file: file)
        #expect(await other.member != member)
        #expect(try await other.history().turns.isEmpty)
        await other.disconnect()
        await restored.disconnect()
        let afterLogout = try await LANConnection.automatic(account: account, file: file)
        #expect(await afterLogout.member == member)
        #expect(try await afterLogout.health().ready)
        await afterLogout.disconnect()

        guard ProcessInfo.processInfo.environment["LYMMA_LAN_MODEL_CHECK"] == "1" else { return }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let installation = try #require(saved.installation)
        let oldPreference = "lymma.online.text.v1." + installation.uuidString + "." + account.uuidString
        UserDefaults.standard.set(false, forKey: oldPreference)
        defer { UserDefaults.standard.removeObject(forKey: oldPreference) }
        let runtime = PhoneWatchRuntime.live(folder: folder, issued: .now)
        let service = try #require(MochiService.configured(account: account, runtime: runtime, file: file))
        let chat = MochiConversation(folder: folder, agent: runtime.personalAgent)
        chat.service = service
        await chat.prepareService()
        let active = try #require(service.active)
        #expect(await active.link.member == member)
        try #require(try await active.link.history().turns.isEmpty)
        try #require(chat.isCloud)
        chat.draft = "留给下一条的文字草稿"
        var transcript = MochiTranscript()
        _ = transcript.update("我打算下周一练胸", final: false)
        _ = transcript.end()
        let result = transcript.update("我打算下周一练胸，周三练背，这样安排合理吗？", final: true)
        let question = try #require(result)
        var spokenReply: String?
        var replyID: UUID?
        chat.send(question, spoken: true, onAnswer: { text in
            spokenReply = text
            replyID = chat.unread.last?.id
        })
        for _ in 0..<260 {
            if chat.messages.count >= 2 && !chat.busy && !chat.syncing { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(chat.isCloud)
        let remote = try await active.link.history()
        #expect(remote.turns.count == 1)
        #expect(remote.turns.first?.sourceMode == .cloudPersonalized)
        let turn = try #require(remote.turns.first)
        #expect(turn.inputKind == "voice_transcript" && turn.question == question)
        #expect(chat.draft == "留给下一条的文字草稿")
        #expect(spokenReply == turn.reply)
        #expect(chat.messages.last?.text == turn.reply)
        let answerID = try #require(replyID)
        #expect(chat.replyStatus == nil && chat.unread.map(\.id) == [answerID])
        #expect(chat.unread.last?.text == turn.reply)
        chat.markRead([answerID])
        try await chat.syncCloud()
        #expect(chat.unread.isEmpty && chat.messages.last?.id == answerID)
        #expect(chat.messages.first?.kind == .spoken)
        #expect(chat.pendingCards.isEmpty)
        if ProcessInfo.processInfo.environment["LYMMA_INTENT_CHECK"] == "1" {
            func ask(_ text: String) async throws {
                let count = chat.messages.count
                chat.send(text)
                for _ in 0..<240 {
                    if chat.messages.count > count && !chat.busy && !chat.syncing { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                try #require(chat.messages.count == count + 2)
            }
            try await ask("那就照刚才说的排吧，只排这两天。")
            let proposal = try #require(chat.messages.last)
            let card = try #require(chat.cards(for: proposal).first)
            #expect(card.kind == .calendarPlan && card.sourceMode == .cloudPersonalized)
            #expect(card.calendarPlans.count == 2)
            try await ask("日历在哪里看？")
            let followUp = try #require(chat.messages.last)
            #expect(chat.pendingCards.count == 1)
            #expect(chat.cards(for: followUp).isEmpty)
            #expect(chat.cards(for: chat.messages[3]).map(\.id) == [card.id])
            #expect(chat.unlinkedCards.isEmpty)
        }
        #expect(MochiConversation(folder: folder).messages.isEmpty)
        try await chat.syncCloud(clear: true)
        #expect(chat.messages.isEmpty)
        chat.endService()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_API_DEVICE_CHECK"] == "1" &&
                      ProcessInfo.processInfo.environment["LYMMA_LAN_MODEL_CHECK"] == "1"))
    @MainActor func musclePlanRoundTrip() async throws {
        let today = SportDates.key(.now)
        try await checkOnlineTurn("根据训练度帮我安排未来一周的训练计划") { turn, cards in
            try #require(cards.count == 1)
            let card = cards[0]
            #expect(card.kind == .calendarPlan && card.status == .pending)
            #expect(card.runID == turn.runId && card.sourceMode == turn.sourceMode)
            #expect(Set(card.calendarPlans.map(\.localDate)).count == 7 && card.calendarPlans.count == 7)
            let ordered = card.calendarPlans.sorted { $0.localDate < $1.localDate }
            let last = try #require(ordered.last)
            #expect(ordered.first?.localDate == today)
            #expect(ordered.map(\.localDate) == TrainingAnalyticsEngine.windowDateKeys(endingAt: last.localDate, count: 7))
            let first = try #require(ordered.first { !$0.isRestDay })
            #expect(first.items.contains { FreeExerciseCatalog.primaryZone(for: $0.exerciseID) == .abs })
            print("Muscle plan HTTPS history=\(turn.sourceMode.rawValue) card=\(card.sourceMode.rawValue) days=\(ordered.count) first=\(first.items.map(\.exerciseID))")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_API_DEVICE_CHECK"] == "1" &&
                      ProcessInfo.processInfo.environment["LYMMA_LAN_MODEL_CHECK"] == "1"))
    @MainActor func muscleAnalysisRoundTrip() async throws {
        try await checkOnlineTurn("帮我看看最近哪些肌群比较薄弱，怎么补强？") { turn, cards in
            let reply = turn.reply.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "％", with: "%")
            #expect(cards.isEmpty)
            #expect(reply.contains("腹") || reply.contains("核心"))
            #expect(["17%", "2组", "较低", "较少", "最少", "最低", "薄弱", "优先"].contains { reply.contains($0) })
            #expect(["卷腹", "死虫", "平板支撑", "举腿", "抬腿"].contains { reply.contains($0) })
            #expect(reply.contains("组") && (reply.contains("次") || reply.contains("秒")))
            #expect(!["配色", "演示数据", "预设", "无法判断", "没有训练记录"].contains { reply.contains($0) })
            print("Muscle analysis HTTPS history=\(turn.sourceMode.rawValue) cards=\(cards.count) abs17=\(reply.contains("17%"))")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_API_DEVICE_CHECK"] == "1" &&
                      ProcessInfo.processInfo.environment["LYMMA_LAN_MODEL_CHECK"] == "1"))
    @MainActor func plateauAnalysisRoundTrip() async throws {
        try await checkOnlineTurn("帮我分析最近的减脂趋势，有没有进入平台期？") { turn, cards in
            let reply = turn.reply
            let trace = try #require(turn.toolTrace)
            #expect(trace.isPlateauAnalysis && trace.name == "analyze_fat_loss_plateau")
            #expect(!trace.callId.isEmpty && ["model", "server"].contains(trace.invokedBy))
            #expect(trace.plateauStatus == "suspected_plateau" && trace.calorieBalanceBand == "near_maintenance")
            #expect(trace.recommendation == "review_portions")
            #expect(trace.trackedBodyDaysLast28 == 28 && trace.activeTrainingDaysLast14 == 6)
            #expect(trace.trackedIntakeDaysLast7 == 7)
            #expect(cards.isEmpty && reply.contains("平台期"))
            #expect(["均值", "平均", "周均", "记录", "步数", "训练", "饮食", "摄入", "睡眠"].contains { reply.contains($0) })
            #expect(!["演示数据", "预设", "无法判断", "没有体重数据", "数据不足", "没有进入平台期"].contains { reply.contains($0) })
            print("Plateau analysis HTTPS history=\(turn.sourceMode.rawValue) tool=\(trace.name) invokedBy=\(trace.invokedBy) cards=\(cards.count)")
        }
    }

    @MainActor private func checkOnlineTurn(
        _ prompt: String,
        check: (LANConnection.History.Turn, [AgentDecisionCard]) throws -> Void
    ) async throws {
        let staged = URL.cachesDirectory.appending(path: "lymma-api-probe.json")
        let account = UUID()
        let folder = URL.temporaryDirectory.appending(path: account.uuidString)
        let file = folder.appending(path: "test-api.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await LANConnection.importDeployment(staged: staged, destination: file)
        let runtime = PhoneWatchRuntime.live(folder: folder, issued: .now)
        let service = try #require(MochiService.configured(account: account, runtime: runtime, file: file))
        let chat = MochiConversation(folder: folder, agent: runtime.personalAgent)
        chat.service = service
        await chat.prepareService()
        defer { chat.endService() }
        let active = try #require(service.active)
        try #require(chat.isCloud && chat.messages.isEmpty)
        let original = try await runtime.planStore.calendarSchedule()
        try #require(original.plans.isEmpty)
        do {
            chat.send(prompt)
            for _ in 0..<260 {
                if !chat.busy && !chat.syncing && chat.messages.count >= 2 { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let reply = try #require(chat.messages.last)
            let cards = chat.cards(for: reply)
            #expect(chat.pendingCards.map(\.id) == cards.map(\.id))
            #expect(try await runtime.planStore.calendarSchedule() == original)
            let remote = try await active.link.history()
            try #require(chat.isCloud && remote.turns.count == 1)
            let turn = try #require(remote.turns.first)
            #expect(turn.question == prompt && !turn.reply.isEmpty)
            #expect(!turn.runId.isEmpty && reply.sourceMode == turn.sourceMode)
            #expect(reply.text == turn.reply && !reply.text.hasPrefix("规则回复"))
            // 验证即时回执与历史回读独立成立，不能只看回答里有没有「平台期」。
            let immediate = try await active.agent.conversationHistory()
            let answer = try #require(immediate.last { $0.role == .assistant })
            #expect(answer.text == turn.reply && answer.toolTrace == turn.toolTrace)
            #expect(reply.toolTrace == turn.toolTrace && chat.messages.first?.id == turn.messageID)
            #expect(try await runtime.bodyMetricsStore.allRecords().isEmpty)
            #expect(try await runtime.nutritionStore.plannedMeals().isEmpty)
            try check(turn, cards)
            try await chat.syncCloud(clear: true)
            #expect(chat.messages.isEmpty)
        } catch {
            _ = try? await active.link.history(clear: true)
            throw error
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_API_DEVICE_CHECK"] == "1" &&
                      ProcessInfo.processInfo.environment["LYMMA_CALENDAR_CHECK"] == "1"))
    @MainActor func todayCalendarRoundTrip() async throws {
        let staged = URL.cachesDirectory.appending(path: "lymma-api-probe.json")
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "test-api.json")
        try await LANConnection.importDeployment(staged: staged, destination: file)
        let runtime = PhoneWatchRuntime.live(folder: folder, issued: .now)
        let service = try #require(MochiService.configured(account: UUID(), runtime: runtime, file: file))
        let chat = MochiConversation(folder: folder, agent: runtime.personalAgent)
        chat.service = service
        await chat.prepareService()
        defer { chat.endService() }
        let active = try #require(service.active)
        let today = SportDates.key(.now)
        let original = try await runtime.planStore.calendarSchedule()
        try #require(original.plans.isEmpty && chat.isCloud && chat.messages.isEmpty)
        var calls = Set<String>()
        func ask(_ question: String, status: String, spoken: Bool = false) async throws -> MochiMessage {
            let count = chat.messages.count
            chat.send(question, spoken: spoken)
            for _ in 0..<260 {
                if !chat.busy && !chat.syncing && chat.messages.count >= count + 2 { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            try #require(chat.messages.count == count + 2 && chat.error == nil)
            let answer = try #require(chat.messages.last)
            let receipt = try #require(answer.toolTrace)
            #expect(receipt.name == "read_training_calendar" && receipt.invokedBy == "server")
            #expect(receipt.localDate == today && receipt.status == status)
            let unique = calls.insert(receipt.callId).inserted
            #expect(!receipt.callId.isEmpty && unique)
            #expect(!answer.text.isEmpty && !answer.text.contains("没有权限") && !answer.text.contains("没有直接修改"))
            let history = try await active.link.history()
            let turn = try #require(history.turns.last)
            #expect(turn.question == question && turn.toolTrace == receipt && turn.reply == answer.text)
            #expect(turn.inputKind == (spoken ? "voice_transcript" : "text"))
            #expect(chat.cards(for: answer).allSatisfy { $0.runID == turn.runId })
            return answer
        }
        do {
            let first = try await ask("我今天见什么部位呢", status: "empty", spoken: true)
            #expect(first.text.contains("腹") && chat.cards(for: first).isEmpty)
            let followUp = try await ask("你怎么没有调日历？", status: "empty")
            let cards = chat.cards(for: followUp)
            try #require(cards.count == 1 && chat.pendingCards.count == 1)
            let card = cards[0]
            try #require(card.status == .pending && card.kind == .calendarPlan)
            try #require(card.expectedCalendarRevision == original.revision)
            try #require(card.calendarPlans.map(\.localDate) == [today])
            let plan = card.calendarPlans[0]
            #expect(plan.items.contains { FreeExerciseCatalog.primaryZone(for: $0.exerciseID) == .abs })
            try #require(try await runtime.planStore.calendarSchedule() == original)
            let window = MochiChatWindow(chat: chat, voice: MochiVoice(), composing: false, startWorkout: { _ in false })
            try await IsolatedPhoneLayout.capture(window, "CalendarLAN", height: 940, waitForComposition: true)
            chat.applyCard(card)
            for _ in 0..<160 {
                if chat.cardNotice != nil || chat.error != nil { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            try #require(chat.cardNotice != nil && chat.error == nil && chat.pendingCards.isEmpty)
            let saved = try await runtime.planStore.calendarSchedule()
            try #require(saved.plans.count == 1 && saved.plans[today]?.items == plan.items)
            let scheduled = try await ask("我今天练什么部位呢", status: "training")
            #expect(scheduled.text.contains("腹") && chat.cards(for: scheduled).isEmpty)
            let rest = try await runtime.planStore.saveCalendarPlans([.restDay(localDate: today)])
            let last = try await ask("今天练什么？", status: "rest")
            #expect(last.text.contains("休息") && chat.cards(for: last).isEmpty)
            #expect(try await runtime.planStore.calendarSchedule() == rest)
            try await chat.syncCloud(clear: true)
            #expect(chat.messages.isEmpty)
        } catch {
            _ = try? await active.link.history(clear: true)
            throw error
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_MEAL_CHECK"] == "1"))
    @MainActor func mealPlanRoundTrip() async throws {
        let staged = URL.cachesDirectory.appending(path: "lymma-api-probe.json")
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let file = folder.appending(path: "test-api.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await LANConnection.importDeployment(staged: staged, destination: file)
        let runtime = PhoneWatchRuntime.live(folder: folder, issued: .now)
        let service = try #require(MochiService.configured(account: UUID(), runtime: runtime, file: file))
        let chat = MochiConversation(folder: folder, agent: runtime.personalAgent)
        chat.service = service
        await chat.prepareService()
        defer { chat.endService() }
        try #require(chat.isCloud)
        let today = AgentContextProjector.localDateString(from: .now, calendar: .current)
        for (i, prompt) in ["帮我制定一日三餐计划", "帮我定制今天的安全高蛋白早中晚餐推荐"].enumerated() {
            chat.send(prompt, spoken: i == 0)
            for _ in 0..<260 {
                if !chat.busy && !chat.syncing { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let reply = try #require(chat.messages.last)
            let cards = chat.cards(for: reply)
            try #require(cards.count == 1)
            let card = cards[0]
            #expect(card.kind == .mealPlan && card.status == .pending)
            #expect(card.mealPlans.map(\.slot) == [.breakfast, .lunch, .dinner])
            for meal in card.mealPlans {
                let candidates = try await runtime.nutritionStore.recommendRecipes(for: meal.slot, goal: nil)
                #expect(meal.localDate == today && candidates.contains { $0.id == meal.recipeID })
            }
            print("Meal probe source=\(card.sourceMode.rawValue) slots=\(card.mealPlans.count)")
            #expect(try await runtime.nutritionStore.plannedMeals().isEmpty)
            if i == 1 {
                chat.applyCard(card)
                for _ in 0..<120 {
                    if chat.cardNotice != nil || chat.error != nil { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(chat.error == nil && chat.cardNotice != nil)
                #expect(try await runtime.nutritionStore.plannedMeals().count == 3)
            }
        }
        try await chat.syncCloud(clear: true)
        #expect(chat.messages.isEmpty)
    }

    @Test func requiresPrivateIPv4AndPort() {
        for host in ["127.0.0.1", "192.168.0.1:80", "10.0.0.01", "172.32.1.2", "8.8.8.8", "mac.local"] {
            #expect(LANConnection.address(host, port: 18443) == nil)
        }
        #expect(LANConnection.address("192.168.1.3", port: 443) == nil)
        #expect(LANConnection.address("192.168.1.3", port: 18443)?.scheme == "https")
    }

    @Test func sessionDoesNotPersistConversationOrFakeACloudReply() async throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appending(path: "Agent")
        let store = LocalAgentStore(folder: folder, accountKey: "fixture", sessionOnly: true)
        let adapter = CloudAgentAdapter(accountKey: "fixture",
            journal: LocalJournal(folder: dir.appending(path: "Journal")),
            planStore: LocalPlanStore(folder: dir.appending(path: "Plans")),
            nutritionStore: LocalNutritionStore(folder: dir.appending(path: "Nutrition")),
            store: store, requiresCloud: true)
        var failed = false
        for await event in await adapter.sendTurn(scene: .nutrition, prompt: "排餐") {
            if case .degraded(_, let message, let cards) = event {
                failed = message.status == .failed && cards.isEmpty
            }
        }
        #expect(failed)
        #expect(try await store.messages().count == 1)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let item = PendingCardFeedback(cardID: UUID(), decision: .rejected, feedback: .notNeeded)
        try await store.enqueueFeedback(item)
        let reopened = LocalAgentStore(folder: folder, accountKey: "fixture", sessionOnly: true)
        #expect(try await reopened.messages().isEmpty)
        #expect(try await reopened.pendingFeedbackItems().map { $0.id } == [item.id])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LYMMA_LAN_DEVICE_CHECK"] == "1"))
    func pairedDeviceRoundTrip() async throws {
        let file = URL.cachesDirectory.appending(path: "lymma-lan-probe.json")
        defer { try? FileManager.default.removeItem(at: file) }
        let link = try await LANConnection.connect(account: UUID(), file: file)
        do {
            try await exerciseProbe(link)
        } catch {
            await link.disconnect()
            throw error
        }
        await link.disconnect()
    }

    private func exerciseProbe(_ link: LANConnection) async throws {
        let (name, url, member, client) = await (link.name, link.url, link.member, link.client)
        try #require(name.hasPrefix("qa-probe-"))
        try #require(try await link.history().turns.isEmpty)
        let health = try await link.health()
        try #require(health.ready)
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let context = try await AgentContextProjector(
            journal: LocalJournal(folder: dir.appending(path: "Journal")),
            planStore: LocalPlanStore(folder: dir.appending(path: "Plans")),
            nutritionStore: LocalNutritionStore(folder: dir.appending(path: "Nutrition"))
        ).project()
        let external = ProcessInfo.processInfo.environment["LYMMA_LAN_MODEL_CHECK"] == "1"
        for useModel in external ? [false, true] : [false] {
            if useModel { try #require(health.text) }
            let transport = URLSessionAgentTransport(baseURL: url, accountKey: member,
                tokenProvider: { await link.token() }, session: client, allowExternalModel: useModel)
            let start = ContinuousClock.now
            let result = try await transport.sendTurn(
                sessionID: nil, scene: useModel ? .general : .planCoach,
                userMessage: useModel ? "请只回复一句简短的训练鼓励，不要生成卡片。" : "帮我把本周训练排进健康日历",
                inputKind: .text, context: context, idempotencyKey: UUID().uuidString, timeoutSeconds: 4.5)
            print("LAN probe", result.sourceMode.rawValue, start.duration(to: .now))
            #expect(result.sourceMode == (useModel ? .cloudPersonalized : .localTier1))
            #expect(!result.reply.isEmpty)
            if !useModel {
                #expect(result.cards.first?.calendarPlans.count == 7)
            }
            let history = try await link.history()
            #expect(history.turns.count == (useModel ? 2 : 1))
            #expect(history.turns.contains { $0.runId == result.runID && $0.reply == result.reply })
        }
        #expect(try await link.history(clear: true).turns.isEmpty)
    }
}
#endif
