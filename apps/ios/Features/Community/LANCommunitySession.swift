#if DEBUG
import SwiftUI

/// 明确进入后才请求 Mac。草稿、列表和积压操作不进入离线示例数据。
struct LANCommunitySession: View {
    let connection: LANConnection
    @State private var posts: [CommunityPostRecord] = []
    @State private var articles: [CommunityKnowledgeCardRecord] = []
    @State private var requests: [FriendRequestRecord] = []
    @State private var conversations: [ChatConversationRecord] = []
    @State private var messages: [ChatMessageRecord] = []
    @State private var selected: String?
    @State private var draft = ""
    @State private var mine = false
    @State private var message = ""
    @State private var pending: String?
    @State private var visibility = CommunityPostVisibility.everyone
    @State private var busy = false
    @State private var notice = ""
    @State private var withdraw: CommunityPostRecord?
    @State private var tab = 0

    private var feed: URLSessionCommunityTransport {
        .init(baseURL: connection.url, tokenProvider: { await connection.token() },
              executor: URLSessionCommunityHTTPExecutor(session: connection.client))
    }
    private var chats: URLSessionCommunityChatTransport {
        .init(baseURL: connection.url, tokenProvider: { await connection.token() },
              executor: URLSessionCommunityHTTPExecutor(session: connection.client))
    }

    var body: some View {
        List {
            Picker("内容", selection: $tab) {
                Text("动态").tag(0)
                Text("好友").tag(1)
                Text("知识").tag(2)
            }.pickerStyle(.segmented)
            if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
            if tab == 0 {
                composer
                Picker("列表", selection: $mine) {
                    Text("推荐").tag(false)
                    Text("我的").tag(true)
                }.pickerStyle(.segmented).onChange(of: mine) { run {} }
                ForEach(posts) { post in row(post) }
            } else if tab == 1 {
                friends
            } else {
                ForEach(articles) { article in
                    DisclosureGroup(article.title) { Text(article.summary) }
                }
            }
        }
        .navigationTitle("局域网社区")
        .toolbar {
            Button("刷新", systemImage: "arrow.clockwise") { run {} }
        }
        .disabled(busy)
        .overlay { if busy { ProgressView() } }
        .task { run {} }
        .confirmationDialog("撤回这条动态？", isPresented: Binding(
            get: { withdraw != nil }, set: { if !$0 { withdraw = nil } }), presenting: withdraw) { post in
            Button("确认撤回", role: .destructive) { run { try await feed.deletePost(postID: post.id) } }
        }
    }

    private var composer: some View {
        Section {
            TextField("输入合成联测内容", text: $draft, axis: .vertical).disabled(pending != nil)
            Picker("可见范围", selection: $visibility) {
                Text("所有成员").tag(CommunityPostVisibility.everyone)
                Text("好友").tag(CommunityPostVisibility.friends)
                Text("仅自己").tag(CommunityPostVisibility.privateOnly)
            }.disabled(pending != nil)
            Button(pending == nil ? "发布" : "待确认 · 重试原帖") {
                let key = pending ?? UUID().uuidString
                pending = key
                run {
                    let receipt = try await feed.createPost(operationID: key, title: "", text: draft, mediaIDs: [],
                                                           topics: [], visibility: visibility, circleID: nil)
                    guard receipt.operationID == key, receipt.authorID == connection.member else {
                        throw LANConnection.Failure.mismatchedReceipt
                    }
                    pending = nil
                    draft = ""
                    mine = true
                }
            }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if pending != nil {
                Button("放弃重试", role: .destructive) { pending = nil }
            }
        } footer: { Text("这里仅显示 在线数据。本机示例和日记不会上传。") }
    }

    private func row(_ post: CommunityPostRecord) -> some View {
        Section(post.authorName) {
            Text(post.text)
            HStack {
                Button(post.likedByMe ? "取消赞" : "赞 \(post.likesCount)") {
                    run { try await feed.setLike(postID: post.id, liked: !post.likedByMe) }
                }
                Spacer()
                if post.authorID == connection.member {
                    Button("撤回", role: .destructive) { withdraw = post }
                } else {
                    Button(post.followingAuthor ? "取消关注" : "关注") {
                        run { try await feed.setFollow(authorID: post.authorID, following: !post.followingAuthor) }
                    }
                    Button("申请好友") {
                        run { _ = try await chats.submitFriendRequest(to: post.authorID, message: "一起训练") }
                    }
                }
            }.buttonStyle(.borderless)
            DisclosureGroup("评论 \(post.commentsCount)") {
                LANComments(connection: connection, postID: post.id, count: post.commentsCount)
            }
        }
    }

    @ViewBuilder private var friends: some View {
        Section("好友请求") {
            ForEach(requests.filter { $0.status == .pending }) { item in
                Button("同意来自 " + item.sender.displayName + " 的请求") {
                    run { _ = try await chats.respondFriendRequest(id: item.id, accept: true) }
                }
            }
        }
        Section("私聊") {
            ForEach(conversations) { conversation in
                Button(conversation.peer.displayName) {
                    selected = conversation.id
                    messages = []
                    message = ""
                    run {}
                }
            }
        }
        if let selected {
            Section(conversations.first { $0.id == selected }?.peer.displayName ?? "消息") {
                ForEach(messages) { item in
                    if case .text(let text) = item.payload {
                        Text((item.senderID == connection.member ? "我 · " : "对方 · ") + text)
                    }
                }
                TextField("私聊内容", text: $message)
                Button("发送私聊") {
                    run {
                        _ = try await chats.sendMessage(conversationID: selected, payload: .text(message))
                        message = ""
                    }
                }.disabled(message.isEmpty)
            }
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        notice = ""
        Task {
            defer { busy = false }
            do {
                try await operation()
                let page = try await feed.fetchPosts(scope: mine ? .mine : .recommended, circleID: nil, cursor: nil, limit: 50)
                posts = page.items.filter { !$0.isSample }
                requests = try await chats.fetchFriendRequests()
                conversations = try await chats.fetchConversations()
                articles = try await feed.fetchKnowledgeCards(category: nil)
                if let selected { messages = try await chats.fetchMessages(conversationID: selected) }
            } catch { notice = "服务未确认全部操作，请刷新核对。离线示例保持不变。" }
        }
    }
}

private struct LANComments: View {
    let connection: LANConnection
    let postID: String
    let count: Int
    @State private var comments: [String] = []
    @State private var text = ""
    @State private var failed = false
    @State private var busy = false

    var body: some View {
        ForEach(comments.indices, id: \.self) { index in Text(comments[index]) }
        TextField("输入评论", text: $text)
        Button("发送评论") { Task { await fetch(post: true) } }
            .disabled(text.isEmpty || busy)
            .task(id: count) { await fetch(post: false) }
        if failed { Text("暂未核对评论，请重新打开。") }
    }

    private func fetch(post: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let executor = URLSessionCommunityHTTPExecutor(session: connection.client)
            if post {
                let feed = URLSessionCommunityTransport(baseURL: connection.url, tokenProvider: { await connection.token() },
                                                        executor: executor)
                _ = try await feed.addComment(postID: postID, text: text)
                text = ""
            }
            let data = try await CommunityWireCodec.sendJSON(executor: executor, baseURL: connection.url,
                path: "v1/posts/\(postID)/comments", method: "GET", bearerToken: await connection.token())
            struct Response: Decodable {
                struct Item: Decodable { let authorName: String; let text: String }
                let items: [Item]
            }
            comments = try JSONDecoder().decode(Response.self, from: data).items.map { $0.authorName + " · " + $0.text }
            failed = false
        } catch { failed = true }
    }
}
#endif
