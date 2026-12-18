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
    #expect(CommunityScope.allCases.map(\.rawValue) == ["好友", "社区"])
    let friends = stories.filter { $0.scope == .friends }
    #expect(!friends.isEmpty && friends.allSatisfy { $0.author.isMutual })
    #expect(stories.filter { $0.scope == .community }.allSatisfy { !$0.author.isMutual })
    #expect(Set(friends.map { $0.author.name }).count < friends.count)
    for group in Dictionary(grouping: stories, by: { $0.author.name }).values {
        #expect(Set(group.map { $0.author.avatar }).count == 1)
    }
    for scope in CommunityScope.allCases {
        let group = stories.filter { $0.scope == scope }
        #expect(Set(group.map { $0.author.name }).count > 1)
        #expect(group.contains { ($0.cover?.ratio ?? 1) < 1 })
        #expect(group.contains { ($0.cover?.ratio ?? 1) > 1 })
    }
    for story in stories {
        let cover = try #require(story.cover)
        let avatar = try #require(story.author.avatar)
        #expect(UIImage(named: cover.source.name) != nil)
        #expect(UIImage(named: "avatar-community-" + avatar) != nil)
        #expect(!story.title.isEmpty && !story.text.isEmpty)
    }
}

@MainActor @Test func postDraftAndReactionsAreLocal() throws {
    let author = PostAuthor("小文")
    var draft = PostDraft(title: "  海边见 ", text: "  \n  ", cover: .coast)
    #expect(draft.preview(by: author, in: .friends) == nil)
    draft.text = " 骑了十公里。\n明天继续。 "
    let post = try #require(draft.preview(by: author, in: .friends))
    #expect(post.scope == .friends && post.cover == .coast)
    #expect(post.headline == "海边见" && post.author.name == "小文")
    #expect(post.text == "骑了十公里。\n明天继续。")
    draft.title = ""
    draft.cover = nil
    let note = try #require(draft.preview(by: author, in: .community))
    #expect(note.scope == .community)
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
