import SwiftUI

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
                        Toggle("语音提问后朗读", isOn: $chat.readAloud)
                        Button("清空对话", systemImage: "trash", role: .destructive) { clearing = true }
                    } label: {
                        Label("更多", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("mochi.more")
                }
            }
            .navigationDestination(isPresented: $settings) { MochiReminderSettings(chat: chat) }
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
            HStack(spacing: 10) {
                Button("确认应用") { chat.applyCard(card) }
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
}
