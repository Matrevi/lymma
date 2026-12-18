import SwiftUI

@MainActor @Observable
final class CommunityPost: Identifiable {
    let id: String
    let name: String
    let avatar: Exercise
    let text: String
    let photo: Bool
    let discovery: Bool
    let likes: Int
    var comments: [String] = []
    var liked = false
    var bookmarked = false

    init(id: String, name: String, avatar: Exercise, text: String, photo: Bool = false,
         discovery: Bool = false, likes: Int = 0, comments: [String] = []) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.text = text
        self.photo = photo
        self.discovery = discovery
        self.likes = likes
        self.comments = comments
    }

    static var samples: [CommunityPost] { [
        CommunityPost(id: "studio", name: "阿南", avatar: .curl, text: "今天换个地方练腿。", photo: true,
                      likes: 12, comments: ["好喜欢这里的阳光。", "明早见！", "这块垫子不错。"]),
        CommunityPost(id: "morning", name: "小禾", avatar: .raise, text: "明天一起练背吗？", likes: 5),
        CommunityPost(id: "library", name: "阿南", avatar: .curl, text: "我的居家训练角，一副哑铃和一张垫子就够了。",
                      photo: true, discovery: true, likes: 8),
        CommunityPost(id: "routine", name: "小禾", avatar: .raise, text: "把常练的动作加入计划车，下次开练就不用重新找了。",
                      discovery: true, likes: 6)
    ] }
}

struct CommunityView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var discover = false
    @State private var composing = false
    @State private var bookmarksOnly = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeading(title: "社群") {
                    Button { composing = true } label: {
                        Image(systemName: "plus").font(.title3.weight(.medium))
                            .frame(width: 44, height: 44).foregroundStyle(Palette.ink)
                            .background(Palette.sun, in: Circle())
                    }.accessibilityLabel("撰写小队动态").accessibilityIdentifier("newPost")
                }
                HStack(spacing: 14) {
                    Picker("内容范围", selection: $discover) {
                        Text("小队").tag(false)
                        Text("发现").tag(true)
                    }.adaptiveSegments(size).frame(maxWidth: 220, alignment: .leading)
                    Spacer()
                    Button { bookmarksOnly.toggle() } label: {
                        Image(systemName: bookmarksOnly ? "bookmark.fill" : "bookmark")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(bookmarksOnly ? "查看全部" : "只看收藏")
                }
                Divider()
                if !session.posts.contains(where: { $0.discovery == discover && (!bookmarksOnly || $0.bookmarked) }) {
                    ContentUnavailableView(bookmarksOnly ? "暂无收藏" : "暂无动态", systemImage: "text.bubble")
                }
                ForEach(session.posts) { post in
                    if post.discovery == discover && (!bookmarksOnly || post.bookmarked) {
                        let id = post.id
                        CommunityRow(post: post) {
                            session.posts.removeAll { $0.id == id }
                        }
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .sheet(isPresented: $composing) {
            Composer { text in
                session.posts.insert(CommunityPost(id: UUID().uuidString, name: session.nickname,
                    avatar: .squat, text: text), at: 0)
                discover = false
                bookmarksOnly = false
            }
        }
    }
}

private struct CommunityRow: View {
    let post: CommunityPost
    let hide: () -> Void
    @State private var commentsOpen = false
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ExercisePhoto(exercise: post.avatar, portrait: true)
                    .frame(width: 48, height: 48).clipShape(Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(post.name).font(.headline)
                    Text(post.discovery ? "发现 · 示例" : "晨练小队 · 示例")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                Spacer()
                Menu {
                    Button("隐藏这条示例", systemImage: "eye.slash", action: hide)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }.accessibilityLabel("动态选项")
            }
            Text(post.text).font(.body)
            if post.photo {
                Image("lymma-studio").resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 18))
                    .accessibilityLabel("阳光下的哑铃和黄色瑜伽垫")
            }
            HStack(spacing: 24) {
                Button {
                    post.liked.toggle()
                } label: {
                    Label("\(post.likes + (post.liked ? 1 : 0))", systemImage: post.liked ? "heart.fill" : "heart")
                        .frame(minWidth: 54, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("like." + post.id)
                .accessibilityLabel(post.liked ? "取消点赞" : "点赞")
                .accessibilityValue("\(post.likes + (post.liked ? 1 : 0)) 个赞")
                .accessibilityAddTraits(post.liked ? .isSelected : [])
                Button { commentsOpen = true } label: {
                    Label("\(post.comments.count)", systemImage: "bubble.right")
                        .frame(minWidth: 54, minHeight: 44).contentShape(Rectangle())
                }.accessibilityLabel("评论 \(post.comments.count) 条")
                Spacer()
                Button { post.bookmarked.toggle() } label: {
                    Image(systemName: post.bookmarked ? "bookmark.fill" : "bookmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(post.bookmarked ? "取消收藏" : "收藏")
            }.buttonStyle(.plain)
        }
        .sheet(isPresented: $commentsOpen) {
            NavigationStack {
                List {
                    Section("仅本次预览可见，不会发到网络") {
                        ForEach(Array(post.comments.enumerated()), id: \.offset) { _, comment in Text(comment) }
                    }
                    TextField("写下评论", text: $text, axis: .vertical)
                    Button("添加到预览") {
                        post.comments.append(text)
                        text = ""
                    }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .navigationTitle("评论").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { commentsOpen = false } }
            }
        }
    }
}

private struct Composer: View {
    let add: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var preview = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if preview {
                        Text(text)
                    } else {
                        TextField("分享今天的训练感受", text: $text, axis: .vertical)
                            .lineLimit(4...10)
                    }
                } footer: { Text("仅本次预览可见，不会联网或附加训练记录。") }
                Label("晨练小队 · 仅小队可见", systemImage: "person.2")
                Button(preview ? "添加到小队预览" : "预览内容") {
                    if preview { add(text); dismiss() } else { preview = true }
                }
                .buttonStyle(PrimaryAction())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            .navigationTitle(preview ? "发布预览" : "撰写动态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                if preview { ToolbarItem(placement: .primaryAction) { Button("修改") { preview = false } } }
            }
        }
    }
}
