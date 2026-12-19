import SwiftUI
import TrainingCore

@MainActor
struct PhoneContent {
    let journal: any PhoneJournal
    let session: FrontendSession
    let space: PersonalSpace
    let reading = TabReading()
}

struct PhoneRoot: View {
    let ready: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var colors
    @State private var page: PhonePage
    @State private var homePath: [PhoneRoute] = []
    @State private var healthPath: [PhoneRoute] = []
    @State private var socialPath: [PhoneRoute] = []
    let content: PhoneContent
    private var session: FrontendSession { content.session }
    private var journal: any PhoneJournal { content.journal }
    @Bindable private var account: PhoneAccount
    @State private var records: [SavedSet]?
    @State private var today = Date.now
    @State private var lastSave: SavedSet?
    @State private var review: ReviewRequest?
    @State private var loadingDraft = false
    @State private var message: String?
    @State private var refreshID = UUID()
    @State private var deletion: SavedSet?

    init(content: PhoneContent, account: PhoneAccount, ready: Bool) {
        self.ready = ready
        self.account = account
        self.content = content
        _page = State(initialValue: content.session.preferences.startup)
    }

    private var progress: WeekProgress? {
        records.map { WeekProgress($0, on: today, goals: session.goals) }
    }

    private var tabs: some View {
        TabView(selection: $page) {
            Tab(PhonePage.home.label, systemImage: "dumbbell", value: .home) {
                stack(.home, $homePath)
            }
            Tab(PhonePage.health.label, systemImage: "heart", value: .health) {
                stack(.health, $healthPath)
            }
            Tab(PhonePage.community.label, systemImage: "person.2", value: .community) {
                stack(.community, $socialPath)
            }
        }
        .environment(session)
        .environment(session.communityChat)
        .environment(\.profileBadges, session.previewContent ? .preview : .empty)
        .environment(content.space)
        .environment(account)
        .fullScreenCover(isPresented: $account.presenting) {
            if let identity = account.identity {
                AccountScreen(identity: identity)
                    .environment(account)
                    .preferredColorScheme(session.preferences.appearance.scheme)
            }
        }
        .preferredColorScheme(session.preferences.appearance.scheme)
        .sensoryFeedback(.selection, trigger: session.cart.entries.count) { old, new in
            session.preferences.haptics && new > old
        }
        .tint(colors == .dark ? Palette.sun : Palette.amber)
    }

