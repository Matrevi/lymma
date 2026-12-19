import SwiftUI
import TrainingCore

struct MochiChatWindow: View {
    @Bindable var chat: MochiConversation
    let voice: MochiVoice
    let composing: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @FocusState private var keyboard: Bool
    @State private var detent: PresentationDetent
    @State private var clearing = false
    @State private var settings = false
    @State private var showingMemory = false
    @State private var visible = [UUID]()
    @State private var atBottom = true
    @State private var ready = false

    init(chat: MochiConversation, voice: MochiVoice, composing: Bool) {
        self.chat = chat
        self.voice = voice
        self.composing = composing
        _detent = State(initialValue: composing ? .large : .medium)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                thread
                if !chat.busy && chat.failedID == nil {
                    quickActionsBar
                }
                composer
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("墨驰")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("mochi.close")
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("每日留言", systemImage: "bell") {
                            keyboard = false
                            detent = .large
                            settings = true
                        }
                        if chat.supportsMemoryManagement {
                            Button("墨驰记忆", systemImage: "brain.head.profile") {
                                keyboard = false
                                detent = .large
                                showingMemory = true
                            }
                            .accessibilityIdentifier("mochi.memory")
                        }
                        Toggle("语音提问后朗读", isOn: $chat.readAloud)
                        Button("清空对话", systemImage: "trash", role: .destructive) { clearing = true }
                    } label: {
                        Label("更多", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("mochi.more")
                }
            }
            .navigationDestination(isPresented: $settings) { MochiReminderSettings(chat: chat) }
            .navigationDestination(isPresented: $showingMemory) { MochiMemoryView(chat: chat) }
            .confirmationDialog("清空本机对话和草稿？", isPresented: $clearing, titleVisibility: .visible) {
                Button("清空对话", role: .destructive) {
                    voice.reset()
                    chat.clear()
                }
                Button("取消", role: .cancel) {}
            } message: { Text("每日留言设置将保留。") }
            .alert("对话", isPresented: Binding(get: { chat.error != nil }, set: { if !$0 { chat.error = nil } })) {
                Button("好") { chat.error = nil }
            } message: { Text(chat.error ?? "") }
        }
        .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onAppear {
            if type.isAccessibilitySize { detent = .large }
            if composing { keyboard = true }
        }
        .onChange(of: keyboard) { if keyboard { detent = .large } }
        .onChange(of: phase) { if phase == .active { readVisible() } }
        .onChange(of: settings) {
            if settings { voice.reset() }
            else { readVisible() }
        }
    }

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(chat.messages) { message in
                        bubble(message).id(message.id)
                    }
                    if let notice = chat.cardNotice {
                        Label(notice, systemImage: "checkmark.circle.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Palette.success)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(chat.pendingCards) { card in
                        decisionCardView(card)
                    }
                    if chat.busy {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(chat.statusPhase ?? "墨驰正在回复…").foregroundStyle(Palette.muted)
                            Spacer()
                            Button("停止") { chat.stop() }.frame(minHeight: 44)
                        }.font(.callout)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .scrollTargetLayout()
                .padding(.horizontal, 18).padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.2) { ids in
                visible = ids
                readVisible()
            }
            .onScrollGeometryChange(for: Bool.self) {
                $0.visibleRect.maxY >= $0.contentSize.height - 44
            } action: { _, value in atBottom = value }
            .onAppear {
                guard !ready else { return }
                if !composing, let id = chat.unread.first?.id ?? chat.readingPosition {
                    proxy.scrollTo(id, anchor: .top)
                } else { proxy.scrollTo("end", anchor: .bottom) }
                ready = true
            }
            .onChange(of: chat.messages.last?.id) {
                if atBottom || chat.messages.last?.mine == true { jump(proxy) }
            }
            .onChange(of: keyboard) { if keyboard && atBottom { jump(proxy) } }
            .overlay(alignment: .bottom) {
                if !atBottom && !chat.unread.isEmpty {
                    Button { jump(proxy) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down")
                            Text("\(chat.unread.count)").rollingNumber(chat.unread.count)
                            Text("条新消息")
                        }
                        .font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 44)
                        .actionSurface(tint: Palette.sun).foregroundStyle(Palette.ink)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 6)
                    .transition(reduced ? .identity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduced ? nil : .snappy(duration: 0.24), value: !atBottom && !chat.unread.isEmpty)
            .onDisappear { chat.readingPosition = atBottom ? nil : visible.first }
        }
    }

    private func readVisible() {
        guard ready, phase == .active, !settings else { return }
        chat.markRead(visible)
    }

    private func jump(_ proxy: ScrollViewProxy) {
        withAnimation(reduced ? nil : .smooth(duration: 0.24)) { proxy.scrollTo("end", anchor: .bottom) }
    }

    @ViewBuilder private func bubble(_ item: MochiMessage) -> some View {
        VStack(spacing: 5) {
            if item.kind == .daily || item.id == chat.messages.first?.id {
                Text(item.date.formatted(.dateTime.month().day().hour().minute()))
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            HStack(alignment: .bottom, spacing: 6) {
                if item.mine { Spacer(minLength: 24) }
                Text(item.text)
                    .textSelection(.enabled)
                    .foregroundStyle(item.mine ? Palette.ink : .primary)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(item.mine ? Palette.sun.opacity(0.94) : Color(uiColor: .secondarySystemBackground),
                                in: .rect(cornerRadius: 19))
                    .accessibilityLabel((item.mine ? (item.kind == .spoken ? "我，语音转写，" : "我，") : "墨驰，") + item.text)
                if !item.mine {
                    Button {
                        if voice.reading == item.id { voice.reset() }
                        else { voice.speak(item.text, messageID: item.id) }
                    } label: {
                        Image(systemName: voice.reading == item.id ? "stop.fill" : "speaker.wave.2")
                            .font(.callout).foregroundStyle(Palette.muted).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(voice.reading == item.id ? "停止朗读" : "朗读")
                    Spacer(minLength: 0)
                }
            }
            if chat.failedID == item.id {
                HStack {
                    Spacer()
                    Button("重试") { chat.respond() }
                    Button("编辑") { chat.removePending(edit: true); keyboard = true }
                    Button("删除", role: .destructive) { chat.removePending(edit: false) }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var quickActionsBar: some View {
        let presets: [(title: String, icon: String, prompt: String, id: String)] = [
            ("按星期排日历", "calendar", "帮我按周一胸肩、周三背臂、周五腿部排进健康日历", "mochi.quick.calendar"),
            ("定制三餐推荐", "fork.knife", "帮我定制今天的安全高蛋白早中晚餐推荐", "mochi.quick.meal"),
            ("分析平台期", "waveform.path.ecg", "帮我分析最近的减脂趋势，有没有进入平台期？", "mochi.quick.plateau"),
            ("查薄弱肌群", "figure.strengthtraining.traditional", "帮我看看最近哪些肌群比较薄弱，怎么补强？", "mochi.quick.muscles")
        ]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(presets, id: \.id) { item in
                    Button {
                        keyboard = false
                        chat.send(item.prompt)
                    } label: {
                        Label(item.title, systemImage: item.icon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(item.id)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("发给墨驰", text: $chat.draft, axis: .vertical)
                .lineLimit(1...5).focused($keyboard)
                .padding(.vertical, 11).padding(.horizontal, 15)
                .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 23))
                .accessibilityIdentifier("mochi.input")
            Button { chat.send(chat.draft) } label: {
                Image(systemName: "arrow.up").font(.title3.bold())
                    .foregroundStyle(chat.draft.isEmpty ? Palette.muted : Palette.ink)
                    .frame(width: 46, height: 46)
                    .actionSurface(in: Circle(), tint: Palette.sun, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.busy || chat.failedID != nil)
            .accessibilityLabel("发送")
            .accessibilityIdentifier("mochi.send")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func decisionCardView(_ card: AgentDecisionCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Palette.honey)
                Text(card.title).font(.headline)
                Spacer(minLength: 4)
                Text(card.sourceMode == .cloudPersonalized ? "云端墨驰" : "本机建议")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Palette.muted.opacity(0.14), in: Capsule())
            }
            Text(card.rationale)
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if card.kind == .calendarPlan && !card.calendarPlans.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(card.calendarPlans.prefix(4).enumerated()), id: \.offset) { _, day in
                        HStack(spacing: 8) {
                            Text(Self.shortCalendarDate(day.localDate))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Palette.muted)
                                .frame(minWidth: 48, alignment: .leading)
                            Text(day.isRestDay ? "休息日" : (day.title.isEmpty ? "定制训练" : day.title))
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if !day.isRestDay && !day.items.isEmpty {
                                Text("\(day.items.count) 动作")
                                    .font(.caption)
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    if card.calendarPlans.count > 4 {
                        Text("等共 \(card.calendarPlans.count) 天日程")
                            .font(.caption)
                            .foregroundStyle(Palette.muted)
                    }
                }
                .padding(10)
                .background(Color(uiColor: .tertiarySystemBackground), in: .rect(cornerRadius: 12))
            }
            if (card.kind == .mealPlan || card.kind == .mealSwap) {
                let meals = card.mealPlans.isEmpty ? (card.mealSwap.map { [$0] } ?? []) : card.mealPlans
                if !meals.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(meals.prefix(4).enumerated()), id: \.offset) { _, meal in
                            let recipe = RecipeSeedCatalog.recipe(for: meal.recipeID)
                            let uiSlot = MealSlot(coreSlot: meal.slot)
                            HStack(spacing: 8) {
                                Text("\(Self.shortCalendarDate(meal.localDate)) \(uiSlot.label)")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.muted)
                                    .frame(minWidth: 74, alignment: .leading)
                                Text(recipe?.nameZH ?? meal.recipeID)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if let recipe {
                                    Text("\(Int((recipe.macros.kcal * meal.servings).rounded())) 大卡")
                                        .font(.caption)
                                        .foregroundStyle(Palette.muted)
                                }
                            }
                        }
                        if meals.count > 4 {
                            Text("等共 \(meals.count) 餐安排")
                                .font(.caption)
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(10)
                    .background(Color(uiColor: .tertiarySystemBackground), in: .rect(cornerRadius: 12))
                }
            }
            if !card.operations.isEmpty && card.kind != .calendarPlan && card.kind != .mealPlan && card.kind != .mealSwap {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(card.operations.prefix(4).enumerated()), id: \.offset) { _, op in
                        HStack(spacing: 8) {
                            Text(Self.operationBadge(op))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Palette.sun.opacity(0.8), in: Capsule())
                            Text(Self.operationSummary(op))
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                        }
                    }
                    if card.operations.count > 4 {
                        Text("等共 \(card.operations.count) 项调整")
                            .font(.caption)
                            .foregroundStyle(Palette.muted)
                    }
                }
                .padding(10)
                .background(Color(uiColor: .tertiarySystemBackground), in: .rect(cornerRadius: 12))
            }
            HStack(spacing: 10) {
                Button(card.actionLabel.isEmpty ? "确认应用" : card.actionLabel) { chat.applyCard(card) }
                    .buttonStyle(PrimaryAction())
                    .accessibilityIdentifier("mochi.card.apply.\(card.id.uuidString)")
                Button("暂不需要") { chat.dismissCard(card) }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mochi.card.dismiss.\(card.id.uuidString)")
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 18))
    }

    private static func shortCalendarDate(_ localDate: String) -> String {
        let parts = localDate.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return localDate }
        return "\(m)月\(d)日"
    }

    private static func operationBadge(_ op: PlanOperation) -> String {
        switch op {
        case .add: "新增"
        case .remove: "移除"
        case .reorder: "排序"
        case .updateTarget: "调整"
        case .setRestDay: "休息"
        }
    }

    private static func operationSummary(_ op: PlanOperation) -> String {
        switch op {
        case .add(_, let item):
            return "\(ExerciseDisplayName.label(for: item.exerciseID)) · \(item.targetSets)×\(item.targetRepsMax)"
        case .remove(_, let eid):
            return ExerciseDisplayName.label(for: eid)
        case .reorder(_, let order):
            return "调整 \(order.count) 个动作顺序"
        case .updateTarget(_, let eid, let sets, _, let repsMax, _):
            let name = ExerciseDisplayName.label(for: eid)
            if let sets, let repsMax { return "\(name) · \(sets)×\(repsMax)" }
            return name
        case .setRestDay(let weekday, let isRest):
            return "周\(weekday.rawValue) \(isRest ? "设为休息日" : "恢复训练")"
        }
    }
}

