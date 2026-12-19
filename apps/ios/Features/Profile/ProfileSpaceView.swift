import SwiftUI

struct DefaultProfileImage: View {
    var body: some View {
        Circle()
            .fill(Color(uiColor: .systemGray5))
            .overlay {
                Image(systemName: "person.fill").resizable().scaledToFit()
                    .foregroundStyle(.secondary)
                    .scaleEffect(0.5)
            }
            .accessibilityHidden(true)
    }
}

struct ProfileAvatar: View {
    let size: CGFloat
    var useDefault = false
    @Environment(PersonalSpace.self) private var space

    var body: some View {
        Group {
            if !useDefault, let avatar = space.avatar {
                Image(uiImage: avatar).resizable().scaledToFill()
            } else {
                DefaultProfileImage()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

struct ProfileSpaceView: View {
    @Environment(PhoneAccount.self) private var account
    @Environment(PersonalSpace.self) private var space
    @Environment(FrontendSession.self) private var session
    @Environment(\.profileBadges) private var badges
    @Environment(\.dynamicTypeSize) private var size
    @State private var editingSignature = false
    @State private var editingDisplay = false
    @State private var selected: ProfileBadge?

    private var shown: [ProfileBadge] { badges.featured(for: session.badgeDisplay) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.aspectRatio(ProfileImageKind.cover.aspect, contentMode: .fit)
                    .overlay {
                        if !account.isGuest, let cover = space.cover {
                            Image(uiImage: cover).resizable().scaledToFill()
                        } else {
                            Image("lymma-space-cover").resizable().scaledToFill()
                        }
                    }
                    .clipped()
                    .accessibilityHidden(true)
                identity.padding(.top, -64)
                Divider().padding(.horizontal, 20).padding(.vertical, 30)
                showcase.padding(.horizontal, 20)
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: .top)
        .background(Color(uiColor: .systemBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !account.isGuest {
                ToolbarItem(placement: .topBarTrailing) {
                    ProfilePhotoButton(kind: .cover) {
                        Label("更改封面", systemImage: "photo")
                    }
                    .accessibilityIdentifier("spaceCover")
                }
            }
        }
        .sheet(isPresented: $editingSignature) { SignatureEditor(text: space.signature) }
        .sheet(isPresented: $editingDisplay) {
            BadgeDisplayEditor(badges: badges, display: session.badgeDisplay) {
                session.badgeDisplay = $0
            }
        }
        .sheet(item: $selected) { badge in
            BadgeDetail(badge: badge, earned: true, progress: [])
        }
    }

    private var identity: some View {
        let guest = account.isGuest
        let avatar = ProfileAvatar(size: 128, useDefault: guest)
            .overlay { Circle().strokeBorder(Color(uiColor: .systemBackground), lineWidth: 3) }
            .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
            .contentShape(Circle())
        return VStack(spacing: 6) {
            Group {
                if guest {
                    Button { account.presenting = true } label: { avatar }
                        .accessibilityLabel("未登录，登录 Lymma")
                } else {
                    ProfilePhotoButton(kind: .avatar) { avatar }
                        .accessibilityLabel("查看头像")
                        .accessibilityIdentifier("spaceAvatar")
                }
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
            Text(guest ? "未登录" : (session.nickname.isEmpty ? "我" : session.nickname))
                .font(.title.bold()).accessibilityAddTraits(.isHeader)
            if guest {
                Button("登录 Lymma") { account.presenting = true }
                    .font(.body.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("profileAccount")
            } else {
                Button { editingSignature = true } label: {
                    HStack(spacing: 8) {
                        Text(space.signature.isEmpty ? "添加签名" : space.signature)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "pencil").font(.callout)
                    }
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑签名")
                .accessibilityValue(space.signature)
                .accessibilityIdentifier("spaceSignature")
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
    }

    private var showcase: some View {
        let singleColumn = size >= .xxLarge
        let layout = singleColumn ? AnyLayout(VStackLayout(spacing: 22)) : AnyLayout(HStackLayout(spacing: 4))
        let order = !singleColumn && shown.count == 3 ? [shown[1], shown[0], shown[2]] : shown
        return VStack(spacing: 26) {
            SectionHeading(title: "我的徽章") {
                Button { editingDisplay = true } label: {
                    Text("展示").font(.headline).padding(.horizontal, 18)
                        .frame(minHeight: 44).actionSurface(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("spaceBadgeDisplay")
            }
            if order.isEmpty {
                Image(systemName: "medal").font(.largeTitle).foregroundStyle(.secondary)
                    .accessibilityLabel("暂未展示徽章")
            } else {
                layout {
                    ForEach(order) { badge in
                        let main = badge == shown.first
                        Button { selected = badge } label: {
                            VStack(spacing: 12) {
                                BadgeArt(badge: badge, earned: true).frame(maxWidth: 144)
                                    .scaleEffect(main || singleColumn ? 1 : 0.84)
                                Text(badge.title).font(.callout.weight(main ? .bold : .medium))
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: 150)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("spaceBadge-\(badge.id)")
                        .accessibilityLabel("\(badge.title)，\(badge.stars) 星")
                        .accessibilitySortPriority(main ? 1 : 0)
                    }
                }
            }
        }
    }
}

private struct SignatureEditor: View {
    @Environment(PersonalSpace.self) private var space
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State var text: String
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("写下你的签名", text: $text, axis: .vertical)
                        .lineLimit(3...6).focused($focused)
                        .accessibilityIdentifier("signatureText")
                        .onChange(of: text) { _, value in
                            text = String(value.prefix(PersonalSpace.signatureLimit))
                        }
                } footer: {
                    Text("\(text.count)/\(PersonalSpace.signatureLimit)").monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .navigationTitle("编辑签名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("cancelSignature")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") {
                        do {
                            try space.setSignature(text)
                            dismiss()
                        } catch { failed = true }
                    }
                    .accessibilityIdentifier("applySignature")
                }
            }
            .onAppear { focused = true }
            .alert("无法保存签名", isPresented: $failed) {
                Button("好", role: .cancel) {}
            } message: { Text("请稍后重试。") }
        }
        .presentationDetents([.medium, .large])
    }
}
