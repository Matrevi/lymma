import SwiftUI

struct CommunityView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @Binding var scope: CommunityScope
    @State private var composing: ComposeStart?
    @State private var chatting = false
    @State private var showingGuidance = false
    @Binding var joinedOnly: Bool
    @Environment(\.colorScheme) private var colors
    @Environment(\.phoneRuntime) private var runtime

    var body: some View {
        VStack(spacing: 0) {
            feedControls
            #if DEBUG
            if FileManager.default.fileExists(atPath: URL.cachesDirectory.appending(path: "lymma-native-qa.json").path) {
                ShowcaseEntry()
            }
            #endif
            if scope == .circles {
                CircleDirectory(joinedOnly: $joinedOnly)
            } else {
                CommunityFeedView(scope: scope == .following ? .following : .recommended,
                                  composing: $composing,
                                  showRecommendations: scope == .following ? { scope = .recommended } : nil,
                                  onOpenGuidance: { showingGuidance = true })
            }
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            if scope != .circles { NewPostButton(composing: $composing) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $chatting) { CommunityChatEntry() }
        .sheet(isPresented: $showingGuidance) {
            CommunityGuidanceSheet(runtime: runtime)
        }
        .onChange(of: session.preferences.community) {
            scope = session.preferences.community
        }
    }

    private var feedControls: some View {
        HStack(spacing: 8) {
            Picker("内容范围", selection: $scope) {
                ForEach(CommunityScope.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .adaptiveSegments(size)
            .controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .reservesHorizontalDrag()

            if scope == .circles {
                Button { joinedOnly.toggle() } label: {
                    Image(systemName: joinedOnly ? "person.2.fill" : "person.2")
                        .frame(width: 52, height: 44)
                        .contentShape(Capsule())
                }
                .accessibilityIdentifier("joinedOnly")
                .accessibilityLabel("只看已加入的圈子")
                .accessibilityAddTraits(joinedOnly ? .isSelected : [])
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .actionSurface(tint: joinedOnly ? Palette.sun : nil, interactive: true)
                .foregroundStyle(joinedOnly ? Palette.ink : (colors == .dark ? Palette.sun : Palette.amber))
            } else {
                ChatEntryButton(chatting: $chatting)
            }
            NavigationLink(value: PhoneRoute.profile) {
                ProfileAvatar(size: 40)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("个人中心")
            .accessibilityIdentifier("socialProfile")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8).padding(.bottom, 12)
    }
}

/// 动态列表和圈子详情共享聊天入口。
struct ChatEntryButton: View {
    @Binding var chatting: Bool
    @Environment(CommunityChatStore.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            Button { chatting = true } label: {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.title3)
                    .frame(width: 52, height: 44).contentShape(Rectangle())
                    .overlay(alignment: .topTrailing) {
                        if store.hasStrangerAlert { RedDot().offset(x: -6, y: 6) }
                    }
            }
            .accessibilityLabel("聊天")
            .accessibilityIdentifier("communityChat")
            .accessibilityValue(store.hasStrangerAlert ? "有陌生人发来新消息" : "")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .actionSurface()
    }
}

/// 右下角的黄色大加号，用来撰写动态。
struct NewPostButton: View {
    @Binding var composing: ComposeStart?

    var body: some View {
        Button { composing = .new } label: {
            Image(systemName: "plus")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 64, height: 64)
                .background(Palette.sun, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("撰写动态")
        .accessibilityIdentifier("newPost")
        .padding(.trailing, 20).padding(.bottom, 16)
    }
}

struct CommunityFeedView: View {
    let scope: CommunityFeed
    @Binding var composing: ComposeStart?
    var showRecommendations: (() -> Void)?
    var onOpenGuidance: (() -> Void)? = nil
    @Environment(PhoneAccount.self) private var account
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var position = ScrollPosition(edge: .top)
    @State private var readingOffset: CGFloat = 0
    @Environment(\.tabPreviewY) private var previewY

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let onOpenGuidance {
                    Button(action: onOpenGuidance) {
                        HStack(spacing: 10) {
                            Image(systemName: "lightbulb.max.fill")
                                .foregroundStyle(Palette.honey)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("社区动作指导与求助").font(.subheadline.bold()).foregroundStyle(.primary)
                                Text("查看深蹲、弯举、划船等动作精讲，或发帖求姿势建议").font(.caption).foregroundStyle(Palette.muted)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Palette.muted)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Palette.group, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("communityGuidance")
                }
                let visible = session.posts(in: scope)
                if visible.isEmpty {
                    ContentUnavailableView {
                        Label("暂无动态", systemImage: "text.bubble")
                    } actions: {
                        if let showRecommendations {
                            Button("去看推荐", action: showRecommendations)
                        }
                    }
                    .padding(.top, 56)
                } else {
                    CommunityGrid(singleColumn: session.preferences.singleColumn || size >= .xxLarge) {
                        ForEach(visible) { post in
                            CommunityCard(post: post)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 96)
        }
        .scrollPosition(previewY.map { .constant(ScrollPosition(y: $0)) } ?? $position)
        // 详情会收起底栏。只记录停下时的阅读位置，避免把转场引起的滚动当成手势。
        .onScrollPhaseChange { _, phase, context in
            if phase == .idle { readingOffset = max(0, context.geometry.visibleRect.minY) }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.bottom } action: { previous, current in
            if current > previous { position.scrollTo(y: readingOffset) }
        }
        .onChange(of: scope) { showFirstPost() }
        .sheet(item: $composing) { start in
            CommunityComposer(author: account.author(nickname: session.nickname), scope: scope,
                              start: start, draft: session.communityDraft ?? PostDraft()) { post in
                session.posts.insert(post, at: 0)
                showFirstPost()
            }
        }
    }

    private func showFirstPost() {
        readingOffset = 0
        position.scrollTo(edge: .top)
    }
}

struct CommunityCard: View {
    let post: CommunityPost
    @Environment(\.dynamicTypeSize) private var size

    @ScaledMetric(relativeTo: .subheadline) private var reactionSpace = 66.0

    var body: some View {
        NavigationLink(value: PhoneRoute.post(post.id)) {
            VStack(alignment: .leading, spacing: 0) {
                PostMedia(post: post)
                Text(post.headline)
                    .font(.callout.weight(.semibold))
                    .lineLimit(post.cover == nil ? 6 : (size >= .xxLarge ? 4 : 2))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.top, post.cover == nil ? 16 : 10)
                HStack(spacing: 6) {
                    PostAvatar(author: post.author)
                    Text(post.author.name).font(.subheadline).foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                .padding(.leading, 10)
                .padding(.trailing, reactionSpace)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("post." + post.id)
        .accessibilityLabel("\(post.author.name)，\(post.headline)")
        .overlay(alignment: .bottomTrailing) {
            PostLike(post: post)
                .font(.subheadline)
                .padding(.trailing, 6)
        }
        .background(Palette.group)
        .clipShape(.rect(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            // 私密帖只会出现在「我的帖子」里，用锁标出来。
            if post.visibility == .privateOnly {
                Image(systemName: "lock.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(.black.opacity(0.55), in: Circle())
                    .padding(8)
                    .accessibilityLabel("私密")
            }
        }
    }
}

struct PostLike: View {
    @Environment(FrontendSession.self) private var session
    @State private var burst = 0
    let post: CommunityPost
    var showCount = true

    var body: some View {
        Button {
            post.liked.toggle()
            if post.liked { burst += 1 }
            if session.preferences.haptics && post.liked {
                UISelectionFeedbackGenerator().selectionChanged()
            }
        } label: {
            HStack(spacing: 4) {
                SelectionMark(kind: .heart, selected: post.liked, trigger: burst)
                if showCount { Text("\(post.likes)").monospacedDigit().rollingNumber(post.likes) }
            }
            .frame(minWidth: 48, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("like." + post.id)
        .accessibilityLabel(post.liked ? "取消点赞" : "点赞")
        .accessibilityValue("\(post.likes) 个赞")
        .accessibilityAddTraits(post.liked ? .isSelected : [])
    }
}

/// 社区训练技术指导知识卡与动作求助发帖页（对接 `runtime.communityService`）。
private struct CommunityGuidanceSheet: View {
    let runtime: PhoneWatchRuntime?
    @Environment(PhoneAccount.self) private var account
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var cards: [CommunityKnowledgeCardRecord] = []
    @State private var exerciseName = "徒手深蹲"
    @State private var questionText = ""
    @State private var submitting = false
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            List {
                Section("发布动作姿势求助") {
                    TextField("动作名称（如 徒手深蹲 / 哑铃弯举）", text: $exerciseName)
                    TextField("描述你的困惑或动作体感…", text: $questionText, axis: .vertical)
                        .lineLimit(2...5)
                    Button {
                        submitAdviceRequest()
                    } label: {
                        if submitting {
                            ProgressView()
                        } else {
                            Label("发布求助到力量圈", systemImage: "paperplane.fill")
                        }
                    }
                    .disabled(submitting || exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || questionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let notice {
                        Text(notice).font(.footnote).foregroundStyle(Palette.success)
                    }
                }

                Section("精选动作技术指导卡") {
                    ForEach(cards) { card in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(card.title).font(.headline)
                                Spacer(minLength: 4)
                                Text(card.muscles.joined(separator: "·"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Palette.muted)
                            }
                            Text(card.summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(card.creator)
                                .font(.caption)
                                .foregroundStyle(Palette.muted)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("社区建议指导")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                if let runtime, let loaded = try? await runtime.communityService.listKnowledgeCards(category: nil) {
                    cards = loaded
                } else {
                    cards = [
                        CommunityKnowledgeCardRecord(
                            id: "offline_squat",
                            category: "训练技术",
                            muscles: ["腿", "核心"],
                            title: "徒手深蹲：膝盖顺脚尖与下蹲深度要点",
                            creator: "Lymma 精选动作指导",
                            url: nil,
                            summary: "双脚略宽于肩，下蹲时膝盖顺脚尖方向打开防内扣，大腿接近平行地面后匀速站起。"
                        ),
                        CommunityKnowledgeCardRecord(
                            id: "offline_curl",
                            category: "训练技术",
                            muscles: ["臂"],
                            title: "哑铃二头弯举：固定大臂与控制离心",
                            creator: "Lymma 精选动作指导",
                            url: nil,
                            summary: "大臂贴身不前甩，顶峰掌心微旋外挤压，下放控制 2 秒避免借力。"
                        )
                    ]
                }
            }
        }
    }

    private func submitAdviceRequest() {
        let ex = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = questionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ex.isEmpty, !q.isEmpty else { return }
        submitting = true
        let author = account.author(nickname: session.nickname)
        let authorID = account.session?.accountID.uuidString ?? "local-user"
        Task {
            if let runtime {
                _ = try? await runtime.communityService.publishAdviceRequest(
                    exerciseName: ex,
                    question: q,
                    mediaIDs: [],
                    circleID: .strength,
                    authorID: authorID,
                    authorName: author.name
                )
            }
            await MainActor.run {
                let localPost = CommunityPost(
                    id: "advice-" + UUID().uuidString,
                    author: author,
                    title: "【动作求助】\(ex)",
                    text: q,
                    cover: nil,
                    feed: .recommended,
                    alsoIn: .strength,
                    visibility: .everyone
                )
                session.posts.insert(localPost, at: 0)
                questionText = ""
                submitting = false
                notice = "已发布动作求助帖，可回到广场查看大家的建议"
            }
        }
    }
}
