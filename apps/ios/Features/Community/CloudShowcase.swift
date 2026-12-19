#if DEBUG
import SwiftUI

enum ShowcaseProbe {
    static var id: UUID? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-test-review"), args.contains("-test-signed-in"),
              let i = args.firstIndex(of: "-test-cloud-read"), args.indices.contains(i + 1)
        else { return nil }
        return UUID(uuidString: args[i + 1])
    }

    static func record(_ value: String) {
        guard let id else { return }
        let path = URL.cachesDirectory.appending(path: "lymma-probe-" + id.uuidString)
        try? Data(value.utf8).write(to: path, options: [.atomic, .completeFileProtection])
    }
}

/// 使用独立设备演示身份。这里没有本地账号、相册或训练记录的输入。
struct ShowcaseEntry: View {
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            Label("云端演示 · 仅模拟数据", systemImage: "cloud")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .accessibilityIdentifier("showcase.open")
        .task { if ShowcaseProbe.id != nil { presented = true } }
        .fullScreenCover(isPresented: $presented) { ShowcaseScreen() }
    }
}

@MainActor @Observable
private final class ShowcaseStore {
    var reply: ShowcaseReply?
    var loading = false
    var problem: String?
    var pending: ShowcaseOperation?
    var view: ShowcaseReply.Snapshot? { reply?.view }

    func perform(_ action: String, _ target: String = "", _ value: String = "") {
        guard !loading, pending == nil else { return }
        pending = ShowcaseOperation(action: action, target: target, value: value)
        Task { await refresh() }
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let next = try await NativeTrainingClient.paired.showcase(pending)
            guard reply == nil || (next.view.me == view?.me && next.seq >= (reply?.seq ?? 0))
            else { throw NativeTrainingClient.Failure.mismatchedReceipt }
            reply = next
            pending = nil
            problem = nil
        } catch NativeTrainingClient.Failure.rejected {
            pending = nil
            problem = "操作已被拒绝，请刷新后核对最新状态。"
        } catch NativeTrainingClient.Failure.pairing, NativeTrainingClient.Failure.login {
            reply = nil
            pending = nil
            problem = "测试授权不可用，请重新配对演示网关。"
        } catch NativeTrainingClient.Failure.busy {
            problem = "上一次联测正在进行，请稍后重试。"
        } catch {
            problem = pending == nil ? "请允许本地网络，确认与演示网关在同一局域网后刷新。" : "云端尚未确认。重试将沿用原操作编号。"
        }
    }
}

private enum ShowcasePage: String, CaseIterable {
    case recommended = "推荐", following = "关注", circles = "圈子", saved = "收藏"
}

