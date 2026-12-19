import CoreLocation
import MapKit
import AVKit
import SwiftUI

// MARK: 数据

struct ChatPlace {
    let name: String
    let address: String
    /// 手动输入的地点没有坐标，只显示名称。
    var coordinate: CLLocationCoordinate2D?
}

struct ChatMessage: Identifiable {
    enum Kind {
        case text(String)
        case image(UIImage)
        case video(thumbnail: UIImage, url: URL)
        case voice(seconds: Int)
        case location(ChatPlace)
    }

    let id = UUID()
    let kind: Kind
    let fromMe: Bool
    let date: Date

    init(kind: Kind, fromMe: Bool, date: Date) {
        self.kind = kind
        self.fromMe = fromMe
        self.date = date
    }

    init(text: String, fromMe: Bool, date: Date) {
        self.init(kind: .text(text), fromMe: fromMe, date: date)
    }

    /// 会话列表里显示的最后一条消息摘要。
    var preview: String {
        switch kind {
        case .text(let text): text
        case .image: "[图片]"
        case .video: "[视频]"
        case .voice(let seconds): "[语音] \(seconds)″"
        case .location(let place): "[位置] \(place.name)"
        }
    }
}

struct ChatConversation: Identifiable {
    let id = UUID()
    let person: PostAuthor
    var messages: [ChatMessage]
    var unread = 0
    var last: ChatMessage? { messages.last }
}

struct FriendRequest: Identifiable {
    enum Status { case pending, accepted, declined }
    let id = UUID()
    let person: PostAuthor
    let message: String
    let date: Date
    var status = Status.pending
    var acceptedAt: Date?
    /// 本人打开过「陌生人消息」页后，右上角的红点就会消失。
    var seen = false
}

/// 聊天只在本次打开应用时存在于内存里，不发送网络请求，也不关联本机训练日记。
@MainActor @Observable
final class CommunityChatStore {
    var conversations: [ChatConversation]
    var requests: [FriendRequest]
    @ObservationIgnored var onInboxChange: ((CommunityChatStore) -> Void)?

    /// 有陌生人发来、还没看过的消息时，聊天入口显示红点。
    var hasStrangerAlert: Bool { requests.contains { $0.status == .pending && !$0.seen } }
    var pendingCount: Int { requests.filter { $0.status == .pending }.count }

    init(previewContent: Bool) {
        guard previewContent else {
            conversations = []
            requests = []
            return
        }
        let now = Date.now
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        conversations = [
            ChatConversation(person: .ye, messages: [
                ChatMessage(text: "明晚还去操场吗？", fromMe: false, date: ago(190)),
                ChatMessage(text: "去，六点见。", fromMe: true, date: ago(185)),
                ChatMessage(text: "我带两根发绳，哈哈。", fromMe: false, date: ago(42))
            ], unread: 1),
            ChatConversation(person: .ji, messages: [
                ChatMessage(text: "周六球台我已经订好了。", fromMe: false, date: ago(1500)),
                ChatMessage(text: "收到，拍子我来带。", fromMe: true, date: ago(1490))
            ]),
            ChatConversation(person: .chen, messages: [
                ChatMessage(text: "海边那条线下周日还走吗？", fromMe: false, date: ago(3000))
            ])
        ]
        requests = [
            FriendRequest(person: PostAuthor("林川", avatar: "06"), message: "你好，在山路骑行圈子里看到你的帖子，想认识一下。", date: ago(12)),
            FriendRequest(person: PostAuthor("小鱼", avatar: "11"), message: "我也在练引体向上，能互相监督吗？", date: ago(95)),
            FriendRequest(person: PostAuthor("乔乔", avatar: "04"), message: "抱石那篇写得真好，交个朋友吧。", date: ago(2000))
        ]
    }

    func conversation(_ id: UUID) -> ChatConversation? { conversations.first { $0.id == id } }

    func markSeen() {
        for index in requests.indices { requests[index].seen = true }
        onInboxChange?(self)
    }

