import SwiftUI

enum SettingsCategory: String {
    case general, appearance, training, meals, community, privacy, about

    var title: String {
        switch self {
        case .general: "通用"
        case .appearance: "界面与显示"
        case .training: "训练与计次"
        case .meals: "饮食偏好"
        case .community: "社群"
        case .privacy: "数据与隐私"
        case .about: "关于 Lymma"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "sun.max.fill"
        case .training: "dumbbell.fill"
        case .meals: "fork.knife"
        case .community: "person.2.fill"
        case .privacy: "checkmark.shield"
        case .about: "info.circle"
        }
    }
}

extension PhoneRoute {
    var isSettingsPage: Bool {
        switch self {
        case .settings, .preference: true
        default: false
        }
    }
}

private enum Installation {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
}

struct PreferencesView: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        List {
            Section {
                row(.general)
                row(.appearance, value: session.preferences.appearance.label)
            }
            Section {
                row(.training)
                row(.meals)
                row(.community, value: session.preferences.community.rawValue)
            }
            Section {
                row(.privacy)
                row(.about, value: Installation.version)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(20)
        .contentMargins(.top, 8, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Palette.homeCanvas)
        .navigationTitle("设置")
    }

    private func row(_ category: SettingsCategory, value: String = "") -> some View {
        let accent = category == .appearance
        return NavigationLink(value: PhoneRoute.preference(category)) {
            HStack(spacing: 12) {
                Image(systemName: category.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(accent ? Palette.amber : Color.primary)
                    .frame(width: 36, height: 36)
                    .background(accent ? Color(red: 1, green: 0.95, blue: 0.80)
                                : Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(category.title).font(.body.weight(.medium))
                Spacer(minLength: 0)
                if !value.isEmpty && size < .xxLarge {
                    Text(value).foregroundStyle(Palette.muted)
                }
            }
            .frame(minHeight: 44)
        }
        .accessibilityLabel(category.title)
        .accessibilityValue(value)
        .accessibilityIdentifier("settings." + category.rawValue)
    }
}

struct SettingsDetail: View {
    let category: SettingsCategory
    @Environment(FrontendSession.self) private var session
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var confirmingReset = false

    var body: some View {
        @Bindable var session = session
        Form {
            switch category {
            case .general:
                Section {
                    Picker("启动页面", selection: $session.preferences.startup) {
                        ForEach(PhonePage.allCases, id: \.self) { page in
                            Text(page.label).tag(page)
                        }
                    }
                } footer: { Text("下次启动 Lymma 时打开所选页面。") }
                Section {
                    Toggle("操作触感", isOn: $session.preferences.haptics)
                } footer: { Text("加入计划车或点赞时提供轻触反馈。") }
                Section {
                    Button("恢复默认偏好", role: .destructive) { confirmingReset = true }
                }
            case .appearance:
                Section {
                    AppearanceSelector(selection: $session.preferences.appearance)
                }
                Section("首页") {
                    Toggle("显示天气", isOn: $session.preferences.weather)
                        .accessibilityIdentifier("settings.weather")
                    Toggle("显示形象窗口", isOn: $session.preferences.character)
                        .accessibilityIdentifier("settings.character")
                }
            case .training:
                Section {
                    NavigationLink("训练目标", value: PhoneRoute.goals)
                }
                Section("相机计次") {
                    Picker("默认机位", selection: $session.preferences.frontCamera) {
                        Text("后置").tag(false)
                        Text("前置").tag(true)
                    }
                    Toggle("开始时静音", isOn: $session.preferences.startMuted)
                }
            case .meals:
                Section {
                    Stepper("默认 \(session.preferences.servings) 人份", value: $session.preferences.servings,
                            in: PhonePreferences.portionRange)
                }
                Section {
                    Toggle("排除大豆", isOn: $session.excludeSoy)
                    NavigationLink("更多饮食偏好") { MealFilters() }
                } footer: { Text("本次使用期间过滤推荐和排餐，已记录的餐食保留。") }
                Section { NavigationLink("饮食记录", value: PhoneRoute.meals) }
            case .community:
                Section("默认分区") {
                    Picker("默认分区", selection: $session.preferences.community) {
                        ForEach(CommunityScope.allCases, id: \.self) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }.pickerStyle(.inline).labelsHidden()
                }
                Section("帖子布局") {
                    Picker("帖子布局", selection: $session.preferences.singleColumn) {
                        Text("自动").tag(false)
                        Text("单列").tag(true)
                    }.pickerStyle(.inline).labelsHidden()
                }
            case .privacy:
                PrivacySections()
            case .about:
                Section {
                    LabeledContent("版本", value: Installation.version)
                    LabeledContent("构建号", value: Installation.build)
                } header: {
                    BrandLockup()
                        .frame(width: 186)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .accessibilityHidden(true)
                }
                Section("使用帮助") {
                    DisclosureGroup("如何修改每日消耗目标？") {
                        Text("打开「运动」右上角的周计划，在「训练目标」里修改每日大卡并保存。")
                    }
                    DisclosureGroup("在哪里查看训练记录？") {
                        Text("在「我的」打开「训练记录」。只有本人确认并保存的训练才会出现在这里。")
                    }
                    DisclosureGroup("如何更换界面外观？") {
                        Text("在设置里打开「界面与显示」，选择浅色、深色或跟随系统。")
                    }
                }
            }
        }
        .environment(\.defaultMinListRowHeight, 54)
        .contentMargins(.top, 8, for: .scrollContent)
        .toggleStyle(SwitchToggleStyle(tint: contrast == .increased ? Palette.amber : Palette.sun))
        .scrollContentBackground(.hidden)
        .background(Palette.homeCanvas)
        .navigationTitle(category.title)
        .alert("恢复默认偏好？", isPresented: $confirmingReset) {
            Button("取消", role: .cancel) {}
            Button("恢复", role: .destructive) { session.preferences = PhonePreferences() }
        } message: {
            Text("重置启动页面、外观、触感、计次、份数与社群偏好。训练目标、日记和饮食排除项会保留。")
        }
    }
}

private struct PrivacySections: View {
    @Environment(\.openURL) private var openURL
    @State private var cannotOpen = false

    var body: some View {
        Section {
            NavigationLink("查看与删除本机记录", value: PhoneRoute.history)
        } header: { Text("本机日记") } footer: {
            Text("确认保存后才写入日记。删除本机记录不会影响 Apple 健康。")
        }
        Section("数据使用") {
            Label("计次画面由应用生成，无需访问相机。", systemImage: "camera")
            Label("拍摄头像或餐食时才请求相机权限。", systemImage: "camera.viewfinder")
            Label("头像、封面和签名保存在本机，不会上传。", systemImage: "photo")
            Label("仅在点按“保存头像”时向相册添加图片。", systemImage: "square.and.arrow.down")
            Label("未接入 Apple 健康或私有备份。", systemImage: "lock")
            Label("社群动态、餐食和装扮仅在本次使用期间保留，不上传。", systemImage: "person.2")
        }
        Section {
            Button {
                guard let url = URL(string: UIApplication.openSettingsURLString) else {
                    cannotOpen = true
                    return
                }
                openURL(url) { opened in cannotOpen = !opened }
            } label: {
                HStack {
                    Text("前往系统设置")
                    Spacer()
                    Image(systemName: "arrow.up.right").accessibilityHidden(true)
                }
            }
            .alert("无法打开系统设置", isPresented: $cannotOpen) {
                Button("好", role: .cancel) {}
            } message: { Text("请在 iPhone 的「设置」中查找 Lymma。") }
        }
    }
}