private struct ShowcaseScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var cloud = ShowcaseStore()
    @State private var page = ShowcasePage.recommended
    @State private var circle = TrainingCircle.running
    @State private var count = 12

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("内容", selection: $page) {
                    ForEach(ShowcasePage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).padding(.horizontal)
                if let view = cloud.view {
                    if page == .circles { circleBar(view) }
                    feed(view)
                } else if cloud.loading {
                    Spacer()
                    ProgressView("正在读取 AtomHouse")
                    Spacer()
                } else {
                    ContentUnavailableView("尚未读到云端内容", systemImage: "icloud.slash")
                }
            }
            .navigationTitle("云端演示")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let view = cloud.view {
                        NavigationLink { ShowcaseLearning(cloud: cloud) } label: {
                            Label("知识与打卡", systemImage: "book")
                        }
                        NavigationLink { ShowcaseMessages(cloud: cloud) } label: {
                            Label("模拟会话", systemImage: view.unread > 0 || !view.invitations.isEmpty
                                  ? "bubble.left.fill" : "bubble.left")
                        }
                        Menu {
                            Button("发布模拟跑步帖") { page = .recommended; cloud.perform("publish", "", "run") }
                            Button("发布模拟力量帖") { page = .recommended; cloud.perform("publish", "", "lift") }
                        } label: { Label("发布模拟帖", systemImage: "plus") }
                    }
                }
            }
            .navigationDestination(for: String.self) { id in ShowcaseDetail(cloud: cloud, id: id) }
        }
        .disabled(cloud.loading)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                if cloud.loading {
                    ProgressView()
                    Text(cloud.pending == nil ? "读取中" : "正在写入并核对")
                } else if let issue = cloud.problem {
                    Text(issue).foregroundStyle(.orange)
                } else if let reply = cloud.reply {
                    Text("设备模拟身份 · 已读回 \(reply.view.posts.count) 篇 · 版本 \(reply.seq)")
                }
                Spacer()
                Button(cloud.pending == nil ? "刷新" : "重试") { Task { await cloud.refresh() } }
                    .disabled(cloud.loading)
            }
            .font(.footnote).padding(.horizontal).frame(minHeight: 44)
            .background(.regularMaterial)
        }
        .interactiveDismissDisabled(cloud.loading)
        .task {
            await cloud.refresh()
            if let reply = cloud.reply {
                ShowcaseProbe.record("ok " + reply.version + " " + String(reply.view.posts.count))
            } else {
                ShowcaseProbe.record(cloud.problem ?? "unavailable")
            }
        }
        .onChange(of: page) { count = 12 }
    }

    private func circleBar(_ view: ShowcaseReply.Snapshot) -> some View {
        HStack {
            Picker("圈子", selection: $circle) {
                ForEach(TrainingCircle.allCases) { Text($0.title).tag($0) }
            }
            Spacer()
            let joined = view.joined.contains(circle.rawValue)
            Button(joined ? "退出圈子" : "加入圈子") {
                cloud.perform("join", circle.rawValue, joined ? "off" : "on")
            }
        }.padding(.horizontal)
    }

    private func feed(_ view: ShowcaseReply.Snapshot) -> some View {
        let posts = view.posts.filter { p in
            switch page {
            case .recommended: p.feed == "recommended"
            case .following: view.following.contains(p.author)
            case .circles: p.circle == circle.rawValue
            case .saved: p.bookmarked
            }
        }
        return ScrollView {
            if posts.isEmpty { ContentUnavailableView("暂无动态", systemImage: "text.bubble") }
            CommunityGrid(singleColumn: size >= .xxLarge) {
                ForEach(posts.prefix(count)) { post in
                    NavigationLink(value: post.id) {
                        VStack(alignment: .leading, spacing: 8) {
                            ShowcasePhoto(post: post)
                            Text(post.title).font(.headline).lineLimit(3)
                            HStack {
                                Text(post.name).lineLimit(1)
                                Spacer()
                                Label("\(post.likes)", systemImage: post.liked ? "heart.fill" : "heart")
                            }.font(.caption).foregroundStyle(.secondary)
                        }.padding(10).background(Palette.group, in: .rect(cornerRadius: 16))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 10)
            if posts.count > count {
                Button("显示更多") { count += 12 }.padding()
            }
        }
        .id(page.rawValue + circle.rawValue)
        .refreshable { await cloud.refresh() }
    }
}

private struct ShowcasePhoto: View {
    let post: ShowcaseReply.Post

    var body: some View {
        if let cover = TrainingCover.allCases.first(where: { String(describing: $0) == post.cover }) {
            PostPhoto(cover: cover).clipShape(.rect(cornerRadius: 12))
        } else {
            Image(systemName: post.circle == "running" ? "figure.run" : "dumbbell")
                .font(.largeTitle).frame(maxWidth: .infinity, minHeight: 120)
                .background(Palette.sun.opacity(0.25), in: .rect(cornerRadius: 12))
        }
    }
}

private let responses = ["一起坚持", "谢谢分享", "明天一起训练吧"]

private struct ShowcaseDetail: View {
    let cloud: ShowcaseStore
    let id: String

    var body: some View {
        ScrollView {
            if let view = cloud.view, let post = view.posts.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 16) {
                    ShowcasePhoto(post: post)
                    Text(post.title).font(.title2.bold())
                    HStack {
                        Text(post.name).font(.headline)
                        Spacer()
                        if post.author != view.me {
                            let followed = view.following.contains(post.author)
                            Button(followed ? "取消关注" : "关注") {
                                cloud.perform("follow", post.author, followed ? "off" : "on")
                            }
                        }
                    }
                    Text(post.text)
                    HStack(spacing: 16) {
                        Button { cloud.perform("like", id, post.liked ? "off" : "on") } label: {
                            Label("\(post.likes)", systemImage: post.liked ? "heart.fill" : "heart")
                        }
                        Button(post.bookmarked ? "取消收藏" : "收藏") {
                            cloud.perform("bookmark", id, post.bookmarked ? "off" : "on")
                        }
                        Menu("评论") {
                            ForEach(responses.indices, id: \.self) { i in
                                Button(responses[i]) { cloud.perform("comment", id, String(i)) }
                            }
                        }
                    }.buttonStyle(.bordered)
                    Divider()
                    Text("评论 \(post.comments.count)").font(.headline)
                    ForEach(post.comments.indices, id: \.self) { i in
                        Text(post.comments[i].name).font(.subheadline.bold()) + Text("  " + post.comments[i].text)
                    }
                }.padding()
                .toolbar {
                    Menu("更多", systemImage: "ellipsis") {
                        if post.author == view.me {
                            Button("撤回模拟帖", role: .destructive) { cloud.perform("withdraw", id) }
                        } else {
                            if post.author.count == 25 && !view.friends.contains(post.author) {
                                Button("申请好友") { cloud.perform("invite", post.author) }
                            }
                            Button("隐藏") { cloud.perform("hide", id) }
                            Button(post.reported ? "已举报" : "举报") { cloud.perform("report", id) }
                                .disabled(post.reported)
                            Button("屏蔽作者", role: .destructive) { cloud.perform("block", post.author, "on") }
                        }
                    }
                }
            } else {
                ContentUnavailableView("动态已不可见", systemImage: "eye.slash")
            }
        }.refreshable { await cloud.refresh() }
    }
}