    func accept(_ id: UUID, at date: Date = .now) {
        guard let index = requests.firstIndex(where: { $0.id == id }),
              requests[index].status == .pending else { return }
        requests[index].status = .accepted
        requests[index].acceptedAt = date
        let request = requests[index]
        conversations.insert(ChatConversation(person: request.person, messages: [
            ChatMessage(text: request.message, fromMe: false, date: request.date),
            ChatMessage(text: "我们已经是好友了，现在可以聊天。", fromMe: true, date: date)
        ]), at: 0)
        onInboxChange?(self)
    }

    func decline(_ id: UUID) {
        guard let index = requests.firstIndex(where: { $0.id == id }),
              requests[index].status == .pending else { return }
        requests[index].status = .declined
        onInboxChange?(self)
    }

    func send(_ kind: ChatMessage.Kind, to id: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].messages.append(ChatMessage(kind: kind, fromMe: true, date: .now))
    }

    func markRead(_ id: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].unread = 0
        onInboxChange?(self)
    }
}

private extension Date {
    var chatStamp: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return formatted(.dateTime.hour().minute()) }
        if calendar.isDateInYesterday(self) { return "昨天" }
        return formatted(.dateTime.month().day())
    }
}

// MARK: 界面

private enum ChatRoute: Hashable {
    case requests
    case conversation(UUID)
}

/// 全屏聊天：好友会话、陌生人消息和好友申请。
struct CommunityChatEntry: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CommunityChatStore.self) private var store

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink(value: ChatRoute.requests) {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.questionmark")
                                .font(.title2).foregroundStyle(Palette.amber)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("陌生人消息").font(.body.weight(.medium))
                                Text(store.pendingCount > 0 ? "\(store.pendingCount) 条好友申请待处理" : "暂无待处理申请")
                                    .font(.subheadline).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            if store.hasStrangerAlert { RedDot() }
                        }
                    }
                    .accessibilityIdentifier("strangerMessages")
                }
                Section("好友") {
                    if store.conversations.isEmpty {
                        Text("还没有好友会话").foregroundStyle(Palette.muted)
                    }
                    ForEach(store.conversations) { conversation in
                        NavigationLink(value: ChatRoute.conversation(conversation.id)) {
                            ConversationRow(conversation: conversation)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.homeCanvas.ignoresSafeArea())
            .navigationTitle("聊天")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("返回社群")
                        .accessibilityIdentifier("closeChat")
                }
            }
            .navigationDestination(for: ChatRoute.self) { route in
                switch route {
                case .requests: FriendRequestsView()
                case .conversation(let id): ConversationView(id: id)
                }
            }
        }
    }
}

