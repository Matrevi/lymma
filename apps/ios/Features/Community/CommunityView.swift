import SwiftUI

struct CommunityView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State var scope: CommunityScope = .community
    @State private var composing = false
    @State private var bookmarksOnly = false
    @State private var position = ScrollPosition(edge: .top)
    @State private var readingOffset: CGFloat = 0

    private var posts: [CommunityPost] {
        session.posts.filter { $0.scope == scope && (!bookmarksOnly || $0.bookmarked) }
    }

    var body: some View {
        VStack(spacing: 0) {
            feedControls
            feed
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: String.self) { id in
            // 详情中取消收藏后仍可读完这条分享，返回时再看到筛选结果。
            if let post = session.posts.first(where: { $0.id == id }) {
                CommunityDetail(post: post)
                    .toolbar(.visible, for: .navigationBar)
            }
        }
    }

    private var feed: some View {
        ScrollView {
            Group {
                let visible = posts
                if visible.isEmpty {
                    ContentUnavailableView(bookmarksOnly ? "暂无收藏" : "暂无动态",
                                           systemImage: bookmarksOnly ? "bookmark" : "text.bubble")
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
            .padding(.bottom, 16)
        }
        .scrollPosition($position)
        // 详情会收起底栏。只记录停下时的阅读位置，避免把转场引起的滚动当成手势。
        .onScrollPhaseChange { _, phase, context in
            if phase == .idle { readingOffset = max(0, context.geometry.visibleRect.minY) }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.bottom } action: { previous, current in
            if current > previous { position.scrollTo(y: readingOffset) }
        }
        .onChange(of: session.preferences.community) {
            scope = session.preferences.community
        }
        .onChange(of: scope) { showFirstPost() }
        .onChange(of: bookmarksOnly) { showFirstPost() }
        .sheet(isPresented: $composing) {
            CommunityComposer(author: PostAuthor(session.nickname), scope: scope) { post in
                session.posts.insert(post, at: 0)
                bookmarksOnly = false
                showFirstPost()
            }
        }
    }

    private func showFirstPost() {
        readingOffset = 0
        position.scrollTo(edge: .top)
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

            HStack(spacing: 0) {
                Button {
                    bookmarksOnly.toggle()
                } label: {
                    Image(systemName: bookmarksOnly ? "bookmark.fill" : "bookmark")
                        .frame(width: 48, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(bookmarksOnly ? "查看全部" : "只看收藏")
                .accessibilityIdentifier("bookmarksOnly")
                .accessibilityAddTraits(bookmarksOnly ? .isSelected : [])

                Button { composing = true } label: {
                    Label("撰写动态", systemImage: "plus").labelStyle(.iconOnly)
                        .frame(width: 48, height: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("newPost")
            }
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 2)
            .actionSurface()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8).padding(.bottom, 12)
    }
}

private struct CommunityCard: View {
    let post: CommunityPost
    @Environment(\.dynamicTypeSize) private var size

    @ScaledMetric(relativeTo: .subheadline) private var reactionSpace = 66.0

    var body: some View {
        NavigationLink(value: post.id) {
            VStack(alignment: .leading, spacing: 0) {
                if let cover = post.cover {
                    PostPhoto(cover: cover)
                }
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
    }
}

struct PostLike: View {
    @Environment(FrontendSession.self) private var session
    let post: CommunityPost
    var showCount = true

    var body: some View {
        Button {
            post.liked.toggle()
            if session.preferences.haptics && post.liked {
                UISelectionFeedbackGenerator().selectionChanged()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: post.liked ? "heart.fill" : "heart")
                    .foregroundStyle(post.liked ? Palette.amber : .primary)
                if showCount { Text("\(post.likes)").monospacedDigit() }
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
