import SwiftUI
import UserNotifications
#if DEBUG
import SafariServices
#endif

@main
struct PhoneApp: App {
    private let data: PhoneData
    @State private var account: PhoneAccount
    @State private var launch: PhoneLaunch

    init() {
        let sequence = PhoneLaunch()
        _launch = State(initialValue: sequence)
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let review = args.contains("-test-review")
        let journalID = args.firstIndex(of: "-test-journal").flatMap { index in
            args.indices.contains(index + 1) ? UUID(uuidString: args[index + 1]) : nil
        }
        if let id = journalID ?? (review ? UUID() : nil) {
            let namespace = "lymma.isolated." + id.uuidString
            let isolated = PhoneAccount(vault: AccountKeychain(service: namespace),
                                        defaults: UserDefaults(suiteName: namespace)!)
            if args.contains("-test-signed-in") { isolated.useIsolatedFixture(id) }
            if !args.contains("-test-brand-launch") { sequence.finish() }
            _account = State(initialValue: isolated)
            data = review ? .review : .isolated(id, preview: args.contains("-preview-content"))
            return
        }
        #endif
        UNUserNotificationCenter.current().delegate = MochiReminderLink.shared
        data = .device
        _account = State(initialValue: PhoneAccount())
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if case .review = data, ProcessInfo.processInfo.arguments.contains("-test-network") {
                NetworkReview()
            } else if case .review = data, ShowcaseProbe.id != nil {
                ShowcaseProbe()
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        PhoneAccess(account: account, launch: launch, data: data)
    }
}

#if DEBUG
/// 独立启动方案，不读取本机账号和日记，登录由系统浏览器处理。
private struct NetworkReview: View {
    @State private var showingSite = false
    @State private var controller = PairedCloudRehearsal()
    @State private var run: String?
    @State private var status = "在配对手表上打开 Debug 版 Lymma，保持在首页。"
    @State private var task: Task<Void, Never>?
    @State private var completed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("打开私有站点", systemImage: "network") { showingSite = true }
                } footer: {
                    Text("使用本人的 AtomHouse 账号登录，可与队友互动或验证合成数据。")
                }
                Section {
                    Label("手表模拟训练", systemImage: "applewatch")
                    if let run {
                        Text("徒手深蹲 · 0 → 4 → 8 次")
                        Text(run).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                    if !completed {
                        Button(run == nil ? "接收手表样本" : "发送样本并打开确认页", action: start)
                    }
                } footer: {
                    Text(status)
                }
            }
            .disabled(task != nil)
            .navigationTitle("Lymma 联测")
        }
        .fullScreenCover(isPresented: $showingSite) { Site().ignoresSafeArea() }
    }

    private func start() {
        guard task == nil else { return }
        task = Task {
            defer { task = nil }
            do {
                if run == nil {
                    status = "等待手表回复…"
                    let sample = try await controller.receive(folder: FileManager.default.temporaryDirectory)
                    run = sample.run
                    status = "尚未上传。发送后请在官方页面登录，核对批号并确认写入。"
                } else {
                    status = "请在页面核对结果后点「返回 Lymma」。"
                    if try await controller.send(to: .link) == .sent {
                        completed = true
                        status = "收到匹配的云端联测回执。"
                        await controller.close()
                    } else {
                        status = "回执未通过核对。请保留批号，核对云端记录。"
                    }
                }
            } catch {
                status = run == nil ? "未收到样本，请确认手表已配对且应用在前台。" :
                    "未收到回执。请用同一账号和批号重试。"
            }
        }
    }

    private struct Site: UIViewControllerRepresentable {
        @Environment(\.dismiss) private var dismiss

        func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

        func makeUIViewController(context: Context) -> SFSafariViewController {
            let site = URL(string: "https://\(PairedReplay.Site.link.host)/")!
            let browser = SFSafariViewController(url: site)
            browser.delegate = context.coordinator
            return browser
        }

        func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

        @MainActor final class Coordinator: NSObject, SFSafariViewControllerDelegate {
            let dismiss: DismissAction
            init(dismiss: DismissAction) { self.dismiss = dismiss }
            nonisolated func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
                Task { @MainActor in dismiss() }
            }
        }
    }
}
#endif