/// 透明化云端/本地记忆管理页（对接 `PhonePersonalAgent.memorySnapshot / deleteMemoryEntry / clearCloudMemory`）。
struct MochiMemoryView: View {
    let chat: MochiConversation
    @State private var snapshot: AgentMemorySnapshot?
    @State private var loading = true
    @State private var confirmingClear = false

    var body: some View {
        List {
            if loading {
                HStack {
                    ProgressView()
                    Text("正在读取墨驰记忆…").foregroundStyle(Palette.muted)
                }
            } else if let snapshot {
                Section {
                    if snapshot.profileSummary.isEmpty {
                        Text("暂无脱敏画像记录").foregroundStyle(Palette.muted)
                    } else {
                        ForEach(snapshot.profileSummary.keys.sorted(), id: \.self) { key in
                            LabeledContent(Self.profileFieldLabel(key), value: snapshot.profileSummary[key] ?? "")
                        }
                    }
                } header: {
                    Text("脱敏训练画像")
                } footer: {
                    Text("仅保存脱敏后的目标、器械与训练习惯，不包含心率、体重、体脂或原始影像。")
                }

                Section("习得偏好规则（\(snapshot.learnedRules.count)）") {
                    if snapshot.learnedRules.isEmpty {
                        Text("暂无习得规则").foregroundStyle(Palette.muted)
                    } else {
                        ForEach(snapshot.learnedRules) { rule in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(rule.ruleText).font(.subheadline)
                                Text(rule.state == "active" ? "已生效" : "观察中（\(rule.seenCount) 次）")
                                    .font(.caption).foregroundStyle(Palette.muted)
                            }
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    Task {
                                        if await chat.deleteMemoryEntry(targetType: "rule", targetID: rule.id) {
                                            await reload()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Section("历史对话摘要（\(snapshot.summaries.count)）") {
                    if snapshot.summaries.isEmpty {
                        Text("暂无对话摘要").foregroundStyle(Palette.muted)
                    } else {
                        ForEach(snapshot.summaries) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.summaryText).font(.subheadline)
                                Text(item.localDate).font(.caption).foregroundStyle(Palette.muted)
                            }
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    Task {
                                        if await chat.deleteMemoryEntry(targetType: "summary", targetID: item.id) {
                                            await reload()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if !snapshot.trackingItems.isEmpty {
                    Section("跨天跟踪事项") {
                        ForEach(snapshot.trackingItems) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.content).font(.subheadline)
                                if let due = item.dueAt {
                                    Text(due).font(.caption).foregroundStyle(Palette.muted)
                                }
                            }
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    Task {
                                        if await chat.deleteMemoryEntry(targetType: "tracking", targetID: item.id) {
                                            await reload()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button("清空全部云端记忆", role: .destructive) {
                        confirmingClear = true
                    }
                    .accessibilityIdentifier("mochi.memory.clearAll")
                }
            } else {
                ContentUnavailableView(
                    "暂未连接云端记忆",
                    systemImage: "icloud.slash",
                    description: Text("离线模式下仅保留本机对话记录，联网后可查看和管理云端记忆。")
                )
            }
        }
        .navigationTitle("墨驰记忆")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .confirmationDialog("清空墨驰的全部云端记忆？", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("确认清空", role: .destructive) {
                Task {
                    if await chat.clearCloudMemory() {
                        await reload()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除脱敏画像、历史摘要、跟踪事项与习得规则，不影响本机训练与饮食记录。")
        }
    }

    private func reload() async {
        loading = true
        snapshot = await chat.loadMemorySnapshot()
        loading = false
    }

    private static func profileFieldLabel(_ key: String) -> String {
        switch key {
        case "goal": "训练目标"
        case "daysPerWeek": "每周天数"
        case "experience": "训练经验"
        case "equipmentEnvironment": "器械环境"
        default: key
        }
    }
}
