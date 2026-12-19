import Testing
import UIKit
@testable import LymmaPhone

@Test func communityCardsUseTheShorterColumn() {
    let heights: [CGFloat] = [150, 300, 100, 160, 120, 90]
    let grid = CommunityGrid(singleColumn: false)
    let frames = grid.frames(width: 368, count: heights.count) { index, _ in heights[index] }
    #expect(frames.allSatisfy { $0.width == 180 && $0.maxX <= 368 })
    #expect(frames.map(\.minX) == [0, 188, 0, 0, 188, 0])
    #expect(frames.map(\.minY) == [0, 0, 158, 266, 308, 434])
    for (index, frame) in frames.enumerated() {
        #expect(frames.dropFirst(index + 1).allSatisfy { !frame.intersects($0) })
    }
    for width: CGFloat in [298, 390] {
        let column = CommunityGrid(singleColumn: width == 390)
        let items = column.frames(width: width, count: 3) { _, _ in 100 }
        #expect(items.allSatisfy { $0.width == width && $0.minX == 0 })
        #expect(items.map(\.minY) == [0, 108, 216])
    }
}

@MainActor @Test func communityStoriesHaveDistinctCoversAndAuthors() throws {
    let stories = CommunityPost.samples
    #expect(Set(stories.map(\.id)).count == stories.count)
    #expect(Set(stories.compactMap(\.cover)).count == stories.count)
    #expect(CommunityScope.allCases.map(\.rawValue) == ["关注", "推荐", "圈子"])
    let visitor = FrontendSession()
    #expect(visitor.posts(in: .following).isEmpty && visitor.joinedCircles.isEmpty)
    #expect(!visitor.posts(in: .recommended).isEmpty)
    let session = FrontendSession(previewContent: true)
    let following = session.posts(in: .following)
    #expect(following.count == 7)
    #expect(Set(following.map(\.author.name)) == ["叶子", "吉米", "老陈"])
    #expect(session.posts(in: .recommended).count == 10)
    for group in Dictionary(grouping: stories, by: { $0.author.name }).values {
        #expect(Set(group.map(\.author)).count == 1)
    }
    for group in [following, session.posts(in: .recommended)] {
        #expect(Set(group.map { $0.author.name }).count > 1)
        #expect(group.contains { ($0.cover?.ratio ?? 1) < 1 })
        #expect(group.contains { ($0.cover?.ratio ?? 1) > 1 })
    }
    for story in stories {
        let cover = try #require(story.cover)
        let source = cover.source
        let image = try #require(UIImage(named: source.name))
        if let tile = source.tile {
            #expect((0..<(source.rows * source.columns)).contains(tile))
            let width = image.size.width / CGFloat(source.columns)
            let height = image.size.height / CGFloat(source.rows)
            #expect(abs(width - height) < 1)
        }
        if let avatar = story.author.avatar {
            #expect(UIImage(named: "avatar-community-" + avatar) != nil)
        } else {
            let portrait = try #require(story.author.portrait)
            #expect(UIImage(named: portrait.source.name) != nil)
        }
        #expect(!story.title.isEmpty && !story.text.isEmpty)
    }
}

@MainActor @Test func followingAnAuthorDoesNotMoveOrDuplicateTheirStories() throws {
    let session = FrontendSession()
    let recommended = session.posts(in: .recommended)
    let first = try #require(recommended.first)
    session.followedAuthors.insert(first.author)
    #expect(session.posts(in: .following).filter { $0.author == first.author }.map(\.id) == ["studio", "tennis"])
    first.bookmarked = true
    #expect(session.posts(in: .following, bookmarksOnly: true).first === first)
    #expect(session.posts(in: .circle(.strength), bookmarksOnly: true).first === first)
    session.followedAuthors.removeAll()
    #expect(session.posts(in: .following).isEmpty)
    #expect(session.posts(in: .recommended).map(\.id) == recommended.map(\.id))
    session.posts.removeAll { $0.id == first.id }
    #expect(session.posts(in: .circle(.strength), bookmarksOnly: true).isEmpty)
}

