import SwiftUI
import TrainingCore

@MainActor
struct PhoneContent {
    let journal: any PhoneJournal
    let session: FrontendSession
    let space: PersonalSpace
}

struct PhoneRoot: View {
    let ready: Bool
    private let phoneLink: (any PhoneWatchConnectivity)?
    private var watchLink: (any PhoneWatchConnectivity)? { session.previewContent ? nil : phoneLink }
    @State private var linkSnapshot: PhoneLinkSnapshot = .initial
    @State private var reviewedSegmentIDs: Set<UUID> = []
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var colors
    @State private var page: PhonePage
    @State private var homePath: [PhoneRoute] = []
    @State private var exercisePath: [PhoneRoute] = []
    @State private var profilePath: [PhoneRoute] = []
    @State private var content: PhoneContent
    #if DEBUG
    @State private var localContent: PhoneContent?
    #endif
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

    init(journal: any PhoneJournal, preferences: UserDefaults? = nil,
         account: PhoneAccount = PhoneAccount(), ready: Bool = true, previewContent: Bool = false,
         watchLink: (any PhoneWatchConnectivity)? = nil) {
        self.phoneLink = watchLink
        self.ready = ready
        self.account = account
        let session = FrontendSession(defaults: preferences, previewContent: previewContent)
        let folder = preferences == nil ? nil : URL.applicationSupportDirectory.appending(path: "lymma-profile")
        _content = State(initialValue: PhoneContent(journal: journal, session: session,
                                                    space: PersonalSpace(directory: folder)))
        _page = State(initialValue: session.preferences.startup)
    }

    private var progress: WeekProgress? {
        records.map { WeekProgress($0, on: today, goals: session.goals) }
    }

    private var tabs: some View {
        TabView(selection: $page) {
            Tab("首页", systemImage: "house", value: .home) {
                stack($homePath) {
                    TodayView(today: today, progress: progress,
                              isCurrent: ready && page == .home && homePath.isEmpty
                                  && review == nil && !account.presenting)
                }
            }
            Tab("运动", systemImage: "dumbbell", value: .exercise) {
                stack($exercisePath) {
                    SportDashboard(today: today, records: records, focus: progress?.focus, start: start,
                                   watchCard: watchLink.map {
                        WatchLinkSummaryCard(snapshot: linkSnapshot, watchLink: $0,
                                             reviewedSegmentIDs: effectiveReviewedSegmentIDs,
                                             onReviewSegment: reviewCandidateSegment)
                    })
                }
            }
            Tab("饮食", systemImage: "fork.knife", value: .nutrition) {
                NavigationStack { NutritionView() }
            }
            Tab("社群", systemImage: "person.2", value: .community) {
                NavigationStack { CommunityView(scope: session.preferences.community) }
            }
            Tab("我的", systemImage: "person", value: .profile) {
                stack($profilePath) { ProfileView(records: records, today: today) }
            }
        }
        .id(ObjectIdentifier(session))
        .environment(session)
        .environment(session.communityChat)
        .environment(\.profileBadges, session.previewContent ? .preview : .empty)
        .environment(content.space)
        .environment(account)
        .onChange(of: account.identity) { updateIdentity() }
        .fullScreenCover(isPresented: $account.presenting) {
            AccountScreen(identity: account.identity)
                .environment(account)
                .preferredColorScheme(session.preferences.appearance.scheme)
        }
        .preferredColorScheme(session.preferences.appearance.scheme)
        .sensoryFeedback(.selection, trigger: session.cart.entries.count) { old, new in
            session.preferences.haptics && new > old
        }
        .tint(colors == .dark ? Palette.sun : Palette.amber)
    }

    private func updateIdentity() {
        #if DEBUG
        if account.identity == .demo || localContent != nil {
            if let localContent {
                content = localContent
                self.localContent = nil
            } else {
                localContent = content
                content = .demo(preferences: session.preferences)
            }
            // 切换数据来源后保留当前标签，避免另一身份的记录或编辑路径残留。
            homePath = []
            exercisePath = []
            if profilePath != [.space] { profilePath = [] }
            records = nil
            lastSave = nil
            deletion = nil
            message = nil
            refreshID = UUID()
            return
        }
        #endif
        session.nickname = ""
    }

