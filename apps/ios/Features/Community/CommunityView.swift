import SwiftUI

struct CommunityView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State var scope: CommunityScope = .recommended
    @State private var composing: ComposeStart?
    @State private var chatting = false
    @State private var showingMine = false
    @State private var joinedOnly = false
    @Environment(\.colorScheme) private var colors

    var body: some View {
        VStack(spacing: 0) {
            feedControls
            if scope == .circles {
                CircleDirectory(joinedOnly: $joinedOnly)
            } else {
                CommunityFeedView(scope: scope == .following ? .following : .recommended,
                                  composing: $composing,
                                  showRecommendations: scope == .following ? { scope = .recommended } : nil)
            }
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            if scope != .circles { NewPostButton(composing: $composing) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(isPresented: $chatting) { CommunityChatEntry() }
        .navigationDestination(isPresented: $showingMine) {
            MyPostsView().toolbar(.visible, for: .navigationBar)
        }
        .onChange(of: session.preferences.community) {
            scope = session.preferences.community
        }
        .navigationDestination(for: TrainingCircle.self) { circle in
            CircleDetail(circle: circle)
                .toolbar(.visible, for: .navigationBar)
        }
        .navigationDestination(for: String.self) { id in
            // 取消关注或收藏后仍可读完详情，返回时再看到筛选结果。
            if let post = session.posts.first(where: { $0.id == id }) {
                CommunityDetail(post: post)
                    .toolbar(.visible, for: .navigationBar)
            }
        }
    }

    private var feedControls: some View {
        HStack(spacing: 12) {
            Picker("内容范围", selection: $scope) {
                ForEach(CommunityScope.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .adaptiveSegments(size)
            .controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .leading)

            if scope == .circles {
                Button { joinedOnly.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: joinedOnly ? "person.2.fill" : "person.2")
                        if size < .xxLarge { Text("已加入").font(.subheadline.weight(.medium)) }
                    }
                    .frame(width: 100, height: 44)
                    .contentShape(Capsule())
                }
                .accessibilityIdentifier("joinedOnly")
                .accessibilityLabel("只看已加入的圈子")
                .accessibilityAddTraits(joinedOnly ? .isSelected : [])
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .actionSurface(tint: joinedOnly ? Palette.sun : nil, interactive: true)
                .foregroundStyle(joinedOnly ? Palette.ink : (colors == .dark ? Palette.sun : Palette.amber))
            } else {
                ChatEntryButton(chatting: $chatting) { showingMine = true }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8).padding(.bottom, 12)
    }
}

/// 右上角的操作：可选的「我的帖子」入口加上聊天入口。
struct ChatEntryButton: View {
    @Binding var chatting: Bool
    var openMine: (() -> Void)?
    @Environment(CommunityChatStore.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            if let openMine {
                Button(action: openMine) {
                    Image(systemName: "square.grid.2x2")
                        .font(.title3)
                        .frame(width: 48, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("我的帖子")
                .accessibilityIdentifier("myPosts")
            }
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
    @Environment(PhoneAccount.self) private var account
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var position = ScrollPosition(edge: .top)
    @State private var readingOffset: CGFloat = 0

    var body: some View {
        ScrollView {
            Group {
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
        .scrollPosition($position)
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
        NavigationLink(value: post.id) {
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