    var body: some View {
        tabs
        .sheet(item: $review) { current in
            ReviewSheet(request: current, journal: journal) { saved in
                lastSave = saved
                homePath = []
                page = .home
                refreshID = UUID()
            }
        }
        .task(id: refreshID) {
            let now = Date.now
            today = now
            let range = DateInterval(start: .distantPast, end: .distantFuture)
            do {
                let values = try await journal.sets(in: range)
                if !Task.isCancelled { records = values }
            } catch {
                if !Task.isCancelled {
                    records = nil
                    message = "未能读取日记，原文件已保留。请解锁设备后重试。"
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if let lastSave {
                Label("已保存", systemImage: "checkmark.circle.fill")
                    .accessibilityIdentifier("savedSet")
                    .font(.callout.bold()).foregroundStyle(Palette.success)
                    .padding(.vertical, 8)
                    .task(id: lastSave.draft.setID) {
                        do { try await Task.sleep(for: .seconds(3)) } catch { return }
                        self.lastSave = nil
                    }
            }
        }
        .onChange(of: phase) { if phase == .active { refreshID = UUID() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshID = UUID()
        }
        .alert("未完成操作", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("重新读取") { refreshID = UUID() }
            Button("关闭", role: .cancel) {}
        } message: { Text(message ?? "") }
        .alert("删除这组本机记录？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
               presenting: deletion) { item in
            Button("删除", role: .destructive) {
                Task { [journal] in
                    do {
                        lastSave = nil
                        try await journal.delete(setID: item.draft.setID, expectedRevision: item.revision)
                        refreshID = UUID()
                    } catch {
                        message = "删除失败，请重新读取后再试。"
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text("将从本机日记中删除\(Exercise.recordTitle(for: item.draft.exerciseID)) \(item.confirmedReps) 次。Apple 健康不受影响。")
        }
    }

    @ViewBuilder private func root(_ tab: PhonePage, preview: Bool = false) -> some View {
        @Bindable var reading = content.reading
        switch tab {
        case .home:
            TodayView(today: today, progress: progress,
                      isCurrent: preview || (ready && page == .home && homePath.isEmpty
                          && review == nil && !account.presenting))
        case .health:
            HealthDashboard(today: today, records: records, focus: progress?.focus, expanded: $reading.expanded)
        case .community:
            CommunityView(scope: Binding(get: { reading.scope ?? session.preferences.community },
                                         set: { reading.scope = $0 }), joinedOnly: $reading.joinedOnly)
        }
    }

    private func atRoot(_ tab: PhonePage) -> Bool {
        switch tab {
        case .home: homePath.isEmpty
        case .health: healthPath.isEmpty
        case .community: socialPath.isEmpty
        }
    }

    private func stack(_ tab: PhonePage, _ path: Binding<[PhoneRoute]>) -> some View {
        NavigationStack(path: path) {
            root(tab)
                .modifier(TabSwipeSurface(source: tab, available: ready && !loadingDraft && review == nil
                    && !account.presenting && message == nil && deletion == nil, atRoot: atRoot,
                    reading: content.reading, selection: $page) { neighbor in
                    root(neighbor, preview: true)
                })
                .navigationDestination(for: PhoneRoute.self) { route in
                    destination(route).toolbar(.visible, for: .navigationBar)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(tab == .community || route.isSettingsPage || path.wrappedValue.contains(.settings)
                                 || route == .badges || route == .space || route.hidesSportTabs
                                 ? .hidden : .automatic, for: .tabBar)
                }
        }
    }

    @ViewBuilder private func destination(_ route: PhoneRoute) -> some View {
        switch route {
        case .training:
            SportDashboard(today: today, records: records, focus: progress?.focus, start: start)
        case .healthTrends(let date):
            HealthTrendsView(diary: HealthDiary(today: today, session: session, records: records),
                             end: date, today: today, records: records)
        case .profile: ProfileView(records: records, today: today)
        case .myPosts: MyPostsView()
        case .circle(let circle): CircleDetail(circle: circle)
        case .post(let id):
            if let post = session.posts.first(where: { $0.id == id }) {
                CommunityDetail(post: post)
            }
        case .history: HistoryView(records: $records, remove: { deletion = $0 })
        case .week: WeeklyPlanView(day: today, records: $records)
        case .goals: TrainingGoalsView(goals: session.goals, current: progress?.focus)
        case .todayPlan:
            List(session.plan(for: today, focus: progress?.focus)) { entry in
                NavigationLink(value: PhoneRoute.preparation(entry)) {
                    ExerciseLabel(exercise: entry.exercise, detail: "\(entry.sets) 组 × \(entry.reps) 次")
                }
            }.navigationTitle("今日计划")
        case .library: ExerciseLibrary()
        case .sportCalendar(let date):
            SportCalendarView(date: date, today: today, records: records, focus: progress?.focus)
        case .cart: CartView()
        case .preparation(let entry):
            PreparationView(entry: entry, start: start, front: session.preferences.frontCamera)
        case .meals: NutritionView(inProfile: true)
        case .wardrobe: OutfitPreview()
        case .privacy: SettingsDetail(category: .privacy)
        case .settings: PreferencesView()
        case .preference(let category): SettingsDetail(category: category)
        case .badges: BadgeLibrary()
        case .space: ProfileSpaceView()
        }
    }

    private func start(_ exercise: Exercise) {
        guard !loadingDraft, review == nil else { return }
        guard let id = exercise.journalID else {
            review = ReviewRequest(exercise: exercise)
            return
        }
        loadingDraft = true
        Task { [journal, session] in
            defer { loadingDraft = false }
            do {
                let draft = try await journal.manualDraft(exerciseID: id)
                guard session === self.session else { return }
                review = ReviewRequest(exercise: exercise, draft: draft)
            } catch {
                guard session === self.session else { return }
                message = "未能开始手记，请重试。"
            }
        }
    }
}

#if DEBUG
#Preview("今日 · 合成数据") {
    let account = PhoneAccount()
    let content = PhoneContent(journal: JournalStub(), session: FrontendSession(previewContent: true),
                               space: PersonalSpace())
    PhoneRoot(content: content, account: account, ready: true)
}
#endif