    var body: some View {
        tabs
        .sheet(item: $review) { current in
            ReviewSheet(request: current, journal: journal) { saved in
                if current.isWristCandidate { reviewedSegmentIDs.insert(saved.draft.setID) }
                lastSave = saved
                homePath = []
                page = .home
                refreshID = UUID()
                if let watchLink,
                   let sessionID = saved.draft.sessionID,
                   sessionID == linkSnapshot.linkedSessionID {
                    let elapsedMs = max(0, linkSnapshot.watchMirror?.elapsedMs ?? 0)
                    Task {
                        do {
                            try await watchLink.enqueueSetConfirmed(
                                saved,
                                sessionID: sessionID,
                                elapsedMs: elapsedMs
                            )
                        } catch {
                            message = "本机日记已保存，但未能写入手表待同步队列，请稍后重试。"
                        }
                    }
                }
            }
        }
        .task(id: ObjectIdentifier(session)) {
            linkSnapshot = .initial
            guard let watchLink else { return }
            let stream = await watchLink.stateStream()
            for await snapshot in stream {
                if Task.isCancelled { break }
                linkSnapshot = snapshot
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
                let elapsedMs = max(0, linkSnapshot.watchMirror?.elapsedMs ?? 0)
                Task { [journal, watchLink] in
                    do {
                        lastSave = nil
                        try await journal.delete(setID: item.draft.setID, expectedRevision: item.revision)
                        refreshID = UUID()
                        if let watchLink,
                           let sessionID = item.draft.sessionID,
                           sessionID == linkSnapshot.linkedSessionID {
                            do {
                                try await watchLink.enqueueSetDeleted(
                                    setID: item.draft.setID,
                                    revision: item.revision + 1,
                                    sessionID: sessionID,
                                    elapsedMs: elapsedMs
                                )
                            } catch {
                                message = "本机日记已删除，但未能将删除通知写入手表待同步队列。"
                            }
                        }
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

    private func stack<Root: View>(_ path: Binding<[PhoneRoute]>, @ViewBuilder root: () -> Root) -> some View {
        NavigationStack(path: path) {
            root()
                .navigationDestination(for: PhoneRoute.self) { route in
                    destination(route).toolbar(.visible, for: .navigationBar)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(route.isSettingsPage || path.wrappedValue.contains(.settings)
                                 || route == .badges || route == .space || route.hidesSportTabs
                                 ? .hidden : .automatic, for: .tabBar)
                }
        }
    }

    @ViewBuilder private func destination(_ route: PhoneRoute) -> some View {
        switch route {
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

    private var effectiveReviewedSegmentIDs: Set<UUID> {
        var ids = reviewedSegmentIDs
        if let records {
            for item in records {
                ids.insert(item.draft.setID)
            }
        }
        return ids
    }

    private func reviewCandidateSegment(_ segment: MotionSegmentSummary) {
        guard !loadingDraft, review == nil, !effectiveReviewedSegmentIDs.contains(segment.eventID),
              let local = journal as? LocalJournal, watchLink != nil,
              let candidate = SupportedWatchCandidateExercise(rawValue: segment.exerciseID) else { return }
        let exercise: Exercise = switch candidate {
        case .single_arm_dumbbell_row: .row
        case .dumbbell_lateral_raise: .raise
        case .dumbbell_bench_press: .press
        case .dumbbell_bicep_curl: .curl
        }
        let linked = linkSnapshot.linkedSessionID == segment.sessionID ? segment.sessionID : nil
        loadingDraft = true
        Task { [session] in
            defer { loadingDraft = false }
            do {
                let draft = try await local.linkedDraft(
                    setID: segment.eventID, exerciseID: segment.exerciseID, sessionID: linked,
                    detectedReps: segment.candidateReps > 0 ? segment.candidateReps : nil,
                    finishedAt: segment.recordedAtUTC)
                guard session === self.session else { return }
                review = ReviewRequest(exercise: exercise, draft: draft, isWristCandidate: true)
            } catch {
                if session === self.session { message = "未能打开候选核对，请重试。" }
            }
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
                let draft: SetDraft
                if watchLink != nil, let linked = linkSnapshot.linkedSessionID, let local = journal as? LocalJournal {
                    draft = try await local.linkedDraft(exerciseID: id, sessionID: linked, detectedReps: nil)
                } else {
                    draft = try await journal.manualDraft(exerciseID: id)
                }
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
#Preview("今日 · 合成数据") { PhoneRoot(journal: JournalStub(), previewContent: true) }
#endif