struct RedDot: View {
    var body: some View {
        Circle().fill(Color.red).frame(width: 10, height: 10)
            .overlay(Circle().strokeBorder(Palette.homeCanvas, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

private struct ConversationRow: View {
    let conversation: ChatConversation

    var body: some View {
        HStack(spacing: 12) {
            PostAvatar(author: conversation.person, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.person.name).font(.body.weight(.medium))
                Text(conversation.last?.preview ?? "").font(.subheadline)
                    .foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(conversation.last?.date.chatStamp ?? "").font(.caption).foregroundStyle(Palette.muted)
                if conversation.unread > 0 {
                    Text("\(conversation.unread)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                        .frame(minWidth: 18, minHeight: 18).padding(.horizontal, 3)
                        .background(Color.red, in: Capsule())
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FriendRequestsView: View {
    @Environment(CommunityChatStore.self) private var store

    var body: some View {
        List {
            if store.requests.isEmpty {
                ContentUnavailableView("暂无陌生人消息", systemImage: "tray")
            }
            ForEach(store.requests) { request in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        PostAvatar(author: request.person, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(request.person.name).font(.body.weight(.medium))
                            Text(request.date.chatStamp).font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                    Text(request.message).font(.subheadline)
                    switch request.status {
                    case .pending:
                        HStack(spacing: 10) {
                            Button("拒绝") { store.decline(request.id) }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.4)))
                                .foregroundStyle(Color.primary)
                                .accessibilityIdentifier("decline." + request.person.name)
                            Button("同意") { store.accept(request.id) }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Palette.sun, in: Capsule())
                                .foregroundStyle(Palette.ink)
                                .accessibilityIdentifier("accept." + request.person.name)
                        }
                        .font(.body.weight(.medium))
                        .buttonStyle(.plain)
                    case .accepted:
                        Label("已同意，可以在好友列表里聊天", systemImage: "checkmark.circle.fill")
                            .font(.subheadline).foregroundStyle(Palette.success)
                    case .declined:
                        Label("已拒绝", systemImage: "xmark.circle")
                            .font(.subheadline).foregroundStyle(Palette.muted)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle("陌生人消息")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.markSeen() }
    }
}

private struct ConversationView: View {
    let id: UUID
    @Environment(CommunityChatStore.self) private var store
    @State private var dismissSignal = 0

    var body: some View {
        let conversation = store.conversation(id)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(conversation?.messages ?? []) { message in
                        Bubble(message: message).id(message.id)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.immediately)
            .onTapGesture { dismissSignal += 1 }
            .onChange(of: conversation?.messages.count) {
                if let last = conversation?.messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            ChatComposerBar(dismissSignal: dismissSignal) { store.send($0, to: id) }
        }
        .navigationTitle(conversation?.person.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.markRead(id) }
    }
}

private struct Bubble: View {
    let message: ChatMessage
    @State private var playing = false

    private var fill: Color { message.fromMe ? Palette.sun : Palette.group }
    private var ink: Color { message.fromMe ? Palette.ink : Color.primary }

    var body: some View {
        HStack {
            if message.fromMe { Spacer(minLength: 56) }
            content
            if !message.fromMe { Spacer(minLength: 56) }
        }
    }

    @ViewBuilder private var content: some View {
        switch message.kind {
        case .text(let text):
            Text(text)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(ink)
                .background(fill, in: .rect(cornerRadius: 18))
        case .image(let image):
            photo(image)
                .accessibilityLabel("图片")
        case .video(let thumbnail, let url):
            Button { playing = true } label: {
                photo(thumbnail)
                    .overlay {
                        Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.black.opacity(0.5), in: Circle())
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("视频，点按播放")
            .fullScreenCover(isPresented: $playing) { VideoSheet(url: url) }
        case .voice(let seconds):
            HStack(spacing: 8) {
                if !message.fromMe { Image(systemName: "waveform") }
                Text("\(seconds)″").monospacedDigit()
                if message.fromMe { Image(systemName: "waveform") }
            }
            .frame(width: min(200, 70 + CGFloat(seconds) * 4), alignment: message.fromMe ? .trailing : .leading)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .foregroundStyle(ink)
            .background(fill, in: .rect(cornerRadius: 18))
            .accessibilityLabel("语音 \(seconds) 秒")
        case .location(let place):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(Color.red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(place.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if !place.address.isEmpty {
                            Text(place.address).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                    }
                }
                if let coordinate = place.coordinate {
                    Map(initialPosition: .region(MKCoordinateRegion(
                        center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))),
                        interactionModes: []) {
                        Marker(place.name, coordinate: coordinate)
                    }
                    .frame(height: 100)
                    .clipShape(.rect(cornerRadius: 10))
                    .allowsHitTesting(false)
                }
            }
            .padding(10)
            .frame(width: 240, alignment: .leading)
            .foregroundStyle(Color.primary)
            .background(Palette.group, in: .rect(cornerRadius: 18))
            .accessibilityElement(children: .combine)
        }
    }

    private func photo(_ image: UIImage) -> some View {
        let ratio = min(max(image.size.width / max(image.size.height, 1), 0.7), 1.5)
        return Color.clear.aspectRatio(ratio, contentMode: .fit)
            .frame(maxWidth: 220)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipShape(.rect(cornerRadius: 14))
    }
}

private struct VideoSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.title)
                    .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                    .frame(width: 44, height: 44)
            }
            .padding(12)
            .accessibilityLabel("关闭")
        }
        .onAppear {
            let player = AVPlayer(url: url)
            self.player = player
            player.play()
        }
        .onDisappear { player?.pause() }
    }
}
