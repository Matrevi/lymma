import Foundation
import Testing
import TrainingCore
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

    @Test func workoutCommandNeverBecomesAnAgentQuestion() {
        let chat = MochiConversation()
        chat.draft = "开始训练"
        chat.send(chat.draft)
        #expect(chat.messages.isEmpty)
        #expect(!chat.busy)
        #expect(chat.draft == "开始训练")
        chat.stop()
    }

    @Test func directWorkoutCommandsOnly() {
        let session = FrontendSession()
        let chat = session.conversation
        for (text, mode) in [("开始训练", PhoneWorkoutMode.training), ("墨驰，请帮我开始跑步！", .running),
                             ("现在开始力量训练吧", .training), ("开始户外跑步。", .running)] {
            chat.draft = text
            chat.send(text, startWorkout: session.requestWorkout)
            #expect(session.pendingWorkout == mode)
            #expect(chat.messages.isEmpty && chat.draft.isEmpty)
            #expect(!session.requestWorkout(.training))
            session.pendingWorkout = nil
        }
        chat.draft = "没写完的文字"
        chat.send("帮我开始跑步", spoken: true, startWorkout: session.requestWorkout)
        #expect(session.pendingWorkout == .running)
        #expect(chat.messages.isEmpty && chat.draft == "没写完的文字")
        for text in ["怎么开始训练", "开始跑步？", "开始跑步吗", "先不要开始训练", "明早开始跑步",
                     "开始跑步前要准备什么", "我说的是“开始训练”", "开始训练和开始跑步", "帮我排训练计划",
                     "开始跑步，等等先别开始", "开始训练还是跑步", "我已经开始训练了"] {
            #expect(PhoneWorkoutMode.command(text) == nil)
        }
    }

    @Test func voiceRequiresReleaseAndFinalTranscript() {
        var recording = MochiTranscript()
        let partial = recording.update("开始训练", final: false)
        #expect(partial == nil)
        let released = recording.end()
        #expect(released == nil)
        let final = recording.update("开始训练前怎么热身", final: true)
        #expect(final == "开始训练前怎么热身")
        let duplicate = recording.update("开始训练", final: true)
        #expect(duplicate == nil)
        let secondRelease = recording.end()
        #expect(secondRelease == nil)

        var early = MochiTranscript()
        let earlyFinal = early.update(" 开始跑步。 ", final: true)
        #expect(earlyFinal == nil)
        let firstEnd = early.end()
        #expect(firstEnd == "开始跑步。")
        let repeatedEnd = early.end()
        #expect(repeatedEnd == nil)
        var cancelled = MochiTranscript()
        let intermediate = cancelled.update("开始跑步", final: false)
        #expect(intermediate == nil)
        cancelled.cancel()
        let afterCancel = cancelled.end()
        #expect(afterCancel == nil)
        let late = cancelled.update("开始跑步", final: true)
        #expect(late == nil)
        var empty = MochiTranscript()
        let initial = empty.update("开始训练", final: false)
        #expect(initial == nil)
        let noFinal = empty.end()
        #expect(noFinal == nil)
        let blank = empty.update("  ", final: true)
        #expect(blank == nil)
    }

    @Test func repliesKeepSourceWithoutReadingLabels() throws {
        let legacy = MochiMessage(kind: .answer, text: "规则回复 · 今天练背")
        let data = try JSONEncoder().encode(legacy)
        let restored = try JSONDecoder().decode(MochiMessage.self, from: data)
        #expect(restored.displayText == "今天练背" && restored.text == legacy.text)
        #expect(MochiMessage(kind: .spoken, text: legacy.text).displayText == legacy.text)
        let quoted = MochiMessage(kind: .answer, text: "你说的是“规则回复 · 继续”吗？")
        #expect(quoted.displayText == quoted.text)
        let chat = MochiConversation()
        let id = UUID()
        let turn = LANConnection.History.Turn(runId: id.uuidString, messageID: id, at: .now, inputKind: "text",
                                              question: legacy.text, reply: "今天练背", sourceMode: .localTier1)
        let history = LANConnection.History(revision: 1, turns: [turn])
        chat.mergeCloudHistory(history)
        chat.mergeCloudHistory(history)
        #expect(chat.messages.first?.displayText == legacy.text)
        #expect(chat.messages.last?.text == turn.reply && chat.messages.last?.displayText == turn.reply)
        #expect(chat.messages.last?.sourceMode == .localTier1)
    }

    @Test func muscleAnalysisOrdersEligibleZones() {
        let order: [AvatarMuscleZone] = [.chest, .shoulders, .back, .legs, .abs, .arms]
        let counts = Dictionary(uniqueKeysWithValues: zip(order.map(\.rawValue), [9, 6, 4, 10, 2, 5]))
        let weak = CloudAgentAdapter.weakZones(counts: counts, excluding: [], legacy: [])
        #expect(weak == [.abs, .back, .arms])
        let excluded = CloudAgentAdapter.weakZones(counts: counts, excluding: [AvatarMuscleZone.abs.rawValue], legacy: [])
        #expect(excluded == [.back, .arms])
        #expect(CloudAgentAdapter.weakZones(counts: counts.mapValues { _ in 3 }, excluding: [], legacy: []) == [.chest, .shoulders, .back])
        #expect(CloudAgentAdapter.weakZones(counts: [:], excluding: [], legacy: []).isEmpty)
        #expect(CloudAgentAdapter.weakZones(counts: nil, excluding: [], legacy: [AvatarMuscleZone.abs.rawValue]) == [.abs])
        #expect(!CloudAgentAdapter.isAnalysisOnly("日历卡住了，请帮我安排本周训练"))
        #expect(!CloudAgentAdapter.isAnalysisOnly("哪块蛋糕适合作为加餐？"))
    }

    @Test func quickAnalysisDoesNotSchedulePlansOrMeals() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let adapter = CloudAgentAdapter(
            accountKey: "qa-analysis",
            journal: LocalJournal(folder: folder.appending(path: "Journal")),
            planStore: LocalPlanStore(folder: folder.appending(path: "Plans")),
            nutritionStore: LocalNutritionStore(folder: folder.appending(path: "Nutrition")),
            bodyMetricsStore: LocalBodyMetricsStore(folder: folder.appending(path: "BodyMetrics")),
            store: LocalAgentStore(folder: folder.appending(path: "Agent"), accountKey: "qa-analysis"),
            transport: OfflineAgentTransport()
        )
        let chat = MochiConversation(folder: folder, agent: adapter)
        func ask(_ question: String) async throws -> MochiMessage {
            chat.askMochi(question)
            for _ in 0..<200 {
                if !chat.busy { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(!chat.busy)
            return try #require(chat.messages.last)
        }
        let weak = try await ask(MochiConversation.weakMusclePrompt)
        #expect(weak.sourceMode == .localTier1 && weak.displayText == weak.text)
        #expect(weak.text.contains("腹部") && weak.text.contains("2 组") && weak.text.contains("卷腹"))
        #expect(weak.text.contains("背部") && weak.text.contains("手臂"))
        #expect(!weak.text.contains("参考") && !weak.text.contains("规则回复"))
        let plateau = try await ask(MochiConversation.plateauPrompt)
        #expect(plateau.text.contains("可能进入减脂平台期") && !plateau.text.contains("草案"))
        for prompt in ["薄弱肌群怎么安排训练计划？", "看看我的补强计划合理吗？", "薄弱肌群只要建议，不要安排训练",
                       "平台期怎么排餐？", "平台期不用定制健康餐", "分析平台期，帮我看看饮食计划"] {
            _ = try await ask(prompt)
        }
        #expect(chat.pendingCards.isEmpty)
        let proposal = try await ask("先看看哪些肌群薄弱，再帮我安排一周补强计划")
        #expect(chat.cards(for: proposal).map(\.kind) == [.planDiff])
        let meal = try await ask("帮我分析减脂平台期，并给我定制今天的健康餐")
        #expect(chat.cards(for: meal).map(\.kind) == [.mealPlan])
    }

    @Test func syncedVoiceAnswerPreservesUnreadPreviewAndIdentity() throws {
        let chat = MochiConversation()
        let prompt = "在家只有一对哑铃"
        chat.draft = "保留这句"
        chat.send(prompt, spoken: true)
        #expect(chat.replyStatus == "墨驰正在回复…")
        let id = try #require(chat.messages.last?.id)
        chat.stop()
        #expect(chat.replyStatus?.contains("重试") == true)
        func turn(_ id: UUID, _ reply: String) -> LANConnection.History.Turn {
            .init(runId: id.uuidString, messageID: id, at: .now, inputKind: "voice_transcript",
                  question: prompt, reply: reply, sourceMode: .cloudPersonalized)
        }
        let old = turn(UUID(), "上一次的回答")
        let first = turn(id, "今天打算练多久？")
        let snapshot = LANConnection.History(revision: 2, turns: [old, first])
        chat.mergeCloudHistory(snapshot)
        let answer = try #require(chat.unread.first)
        #expect(chat.unread.count == 1 && answer.text == first.reply)
        #expect(chat.failedID == nil && chat.replyStatus == nil && chat.messages.suffix(2).first?.kind == .spoken)
        chat.mergeCloudHistory(snapshot, afterQuestion: id)
        #expect(chat.unread.map(\.id) == [answer.id])
        chat.mergeCloudHistory(.init(revision: 1, turns: [old]), afterQuestion: id)
        #expect(chat.messages.last?.id == answer.id && chat.draft == "保留这句")
        chat.markRead([answer.id])
        chat.mergeCloudHistory(snapshot)
        #expect(chat.unread.isEmpty && chat.messages.last?.id == answer.id)
        chat.mergeCloudHistory(.init(revision: 3, turns: []), clear: true)
        #expect(chat.messages.isEmpty)
    }

    @Test func spokenAndTypedTurnsShareContext() {
        let messages = [MochiMessage(kind: .spoken, text: "一对哑铃"), MochiMessage(kind: .typed, text: "二十分钟")]
        #expect(MochiReplies.local(messages).contains("哑铃"))
    }
}
