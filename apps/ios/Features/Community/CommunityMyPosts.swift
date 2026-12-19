import SwiftUI

/// 本人发布过的全部帖子，包含私密帖。长按卡片可以修改可见范围。
struct MyPostsView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let mine = session.posts.filter { $0.author.isLocal }
        ScrollView {
            if mine.isEmpty {
                ContentUnavailableView("还没有发布过帖子", systemImage: "square.and.pencil",
                                       description: Text("点社交页右下角的加号发布第一条。"))
                    .padding(.top, 56)
            } else {
                CommunityGrid(singleColumn: session.preferences.singleColumn || size >= .xxLarge) {
                    ForEach(mine) { post in
                        CommunityCard(post: post)
                            .contextMenu {
                                Picker("谁可以看", selection: Binding(get: { post.visibility },
                                                                      set: { post.visibility = $0 })) {
                                    ForEach(PostVisibility.allCases, id: \.self) { option in
                                        Label(option.rawValue, systemImage: option.symbol).tag(option)
                                    }
                                }
                            }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle("我的帖子")
        .navigationBarTitleDisplayMode(.inline)
    }
}
