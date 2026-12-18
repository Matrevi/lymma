import MotionKit
import PhotosUI
import SwiftUI

/// 朋友圈：自己和好友的动态（文字、图片、训练摘要、标准动作），点赞、评论。
struct FeedView: View {
    @EnvironmentObject private var community: CommunityStore
    @State private var composing = false

    var body: some View {
        NavigationStack {
            CommunityGate(title: "朋友圈") {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if community.feed.isEmpty {
                            ContentUnavailableView {
                                Label("还没有动态", systemImage: "person.2")
                            } description: {
                                Text(community.friends.isEmpty ? "发一条动态，或在「我的」用好友码添加好友。" : "发一条动态吧。")
                            } actions: {
                                Button("发动态") { composing = true }.buttonStyle(.borderedProminent)
                            }
                            .padding(.top, 60)
                        }
                        ForEach(community.feed) { p in
                            PostCard(post: p)
                                .onAppear {
                                    if p.id == community.feed.last?.id, !community.feedEnded {
                                        Task { await community.loadFeed(more: true) }
                                    }
                                }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 24)
                }
                .background(Color(.systemGroupedBackground))
                .refreshable { await community.loadFeed() }
                .toolbar {
                    Button { composing = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("发动态")
                }
            }
            .navigationTitle("朋友圈")
            .sheet(isPresented: $composing) { ComposePostView(workout: nil) }
        }
    }
}