private struct ShowcaseLearning: View {
    let cloud: ShowcaseStore
    var body: some View {
        List {
            if let view = cloud.view {
                Section("模拟打卡 · 不计入本机奖励") {
                    Button(view.checked ? "今天已打卡" : "今日打卡") { cloud.perform("checkin") }
                        .disabled(view.checked)
                }
                ForEach(view.questions, id: \.id) { q in
                    Section(q.prompt) {
                        if let correct = q.correct { Text(correct ? "回答正确" : "已作答，答案有误") }
                        else {
                            ForEach(q.options.indices, id: \.self) { i in
                                Button(q.options[i]) { cloud.perform("answer", q.id, String(i)) }
                            }
                        }
                    }
                }
                Section("动作知识") {
                    ForEach(view.cards, id: \.id) { card in
                        DisclosureGroup(card.title) {
                            Text(card.summary)
                            Text(card.credit).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.navigationTitle("知识与打卡").refreshable { await cloud.refresh() }
    }
}

private struct ShowcaseMessages: View {
    let cloud: ShowcaseStore
    var body: some View {
        List {
            if let view = cloud.view {
                Section("好友申请") {
                    if view.invitations.isEmpty { Text("在另一位体验成员的模拟帖中申请好友。") }
                    ForEach(view.invitations, id: \.self) { who in
                        HStack {
                            Text(label(who))
                            Spacer()
                            Button("同意") { cloud.perform("respond", who, "on") }
                            Button("拒绝") { cloud.perform("respond", who, "off") }
                        }.buttonStyle(.borderless)
                    }
                }
                ForEach(view.friends, id: \.self) { who in
                    Section(label(who)) {
                        ForEach(view.messages.filter { $0.from == who || $0.to == who }, id: \.seq) { message in
                            Text((message.from == who ? "对方　" : "我　") + message.text)
                        }
                        Menu("发送模拟消息") {
                            ForEach(responses.indices, id: \.self) { i in
                                Button(responses[i]) { cloud.perform("send", who, String(i)) }
                            }
                        }
                        Button("屏蔽好友", role: .destructive) { cloud.perform("block", who, "on") }
                    }
                }
                if view.unread > 0 {
                    Button("全部标为已读（\(view.unread)）") { cloud.perform("seen") }
                }
                if !view.blocked.isEmpty {
                    Section("屏蔽名单") {
                        ForEach(view.blocked, id: \.self) { who in
                            Button("解除屏蔽 · " + label(who)) { cloud.perform("block", who, "off") }
                        }
                    }
                }
            }
        }.navigationTitle("模拟会话").refreshable { await cloud.refresh() }
    }

    private func label(_ who: String) -> String {
        who.count == 25 ? "体验成员 " + who.dropFirst().prefix(5) : "演示作者 " + who
    }
}
#endif
