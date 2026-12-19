#if DEBUG
import Foundation

/// 真机内置身份的离线资料。只在创建新会话时装配，不开启全局预览模式。
struct BuiltInCommunity: Decodable {
    struct Message: Decodable {
        let minutes: Int
        let text: String
        let mine: Bool?
    }

    struct Chat: Decodable {
        let name: String
        let unread: Int
        let messages: [Message]
    }

    struct Request: Decodable {
        let name: String
        let minutes: Int
        let text: String
    }

    struct Story: Decodable {
        let id, circle, author, text: String
        let likes: Int
        let replyBy, reply: String
    }

    let following, joined, weeks: [String]
    let badges: [Int]
    let chats: [Chat]
    let requests: [Request]
    let stories: [Story]

    private enum Key {
        static let anchor = "lymma.social.start.v1"
        static let following = "lymma.social.following.v1"
        static let joined = "lymma.social.joined.v1"
        static let seen = "lymma.social.seen.v1"
        static let read = "lymma.social.read.v1"
        static let accepted = "lymma.social.accepted.v1"
        static let declined = "lymma.social.declined.v1"
    }

    @MainActor
    static func load(into session: FrontendSession, defaults: UserDefaults?, now: Date = .now) {
        guard let data = try? JSONDecoder().decode(Self.self, from: Data(catalogue.utf8)) else { return }
        // 复用公开目录的头像与作者身份，保证聊天、详情和关注使用同一人。
        let authors = Dictionary(session.posts.map { ($0.author.name, $0.author) },
                                 uniquingKeysWith: { first, _ in first })
        let peers = data.chats.map(\.name) + data.requests.map(\.name)
        guard Set(peers).count == peers.count, (peers + data.following).allSatisfy({ authors[$0] != nil }),
              data.stories.allSatisfy({ authors[$0.author] != nil && authors[$0.replyBy] != nil
                  && TrainingCircle(rawValue: $0.circle) != nil }) else { return }

        let anchor = defaults?.object(forKey: Key.anchor) as? Date ?? now
        defaults?.set(anchor, forKey: Key.anchor)
        session.profileAwards = Set(data.badges.compactMap(ProfileBadge.init(rawValue:)))
        session.profileDays = data.history(before: anchor)

        let followed = defaults?.stringArray(forKey: Key.following) ?? data.following
        let joined = defaults?.stringArray(forKey: Key.joined) ?? data.joined
        session.followedAuthors = Set(followed.compactMap { authors[$0] })
        session.joinedCircles = Set(joined.compactMap(TrainingCircle.init(rawValue:)))
        session.onMembershipChange = { state in
            defaults?.set(state.followedAuthors.map(\.name).sorted(), forKey: Key.following)
            defaults?.set(state.joinedCircles.map(\.rawValue).sorted(), forKey: Key.joined)
        }

        // 将圈友的短帖穿插在图文之间，各入口始终引用同一个帖子。
        for (index, story) in data.stories.enumerated() {
            guard let author = authors[story.author], let reply = authors[story.replyBy],
                  let circle = TrainingCircle(rawValue: story.circle) else { continue }
            let post = CommunityPost(id: "circle-" + story.id, author: author, title: "", text: story.text,
                                     cover: nil, feed: .circle(circle), likes: story.likes,
                                     comments: [PostComment(reply, story.reply)])
            session.posts.insert(post, at: min(index * 3 + 2, session.posts.count))
        }
        data.populate(session.communityChat, authors: authors, defaults: defaults, anchor: anchor)
    }

    private func history(before anchor: Date) -> [Date: TrainingIntensity] {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: anchor)
        let levels: [Character: TrainingIntensity] = ["1": .light, "2": .moderate, "3": .strong, "4": .high]
        var result: [Date: TrainingIntensity] = [:]
        for (offset, code) in weeks.joined().enumerated() {
            if let level = levels[code], let date = calendar.date(byAdding: .day, value: -offset - 1, to: start) {
                result[date] = level
            }
        }
        return result
    }

    @MainActor
    private func populate(_ inbox: CommunityChatStore, authors: [String: PostAuthor],
                          defaults: UserDefaults?, anchor: Date) {
        func ago(_ minutes: Int) -> Date { anchor.addingTimeInterval(-60 * Double(minutes)) }
        let read = Set(defaults?.stringArray(forKey: Key.read) ?? [])
        let seen = Set(defaults?.stringArray(forKey: Key.seen) ?? [])
        let declined = Set(defaults?.stringArray(forKey: Key.declined) ?? [])
        let accepted = defaults?.dictionary(forKey: Key.accepted) as? [String: Date] ?? [:]
        inbox.conversations = chats.compactMap { chat in
            guard let author = authors[chat.name] else { return nil }
            let messages = chat.messages.map {
                ChatMessage(text: $0.text, fromMe: $0.mine == true, date: ago($0.minutes))
            }
            return ChatConversation(person: author, messages: messages, unread: read.contains(chat.name) ? 0 : chat.unread)
        }
        inbox.requests = requests.compactMap { request in
            guard let author = authors[request.name] else { return nil }
            return FriendRequest(person: author, message: request.text, date: ago(request.minutes),
                                 status: declined.contains(request.name) ? .declined : .pending,
                                 seen: seen.contains(request.name))
        }
        for (name, date) in accepted.sorted(by: { $0.value < $1.value }) {
            if let request = inbox.requests.first(where: { $0.person.name == name }) {
                inbox.accept(request.id, at: date)
            }
        }
        // 只记预设人物的选择和确认时间。用户输入、图片、语音、位置都不写进偏好。
        inbox.onInboxChange = { store in
            defaults?.set(store.conversations.filter { $0.unread == 0 }.map(\.person.name), forKey: Key.read)
            defaults?.set(store.requests.filter(\.seen).map(\.person.name), forKey: Key.seen)
            defaults?.set(store.requests.filter { $0.status == .declined }.map(\.person.name), forKey: Key.declined)
            var dates: [String: Date] = [:]
            for request in store.requests where request.status == .accepted {
                dates[request.person.name] = request.acceptedAt
            }
            defaults?.set(dates, forKey: Key.accepted)
        }
    }
}
#endif