@MainActor @Test func circlesKeepMembershipAndNewSharesSeparate() throws {
    let session = FrontendSession()
    for circle in TrainingCircle.allCases {
        let stories = session.posts(in: .circle(circle))
        #expect(stories.count >= 4)
        #expect(Set(stories.map(\.author)).count > 1)
        #expect(stories.allSatisfy { $0.circle == circle })
    }
    let sprinter = try #require(session.posts(in: .circle(.sprint)).first?.author)
    session.joinedCircles.insert(.sprint)
    #expect(!session.followedAuthors.contains(sprinter))
    session.followedAuthors.insert(sprinter)
    session.joinedCircles.remove(.sprint)
    #expect(session.posts(in: .following).contains { $0.author == sprinter })
    let draft = PostDraft(text: "接力赛", cover: .studio)
    let post = try #require(draft.preview(by: PostAuthor(sprinter.name), in: .circle(.sprint)))
    session.posts.insert(post, at: 0)
    #expect(session.posts(in: .circle(.sprint)).first === post)
    for feed in [CommunityFeed.following, .recommended, .circle(.strength), .circle(.climb)] {
        #expect(!session.posts(in: feed).contains { $0.id == post.id })
    }
    #expect(FrontendSession().joinedCircles.isEmpty)
    #expect(!FrontendSession().followedAuthors.contains(sprinter))
}

@MainActor @Test func communityMessagesAndDraftsBelongToTheirSession() throws {
    let guest = FrontendSession()
    guest.communityDraft = PostDraft(text: "游泳日")
    #expect(guest.communityChat.conversations.isEmpty)
    #expect(guest.communityChat.requests.isEmpty && !guest.communityChat.hasStrangerAlert)
    #expect(PhoneAccount().author(nickname: "Jason").name == "我")

    let preview = FrontendSession(previewContent: true)
    #expect(preview.communityDraft == nil)
    preview.communityDraft = PostDraft(text: "骑行日")
    let chat = preview.communityChat
    #expect(chat.hasStrangerAlert)
    chat.markSeen()
    #expect(!chat.hasStrangerAlert)
    let request = try #require(chat.requests.first)
    let count = chat.conversations.count
    chat.accept(request.id)
    chat.accept(request.id)
    #expect(chat.conversations.count == count + 1)
    let conversation = try #require(chat.conversations.first)
    #expect(conversation.person == request.person)
    chat.send(.text("周末见"), to: conversation.id)
    #expect(chat.conversation(conversation.id)?.last?.preview == "周末见")
    #expect(guest.communityChat.conversations.isEmpty && guest.communityDraft?.text == "游泳日")
    let next = FrontendSession(previewContent: true)
    #expect(next.communityDraft == nil && next.communityChat.hasStrangerAlert)
    #expect(next.communityChat.conversations.count == count)
}

@MainActor @Test func privatePostsAreOnlyVisibleInMyPosts() throws {
    let session = FrontendSession()
    #expect(TrainingCircle.browsable == [.running, .cycling, .racket, .strength])
    for feed in [CommunityFeed.following, .recommended, .circle(.running)] {
        let draft = PostDraft(photos: [UIImage()], visibility: .privateOnly)
        let post = try #require(draft.preview(by: PostAuthor("我"), in: feed))
        session.posts.insert(post, at: 0)
        #expect(session.posts.first { $0.author.isLocal } === post)
        #expect(!session.posts(in: feed).contains { $0 === post })
        post.visibility = .everyone
        #expect(session.posts(in: feed).first === post)
    }
}

@MainActor @Test func postDraftAndReactionsAreLocal() throws {
    let author = PostAuthor("小文")
    var draft = PostDraft(title: "  海边见 ", text: "  \n  ", cover: .coast)
    #expect(draft.preview(by: author, in: .following) == nil)
    draft.text = " 骑了十公里。\n明天继续。 "
    let post = try #require(draft.preview(by: author, in: .following))
    #expect(post.feed == .following && post.cover == .coast)
    #expect(post.headline == "海边见" && post.author.name == "小文")
    #expect(post.text == "骑了十公里。\n明天继续。")
    draft.title = ""
    draft.cover = nil
    let note = try #require(draft.preview(by: author, in: .recommended))
    #expect(note.feed == .recommended)
    #expect(note.cover == nil && note.headline == post.text)
    #expect(note.id != post.id)
    #expect(post.addComment("  \n ", by: author) == nil)
    post.addComment(" 明天见。 ", by: author)
    #expect(post.comments.map(\.text) == ["明天见。"])
    post.liked.toggle()
    post.bookmarked.toggle()
    #expect(post.likes == 1 && note.likes == 0)
    #expect(!note.bookmarked && note.comments.isEmpty)
    post.liked.toggle()
    #expect(post.likes == 0)
    let first = try #require(CommunityPost.samples.first)
    first.liked = true
    #expect(CommunityPost.samples.first?.liked == false)
}