struct PostCard: View {
    @EnvironmentObject private var community: CommunityStore
    let post: Post
    @State private var commenting = false
    @State private var comment = ""
    @State private var confirmDelete = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(post.author.avatarText).font(.title2)
                    .frame(width: 42, height: 42)
                    .background(Color(.tertiarySystemGroupedBackground), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(post.author.name).font(.headline)
                    Text(Fmt.ago(post.createdAt)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if post.mine {
                    Menu {
                        Button("删除", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis").padding(8) }
                        .foregroundStyle(.secondary)
                }
            }

            if !post.text.isEmpty {
                Text(post.text).font(.body).fixedSize(horizontal: false, vertical: true)
            }
            if !post.images.isEmpty { imageGrid }
            if let w = post.workout { WorkoutCard(workout: w) }
            if let s = post.standard {
                NavigationLink { StandardDetailView(standardId: s.id, fallback: s) } label: {
                    StandardRow(standard: s)
                        .padding(10)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
                .foregroundStyle(.primary)
            }

            HStack(spacing: 18) {
                Button {
                    Task { await community.toggleLike(post) }
                } label: {
                    Label("\(post.likes.count)", systemImage: post.liked ? "heart.fill" : "heart")
                        .foregroundStyle(post.liked ? .red : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .sensoryFeedback(.impact(weight: .light), trigger: post.liked)
                Button { commenting.toggle(); focused = commenting } label: {
                    Label("\(post.comments.count)", systemImage: "bubble.right").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.callout.monospacedDigit())
            .buttonStyle(.plain)

            if !post.likes.isEmpty || !post.comments.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if !post.likes.isEmpty {
                        Label(post.likes.map(\.name).joined(separator: "、"), systemImage: "heart")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(post.comments) { c in
                        (Text(c.user.name + "：").bold() + Text(c.text)).font(.callout)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }

            if commenting {
                HStack {
                    TextField("写评论…", text: $comment).focused($focused).submitLabel(.send)
                        .onSubmit(sendComment)
                    Button("发送", action: sendComment).disabled(comment.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(10)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .confirmationDialog("删除这条动态？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) { Task { await community.deletePost(post) } }
        }
    }

    private func sendComment() {
        let t = comment.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        Task {
            if await community.comment(post, text: t) { comment = ""; commenting = false }
        }
    }

    private var imageGrid: some View {
        let n = post.images.count
        let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: n == 1 ? 1 : n == 2 || n == 4 ? 2 : 3)
        return LazyVGrid(columns: cols, spacing: 4) {
            ForEach(post.images, id: \.self) { path in
                Color.clear
                    .aspectRatio(n == 1 ? 4.0 / 3.0 : 1, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: community.mediaURL(path)) { phase in
                            switch phase {
                            case .success(let img): img.resizable().scaledToFill()
                            case .failure: Image(systemName: "photo").foregroundStyle(.secondary)
                            default: ProgressView()
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

/// 训练摘要卡片（健身：组 / 次 / 行程 / 爆发；跑步：距离 / 配速）。
struct WorkoutCard: View {
    let workout: WorkoutSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: workout.kind == "route" ? "figure.run" : "dumbbell.fill")
                .font(.title2).foregroundStyle(.orange)
                .frame(width: 44, height: 44)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(workout.title).font(.subheadline.bold())
                Text(items.joined(separator: " · ")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var items: [String] {
        var a = [Fmt.duration(workout.duration)]
        if workout.kind == "route" {
            if let d = workout.distance { a.append("\(Fmt.km(d)) 公里") }
            if let p = workout.pace { a.append("配速 \(RouteAnalyzer.formatPace(p))") }
        } else {
            if let s = workout.sets, let r = workout.reps { a.append("\(s) 组 \(r) 次") }
            if let h = workout.handTravel, h > 0 { a.append("行程 \(Fmt.f1(h)) m") }
            if let e = workout.peakExplosiveness, e > 0 { a.append("爆发 \(Int(e))") }
        }
        if let hr = workout.avgHr { a.append("心率 \(Int(hr))") }
        if let k = workout.kcal, k > 0 { a.append("\(Int(k)) 千卡") }
        return a
    }
}

/// 发动态：文字 + 最多 9 张图片 + 可附带训练摘要。
struct ComposePostView: View {
    @EnvironmentObject private var community: CommunityStore
    @Environment(\.dismiss) private var dismiss
    let workout: WorkoutSummary?

    @State private var text = ""
    @State private var picks: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var attachWorkout = true
    @State private var sending = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(workout == nil ? "分享训练心得…" : "说点什么…", text: $text, axis: .vertical)
                        .lineLimit(4...10)
                }
                Section {
                    if !images.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(images.enumerated()), id: \.offset) { i, img in
                                    Image(uiImage: img).resizable().scaledToFill()
                                        .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(alignment: .topTrailing) {
                                            Button {
                                                images.remove(at: i)
                                                if i < picks.count { picks.remove(at: i) }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                                    .foregroundStyle(.white, .black.opacity(0.5))
                                            }
                                            .padding(3)
                                            .accessibilityLabel("移除第 \(i + 1) 张图片")
                                        }
                                }
                            }
                        }
                    }
                    PhotosPicker(selection: $picks, maxSelectionCount: 9, matching: .images) {
                        Label(images.isEmpty ? "添加图片" : "重新选择图片（\(images.count)/9）", systemImage: "photo.on.rectangle")
                    }
                }
                if let workout {
                    Section {
                        Toggle("附带训练摘要", isOn: $attachWorkout)
                        if attachWorkout { WorkoutCard(workout: workout).listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)) }
                    }
                }
            }
            .navigationTitle("发动态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending { ProgressView() } else {
                        Button("发布") {
                            Task {
                                sending = true
                                let ok = await community.publish(text: text.trimmingCharacters(in: .whitespacesAndNewlines), images: images,
                                                                 workout: attachWorkout ? workout : nil, standardId: nil)
                                sending = false
                                if ok { dismiss() }
                            }
                        }
                        .disabled(!community.isReady || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty && (workout == nil || !attachWorkout)))
                    }
                }
            }
            .onChange(of: picks) { _, items in
                Task {
                    var out: [UIImage] = []
                    for it in items {
                        if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { out.append(img) }
                    }
                    images = out
                }
            }
            .overlay {
                if !community.isReady {
                    ContentUnavailableView("先连接服务器", systemImage: "server.rack", description: Text("到「我的」连接 Mac 服务器并创建账号。"))
                        .background(.background)
                }
            }
        }
    }
}
