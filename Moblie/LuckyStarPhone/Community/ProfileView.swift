import SwiftUI

/// 根视图：训练 / 动作库 / 朋友圈 / 我的。
struct RootView: View {
    @EnvironmentObject private var community: CommunityStore
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $community.tab) {
            HomeView()
                .tabItem { Label("训练", systemImage: "applewatch") }.tag(0)
            ExerciseLibraryView()
                .tabItem { Label("动作库", systemImage: "dumbbell") }.tag(1)
            FeedView()
                .tabItem { Label("朋友圈", systemImage: "person.2") }.tag(2)
            ProfileView()
                .tabItem { Label("我的", systemImage: "person.crop.circle") }.tag(3)
        }
        .overlay(alignment: .top) { ToastView(text: $community.toast) }
        .task { await community.bootstrap() }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await community.bootstrap() } }
        }
    }
}

/// 顶部临时提示：2.5 秒后自动消失；VoiceOver 会读出。
struct ToastView: View {
    @Binding var text: String?
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let text {
                Text(text)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
                    .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: text)
        .onChange(of: text) { _, t in
            hideTask?.cancel()
            guard t != nil else { return }
            hideTask = Task {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { text = nil }
            }
        }
    }
}

/// 没连服务器 / 没账号时的占位。
struct CommunityGate<Content: View>: View {
    @EnvironmentObject private var community: CommunityStore
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        if community.isReady {
            content()
        } else {
            ContentUnavailableView {
                Label(community.serverURL == nil ? "还没有连接服务器" : "还没有账号", systemImage: "server.rack")
            } description: {
                Text("\(title)保存在你 Mac 上的 LuckyStar 服务器里。先到「我的」连接服务器并创建账号。")
            } actions: {
                Button("去连接") { community.tab = 3 }.buttonStyle(.borderedProminent)
            }
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var community: CommunityStore
    @StateObject private var discovery = ServerDiscovery()

    @State private var manual = ""
    @State private var connecting = false
    @State private var name = ""
    @State private var weight = ""
    @State private var height = ""
    @State private var friendCode = ""
    @State private var editing = false

    var body: some View {
        NavigationStack {
            Form {
                serverSection
                if community.serverURL != nil, case .online = community.status {
                    if let me = community.me { accountSection(me); friendsSection } else { registerSection }
                }
                if community.me != nil {
                    Section {
                        Button("在本机退出登录", role: .destructive) { community.logout() }
                    } footer: {
                        Text("只清除这台 iPhone 上的登录信息，服务器上的数据不会删除。")
                    }
                }
            }
            .navigationTitle("我的")
            .refreshable { await community.bootstrap() }
            .sheet(isPresented: $editing) { if let me = community.me { EditProfileView(user: me) } }
            .onAppear { if community.serverURL == nil || community.status != .checking { discovery.start() } }
            .onDisappear { discovery.stop() }
        }
    }

    // MARK: 服务器

    private var serverSection: some View {
        Section {
            HStack {
                statusIcon
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle).font(.headline)
                    Text(community.serverURL?.absoluteString ?? "未设置").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                if community.serverURL != nil {
                    Button { Task { await community.bootstrap() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                }
            }
            if case .offline(let msg) = community.status {
                Text(msg).font(.caption).foregroundStyle(.orange)
            }

            ForEach(discovery.found) { f in
                Button {
                    Task { connecting = true; _ = await community.connect(f.url); connecting = false }
                } label: {
                    HStack {
                        Image(systemName: "desktopcomputer")
                        VStack(alignment: .leading) {
                            Text("发现：\(f.name)")
                            Text(f.url.absoluteString).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if community.serverURL == f.url, case .online = community.status {
                            Image(systemName: "checkmark").foregroundStyle(.green)
                        } else {
                            Text("连接").foregroundStyle(.tint)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            if discovery.searching && discovery.found.isEmpty {
                HStack { ProgressView(); Text("正在局域网里查找 Mac 服务器…").foregroundStyle(.secondary) }
            }
            if let p = discovery.problem { Text(p).font(.caption).foregroundStyle(.orange) }

            HStack {
                TextField("手动输入，例如 192.168.1.10:8787", text: $manual)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(.callout.monospaced())
                Button("连接") {
                    guard let url = Self.normalize(manual) else { community.toast = "地址格式不对"; return }
                    Task { connecting = true; _ = await community.connect(url); connecting = false }
                }
                .disabled(manual.trimmingCharacters(in: .whitespaces).isEmpty || connecting)
            }
        } header: {
            Text("服务器（你的 Mac）")
        } footer: {
            Text("在 Mac 上运行 scripts/ls-server.sh start。iPhone 和 Mac 连同一个 Wi‑Fi（或同一个热点）时会自动出现在上面。")
        }
    }

    private var statusIcon: some View {
        let (sym, color): (String, Color) = switch community.status {
        case .online: ("checkmark.circle.fill", .green)
        case .checking: ("arrow.triangle.2.circlepath", .secondary)
        case .offline: ("exclamationmark.triangle.fill", .orange)
        case .none: ("server.rack", .secondary)
        }
        return Image(systemName: sym).foregroundStyle(color).font(.title2)
    }

    private var statusTitle: String {
        switch community.status {
        case .online(let v, let n): return "已连接 · 服务器 v\(v) · \(n) 个用户"
        case .checking: return "正在连接…"
        case .offline: return "连接不上"
        case .none: return "还没有连接服务器"
        }
    }

    static func normalize(_ s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), c.host?.isEmpty == false else { return nil }
        if c.port == nil { c.port = 8787 }
        c.path = ""
        return c.url
    }

    // MARK: 注册

    private var registerSection: some View {
        Section {
            TextField("昵称", text: $name)
            HStack { TextField("体重", text: $weight).keyboardType(.decimalPad); Text("kg").foregroundStyle(.secondary) }
            HStack { TextField("身高", text: $height).keyboardType(.decimalPad); Text("cm").foregroundStyle(.secondary) }
            Button("创建账号") {
                Task { await community.register(name: name.trimmingCharacters(in: .whitespaces), weight: Double(weight), height: Double(height)) }
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: {
            Text("创建账号")
        } footer: {
            Text("体重用于估算功率（W/kg）。账号保存在这台 Mac 服务器上，登录凭证保存在 iPhone 钥匙串里。")
        }
    }

    // MARK: 账号

    private func accountSection(_ me: CUser) -> some View {
        Section("我的资料") {
            HStack(spacing: 14) {
                Text(me.avatarText).font(.system(size: 40))
                    .frame(width: 60, height: 60)
                    .background(.background.secondary, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(me.name).font(.title3.bold())
                    if let bio = me.bio, !bio.isEmpty { Text(bio).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                Button("编辑") { editing = true }.buttonStyle(.bordered)
            }
            LabeledContent("体重", value: me.bodyWeightKg.map { "\(Fmt.kg($0)) kg" } ?? "未填写")
            LabeledContent("身高", value: me.heightCm.map { "\(Int($0)) cm" } ?? "未填写")
            if let g = me.gender, !g.isEmpty { LabeledContent("性别", value: g) }
            if let y = me.birthYear { LabeledContent("出生年份", value: "\(y)") }
            LabeledContent("器械动作", value: "\(community.exercises.count) 个")
            if let code = me.friendCode {
                HStack {
                    Text("我的好友码")
                    Spacer()
                    Text(code).font(.title3.monospaced().bold()).textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = code
                        community.toast = "已复制好友码"
                    } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private var friendsSection: some View {
        Section {
            HStack {
                TextField("输入好友码添加好友", text: $friendCode)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.body.monospaced())
                Button("添加") {
                    Task { if await community.addFriend(code: friendCode) { friendCode = "" } }
                }
                .disabled(friendCode.trimmingCharacters(in: .whitespaces).count < 4)
            }
            ForEach(community.friends) { f in
                NavigationLink { FriendProfileView(userId: f.id, fallback: f) } label: {
                    HStack {
                        Text(f.avatarText).font(.title2)
                        VStack(alignment: .leading) {
                            Text(f.name)
                            if let bio = f.bio, !bio.isEmpty { Text(bio).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .swipeActions {
                    Button("删除", role: .destructive) { Task { await community.removeFriend(f.id) } }
                }
            }
        } header: {
            Text("好友 · \(community.friends.count)")
        } footer: {
            Text("把好友码发给朋友，对方输入后你们就互为好友，可以看到彼此的朋友圈和器械动作。")
        }
    }
}

/// 编辑资料。
struct EditProfileView: View {
    @EnvironmentObject private var community: CommunityStore
    @Environment(\.dismiss) private var dismiss
    let user: CUser

    @State private var name = ""
    @State private var avatar = ""
    @State private var bio = ""
    @State private var gender = ""
    @State private var birthYear = ""
    @State private var weight = ""
    @State private var height = ""

    private let avatars = ["💪", "🏋️", "🏃", "🔥", "⭐️", "🦁", "🐯", "🐼", "🦊", "🐻", "🚀", "⚡️"]

    var body: some View {
        NavigationStack {
            Form {
                Section("头像") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(avatars, id: \.self) { a in
                            Text(a).font(.system(size: 30))
                                .frame(width: 46, height: 46)
                                .background(avatar == a ? Color.orange.opacity(0.25) : Color.clear, in: Circle())
                                .onTapGesture { avatar = a }
                                .accessibilityAddTraits(avatar == a ? .isSelected : [])
                        }
                    }
                }
                Section("基础信息") {
                    TextField("昵称", text: $name)
                    TextField("简介", text: $bio, axis: .vertical)
                    Picker("性别", selection: $gender) {
                        Text("不填").tag(""); Text("男").tag("男"); Text("女").tag("女")
                    }
                    TextField("出生年份", text: $birthYear).keyboardType(.numberPad)
                    HStack { TextField("体重", text: $weight).keyboardType(.decimalPad); Text("kg").foregroundStyle(.secondary) }
                    HStack { TextField("身高", text: $height).keyboardType(.decimalPad); Text("cm").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("编辑资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let fields: [String: Any] = [
                            "name": name, "avatar": avatar, "bio": bio, "gender": gender,
                            "birth_year": orNull(Int(birthYear)),
                            "body_weight_kg": orNull(Double(weight)),
                            "height_cm": orNull(Double(height)),
                        ]
                        Task { await community.updateProfile(fields); dismiss() }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                name = user.name; avatar = user.avatarText; bio = user.bio ?? ""; gender = user.gender ?? ""
                birthYear = user.birthYear.map(String.init) ?? ""
                weight = user.bodyWeightKg.map(Fmt.kg) ?? ""
                height = user.heightCm.map { String(Int($0)) } ?? ""
            }
        }
    }
}

/// 好友主页：资料 + 器械动作。
struct FriendProfileView: View {
    @EnvironmentObject private var community: CommunityStore
    let userId: String
    let fallback: CUser
    @State private var user: CUser?

    var body: some View {
        let u = user ?? fallback
        List {
            Section {
                HStack(spacing: 14) {
                    Text(u.avatarText).font(.system(size: 44))
                    VStack(alignment: .leading) {
                        Text(u.name).font(.title2.bold())
                        if let bio = u.bio, !bio.isEmpty { Text(bio).foregroundStyle(.secondary) }
                    }
                }
                if let w = u.bodyWeightKg { LabeledContent("体重", value: "\(Fmt.kg(w)) kg") }
            }
            if let ex = u.exercises {
                Section("器械动作 · \(ex.count)") {
                    if ex.isEmpty { Text("还没有添加").foregroundStyle(.secondary) }
                    ForEach(ex) { e in ExerciseRow(exercise: e) }
                }
            } else if user == nil {
                ProgressView()
            }
        }
        .navigationTitle(u.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { user = await community.user(userId) }
    }
}
