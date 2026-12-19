import SwiftUI

struct ProfileView: View {
    let records: [SavedSet]?
    let today: Date
    @Environment(FrontendSession.self) private var session
    #if DEBUG
    @Environment(PhoneAccount.self) private var account
    #endif
    @Environment(\.dynamicTypeSize) private var size
    @State private var editing = false
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                identity.padding(.horizontal, 4).padding(.bottom, 4)
                ProfileShowcase()
                TrainingYearView(records: records, today: today, profileDays: session.profileDays)
                menu
                #if DEBUG
                if case .email = account.identity, ProcessInfo.processInfo.arguments.contains("-test-training-rehearsal") {
                    NavigationLink {
                        CloudRehearsalView()
                    } label: {
                        Label("云端联测 · 仅模拟数据", systemImage: "applewatch.radiowaves.left.and.right")
                            .frame(minHeight: 44)
                    }
                }
                #endif
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: PhoneRoute.settings) {
                    Label("设置", systemImage: "gearshape")
                }
                .accessibilityIdentifier("profileSettings")
            }
        }
        .alert("编辑昵称", isPresented: $editing) {
            TextField("昵称", text: $name)
            Button("取消", role: .cancel) {}
            Button("确定") { session.nickname = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16)) }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { Text("仅本次使用，最多 16 个字。") }
    }

    private var identity: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            ProfilePhotoButton(kind: .avatar) {
                ProfileAvatar(size: 92)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看头像")
            .accessibilityIdentifier("profileIdentity")
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    name = session.nickname
                    editing = true
                } label: {
                    Text(session.nickname.isEmpty ? "设置昵称" : session.nickname).font(.title.bold())
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("profileNickname")
                .accessibilityHint("修改显示昵称")
                ProfileAccountLink()
            }
        }
    }

    private var menu: some View {
        VStack(spacing: 0) {
            link("我的空间", "person.crop.rectangle", .space).accessibilityIdentifier("profileSpace")
            link("我的帖子", "square.grid.2x2", .myPosts).accessibilityIdentifier("myPosts")
            link("训练记录", "calendar", .history).accessibilityIdentifier("profileHistory")
            link("我的计划", "square.stack.3d.up", .week)
            link("饮食记录", "fork.knife", .meals)
            link("角色装扮", "tshirt", .wardrobe)
            link("数据与隐私", "checkmark.shield", .privacy)
        }
        .padding(.horizontal, 16)
        .background(Palette.group, in: .rect(cornerRadius: 24))
    }

    private func link(_ title: String, _ symbol: String, _ route: PhoneRoute) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title3).frame(width: 28)
                Text(title).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
            }.frame(minHeight: 64).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if route != .privacy { Divider().padding(.leading, 42) }
        }
    }
}

private struct ProfileShowcase: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.profileBadges) private var badges
    @Environment(FrontendSession.self) private var session

    var body: some View {
        let preview = BadgeStack(badges: badges.featured(for: session.badgeDisplay))
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            CharacterPickerButton {
                window("我的形象", navigates: true) {
                    MochiStage { MochiPortrait() }.padding(.bottom, 6)
                }
            }
            .accessibilityLabel("我的形象")
            .accessibilityIdentifier("profileAvatarSlot")

            NavigationLink(value: PhoneRoute.badges) {
                window("我的徽章", navigates: true) {
                    preview.padding(.bottom, 8)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("我的徽章")
            .accessibilityValue("\(preview.description)，已获得 \(badges.earnedCount) 枚普通徽章，共 \(BadgeCollection.regular.count) 枚")
            .accessibilityHint("打开徽章库")
            .accessibilityIdentifier("profileBadges")
        }
    }

    private func window<Content: View>(_ title: String, navigates: Bool = false,
                                       @ViewBuilder content: () -> Content) -> some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Palette.group)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        Text(title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if navigates {
                            Image(systemName: "chevron.right").font(.subheadline.bold())
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 16)
                    content()
                }
            }
            .contentShape(Rectangle())
    }
}

struct OutfitPreview: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var selection = "经典黑"
    var body: some View {
        Form {
            Section {
                Image(systemName: "tshirt.fill").resizable().scaledToFit()
                    .foregroundStyle(selection == "经典黑" ? Palette.ink : Palette.sun)
                    .padding(32).frame(maxWidth: .infinity, maxHeight: 240)
                    .background(Color(white: 0.92)).accessibilityLabel(selection + "训练衫")
                Picker("试穿", selection: $selection) {
                    Text("经典黑").tag("经典黑")
                    Text("日光黄").tag("日光黄")
                }.adaptiveSegments(size)
            } footer: { Text("试穿仅本次可见，不会发布到社群。") }
            Button("使用这套装扮") { session.outfit = selection; dismiss() }
                .buttonStyle(PrimaryAction()).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
        .navigationTitle("角色装扮")
        .onAppear { selection = session.outfit }
    }
}

#if DEBUG
private struct CloudRehearsalView: View {
    @State private var controller = PairedCloudRehearsal()
    @State private var status = "请在手表上打开 Lymma，保持在首页。"
    @State private var ready = false
    @State private var sent = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        Form {
            Section {
                Label("模拟深蹲 · 8 次", systemImage: "figure.strengthtraining.traditional")
                Text("这次演练只使用手表生成的固定样本。不会读取你的训练记录或健康数据。")
                Text(status).foregroundStyle(.secondary).accessibilityIdentifier("rehearsalStatus")
            } header: { Text("预发布环境") }
            Section {
                Button(sent ? "已核对云端记录" : ready ? "确认上传模拟样本" : "接收手表样本") {
                    task = Task {
                        defer { task = nil }
                        do {
                            if ready {
                                status = "正在向 Lymma 测试服务提交并从云端读回…"
                                let result = try await controller.confirmNative()
                                switch result {
                                case .sent:
                                    sent = true
                                    status = "已从云端读回 1 组、8 次。演练编号 " + (controller.replay?.run ?? "")
                                case .waiting:
                                    status = "请确认 Mac 在线且在同一局域网，稍后重试同一样本。"
                                case .exhausted:
                                    status = "多次尝试未能核对。请检查测试服务，未确认保存成功。"
                                default:
                                    status = "未收到匹配记录，已停止上传。请保留演练编号。"
                                }
                            } else {
                                status = "等待手表回复…"
                                let data = try await controller.receive(folder: FileManager.default.temporaryDirectory)
                                ready = true
                                status = "收到 0、4、8 次三个阶段。演练编号 " + data.run
                            }
                        } catch NativeTrainingClient.Failure.pairing, NativeTrainingClient.Failure.login {
                            status = "本机测试配对缺失或已过期，请通过 Mac 更新联测配置。"
                        } catch {
                            status = ready ? "尚未核对成功。请检查局域网权限和 Mac 服务，再重试同一样本。" : "未收到演练样本。请确认手表在前台，并使用最新测试版。"
                        }
                    }
                }
                .disabled(task != nil || sent)
            } footer: {
                Text("手机和 Mac 需在同一局域网。确认后，Lymma 使用独立测试账号将模拟样本写入 AtomHouse。退出页面会结束本次联测。")
            }
        }
        .navigationTitle("云端联测")
        .onDisappear {
            task?.cancel()
            Task { await controller.close() }
        }
    }
}
#endif
