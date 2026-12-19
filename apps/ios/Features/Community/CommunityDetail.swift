import SwiftUI

struct CommunityDetail: View {
    let post: CommunityPost
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var writing = false
    @State private var added: UUID?
    private var following: Bool { session.followedAuthors.contains(post.author) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    StoryContent(post: post)
                    Divider()
                    VStack(alignment: .leading, spacing: 20) {
                        Text("评论 \(post.comments.count)").font(.title3.bold())
                            .id("comments")
                        if post.comments.isEmpty {
                            Text("暂无评论").foregroundStyle(Palette.muted)
                        }
                        ForEach(post.comments) { comment in
                            HStack(alignment: .top, spacing: 10) {
                                PostAvatar(author: comment.author, size: 36)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(comment.author.name).font(.subheadline.bold())
                                    Text(comment.text).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .id(comment.id)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                actions { proxy.scrollTo("comments", anchor: .top) }
            }
            .sheet(isPresented: $writing, onDismiss: {
                if let added {
                    proxy.scrollTo(added, anchor: .bottom)
                    self.added = nil
                }
            }) {
                CommentComposer { input in
                    added = post.addComment(input, by: PostAuthor(session.nickname))?.id
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    PostAvatar(author: post.author, size: 32)
                    Text(post.author.name).font(.headline).lineLimit(1)
                }
            }
            if !post.author.isLocal {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if following { session.followedAuthors.remove(post.author) }
                        else { session.followedAuthors.insert(post.author) }
                    } label: {
                        if size >= .xxLarge {
                            Image(systemName: following ? "person.badge.minus" : "person.badge.plus")
                        } else {
                            Text(following ? "已关注" : "关注")
                        }
                    }
                    .accessibilityIdentifier("followAuthor")
                    .accessibilityLabel(following ? "取消关注" : "关注作者")
                    .accessibilityAddTraits(following ? .isSelected : [])
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("动态选项", systemImage: "ellipsis") {
                    Button("隐藏这条动态", systemImage: "eye.slash") {
                        dismiss()
                        session.posts.removeAll { $0.id == post.id }
                    }
                }
                .accessibilityIdentifier("postOptions")
            }
        }
    }

    private func actions(jumpToComments: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button { writing = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "pencil")
                    if !size.isAccessibilitySize { Text("写评论") }
                }
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("写评论")
            .accessibilityIdentifier("writeComment")

            PostLike(post: post, showCount: !size.isAccessibilitySize)
            Button(action: jumpToComments) {
                HStack(spacing: 5) {
                    Image(systemName: "bubble.right")
                    if !size.isAccessibilitySize { Text("\(post.comments.count)") }
                }
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("查看 \(post.comments.count) 条评论")
            Button { post.bookmarked.toggle() } label: {
                Image(systemName: post.bookmarked ? "bookmark.fill" : "bookmark")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("bookmark." + post.id)
            .accessibilityLabel(post.bookmarked ? "取消收藏" : "收藏")
            .accessibilityAddTraits(post.bookmarked ? .isSelected : [])
        }
        .font(size.isAccessibilitySize ? .system(size: 24, weight: .medium) : .body.weight(.medium))
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .actionSurface()
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

struct StoryContent: View {
    let post: CommunityPost

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let cover = post.cover {
                PostPhoto(cover: cover).clipShape(.rect(cornerRadius: 16))
            }
            if !post.title.isEmpty {
                Text(post.title).font(.title2.bold())
            }
            Text(post.text)
                .font(.body)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("detail." + post.id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CommentComposer: View {
    let add: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("写评论", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                } footer: {
                    Text("仅本次打开可见，不会发送到网络。")
                }
            }
            .navigationTitle("写评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        add(text)
                        dismiss()
                    }
                    .accessibilityIdentifier("submitComment")
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