private struct PhoneAccess: View {
    let account: PhoneAccount
    let launch: PhoneLaunch
    let data: PhoneData
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            switch account.state {
            case .checking:
                Palette.homeCanvas.ignoresSafeArea()
            case .unavailable:
                ContentUnavailableView {
                    Label("暂时无法读取登录信息", systemImage: "lock")
                } description: {
                    Text("请解锁 iPhone 后重试。")
                } actions: {
                    Button("重试") { Task { await account.restore() } }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
            case .signedOut:
                AccountScreen(identity: nil)
                    .environment(account)
                    .onAppear { launch.finish() }
            case .signedIn(let session):
                SignedInPhone(account: account, launch: launch, data: data, session: session)
                    .id(session.id)
            }
        }
        .task { await account.restore() }
        .onChange(of: phase) {
            guard phase == .active else { return }
            Task {
                if account.state == .unavailable { await account.restore() }
                await account.expireIfNeeded()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await account.expireIfNeeded() }
        }
        .task(id: account.session?.id) {
            guard let session = account.session else { return }
            do { try await Task.sleep(for: .seconds(max(0, session.expires.timeIntervalSinceNow))) }
            catch { return }
            await account.expireIfNeeded()
        }
    }
}

/// 一次登录只有一份业务状态，品牌片、前后台切换和页面刷新都不会替换它。
private struct SignedInPhone: View {
    let account: PhoneAccount
    let launch: PhoneLaunch
    let data: PhoneData
    let session: PhoneSession
    @State private var content: PhoneContent?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if let content {
            PhoneEntry(launch: launch, appearance: content.session.preferences.appearance) { ready in
                PhoneRoot(content: content, account: account, ready: ready)
            }
            .task {
                if let runtime = content.runtime {
                    await account.startWatch(runtime, for: session.id)
                }
            }
            .onChange(of: phase, initial: true) { _, phase in
                content.runtime?.phoneLink?.updateForegroundGateImmediately(phase == .active)
            }
        } else {
            Palette.homeCanvas.ignoresSafeArea()
                .onAppear { content = data.content(for: session) }
        }
    }
}

enum PhoneData {
    case device
    #if DEBUG
    case isolated(UUID, preview: Bool)
    case review
    #endif

    @MainActor func content(for session: PhoneSession) -> PhoneContent {
        let id = session.accountID.uuidString
        switch self {
        case .device:
            let folder = URL.applicationSupportDirectory.appending(path: "Accounts").appending(path: id)
            let preferences = UserDefaults(suiteName: "lymma.account." + id)
            let cloud = Self.resolvedCloudConfiguration(for: session.identity)
            let runtime = PhoneWatchRuntime.live(folder: folder, issued: session.issued, cloud: cloud)
            let frontend = FrontendSession(defaults: preferences,
                                           conversationFolder: folder,
                                           personalAgent: runtime.personalAgent,
                                           planStore: runtime.planStore,
                                           nutritionStore: runtime.nutritionStore)
            #if DEBUG
            if session.identity.isBuiltIn {
                frontend.nickname = session.identity.name
                BuiltInCommunity.load(into: frontend, defaults: preferences)
            }
            #endif
            return PhoneContent(journal: runtime.journal,
                                session: frontend,
                                space: PersonalSpace(directory: folder.appending(path: "Profile")),
                                runtime: runtime)
        #if DEBUG
        case .isolated(let suite, let preview):
            if session.identity == .demo { return .demo(preferences: PhonePreferences()) }
            let folder = URL.temporaryDirectory.appending(path: suite.uuidString).appending(path: id)
            return PhoneContent(journal: LocalJournal(folder: folder),
                                session: FrontendSession(previewContent: preview, conversationFolder: preview ? nil : folder),
                                space: PersonalSpace(), syntheticCounter: SyntheticPoseSource.testCounter)
        case .review:
            return PhoneContent(journal: JournalStub(), session: FrontendSession(), space: PersonalSpace(),
                                syntheticCounter: SyntheticPoseSource.testCounter)
        #endif
        }
    }

    static func resolvedCloudConfiguration(for identity: PhoneIdentity) -> PhoneCloudConfiguration {
        if identity.isBuiltIn { return .offline }
        let env = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        let info = Bundle.main.infoDictionary

        func resolveURL(envKey: String, defaultsKey: String, plistKey: String) -> URL? {
            let candidates = [
                env[envKey],
                defaults.string(forKey: defaultsKey),
                info?[plistKey] as? String
            ]
            for raw in candidates {
                let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil {
                    return url
                }
            }
            return nil
        }

        let communityURL = resolveURL(
            envKey: "LYMMA_COMMUNITY_URL",
            defaultsKey: "lymma.cloud.communityURL",
            plistKey: "LymmaCommunityBaseURL"
        )
        let inferenceURL = resolveURL(
            envKey: "LYMMA_INFERENCE_URL",
            defaultsKey: "lymma.cloud.inferenceURL",
            plistKey: "LymmaInferenceBaseURL"
        )
        return PhoneCloudConfiguration(communityBaseURL: communityURL, inferenceBaseURL: inferenceURL)
    }
}
