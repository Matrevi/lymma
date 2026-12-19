#if DEBUG
import Foundation

struct ShowcaseOperation: Encodable, Sendable {
    let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    let action: String
    let target: String
    let value: String
}

struct ShowcaseReply: Decodable, Sendable {
    let environment, version, receipt: String
    let seq: Int
    let view: Snapshot

    struct Snapshot: Decodable, Sendable {
        let me: String
        let following, joined, blocked, invitations, friends: [String]
        let checked: Bool
        let unread: Int
        let posts: [Post]
        let messages: [Message]
        let cards: [Card]
        let questions: [Question]
    }

    struct Post: Decodable, Identifiable, Sendable {
        let id, author, name, title, text, cover, feed, circle: String
        let liked, bookmarked, reported: Bool
        let likes: Int
        let comments: [Comment]
    }
    struct Comment: Decodable, Sendable { let name, text: String }
    struct Message: Decodable, Sendable { let from, to, text: String; let seq: Int }
    struct Card: Decodable, Sendable { let id, title, summary, credit: String }
    struct Question: Decodable, Sendable {
        let id, prompt: String
        let options: [String]
        let correct: Bool?
    }

    static func verified(_ data: Data, expected: String) throws -> Self {
        guard data.count <= 262_144 else { throw URLError(.dataLengthExceedsMaximum) }
        let result = try JSONDecoder().decode(Self.self, from: data)
        guard result.environment == "showcase", result.version.count == 20, result.receipt == expected,
              result.view.me.count == 25, result.view.me.hasPrefix("d"), result.seq >= 0,
              result.view.cards.count == 12, result.view.questions.count == 3,
              Set(result.view.posts.map(\.id)).count == result.view.posts.count,
              result.view.messages.allSatisfy({ $0.from == result.view.me || $0.to == result.view.me })
        else { throw URLError(.cannotParseResponse) }
        return result
    }
}
#endif
