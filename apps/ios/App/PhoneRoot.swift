import SwiftUI
import TrainingCore

@MainActor
struct PhoneContent {
    let journal: any PhoneJournal
    let session: FrontendSession
    let space: PersonalSpace
    let reading = TabReading()
    var runtime: PhoneWatchRuntime? = nil
    #if DEBUG
    var syntheticCounter: VisionPhoneCounter? = nil
    #endif

    var cameraCounter: VisionPhoneCounter? {
        #if DEBUG
        if let syntheticCounter { return syntheticCounter }
        #endif
        return session.previewContent ? nil : runtime?.counter
    }
}

struct PhoneRoot: View {
    let ready: Bool
    private var watchLink: (any PhoneWatchConnectivity)? { session.previewContent ? nil : content.runtime?.phoneLink }
    @State private var linkSnapshot: PhoneLinkSnapshot = .initial
    @State private var watchConnection: WatchConnectionState?
    @State private var reviewedSegmentIDs: Set<UUID> = []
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
    @State private var cameraActive = false
    private var ending: PhoneWorkoutEnding { session.workoutEnding }
    @State private var watchNotice = ""
    @State private var workoutAlert = false
    @State private var message: String?
    @State private var refreshID = UUID()
    @State private var deletion: SavedSet?
    @State private var liveBadges: BadgeCollection?
    @State private var avatarEnhancement: AvatarEnhancementSnapshot?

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
        .environment(ending)
        .environment(session.communityChat)
        .environment(\.profileBadges, session.profileBadges(live: liveBadges))
        .environment(\.phoneRuntime, session.previewContent ? nil : content.runtime)
        .environment(\.watchConnection, watchConnection)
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
        .tint(colors == .dark ? Palette.sun : Palette.amber)
    }

    var body: some View {
        tabs
        .modifier(MochiDailyDelivery(chat: session.conversation, today: today, accountID: account.session?.accountID))
        .onChange(of: MochiReminderLink.shared.destination, initial: true) { _, id in
            guard let id, let current = account.session else { return }
            MochiReminderLink.shared.destination = nil
            guard id == MochiReminderLink.key(current.accountID) else { return }
            homePath = []
            page = .home
            session.conversation.openRequested = true
        }
        .onChange(of: session.conversation.openRequested) { _, requested in
            guard requested else { return }
            if page != .home || !homePath.isEmpty {
                homePath = []
                page = .home
            }
        }
        .sheet(item: $review) { current in
            ReviewSheet(request: current, journal: journal) { saved in
                if current.isWristCandidate { reviewedSegmentIDs.insert(saved.draft.setID) }
                didSaveSet(saved)
                homePath = []
                page = .home
            }
        }
        .sheet(isPresented: $cameraActive, onDismiss: showWorkoutNotice) {
            if let counter = content.cameraCounter {
                LiveCameraCoachView(counter: counter, speaker: content.runtime?.speaker, journal: journal,
                                    watchNotice: watchNotice, didSave: didSaveSet,
                                    ending: ending, bridge: content.runtime?.watchBridge, muted: session.preferences.startMuted)
                    .presentationDetents([.fraction(0.8), .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .alert("Apple Watch", isPresented: $workoutAlert) {
            Button("知道了", role: .cancel) {}
        } message: { Text(watchNotice) }
        .onChange(of: ending.notice) { showWorkoutNotice() }
        .task(id: session.pendingWorkout) {
            if let mode = session.pendingWorkout { await requestWorkout(mode) }
        }
        .task(id: ObjectIdentifier(session)) {
            watchConnection = nil
            guard !session.previewContent, let bridge = content.runtime?.watchBridge else { return }
            for await state in await bridge.connectionStates() {
                guard !Task.isCancelled else { return }
                watchConnection = state
            }
        }
        .task(id: ObjectIdentifier(session)) {
            linkSnapshot = .initial
            guard let watchLink else { return }
            let stream = await watchLink.stateStream()
            for await snapshot in stream {
                if Task.isCancelled { break }
                if linkSnapshot.linkedSessionID != snapshot.linkedSessionID {
                    await content.runtime?.counter.bindSession(snapshot.linkedSessionID)
                }
                linkSnapshot = snapshot
            }
        }
        .task(id: ObjectIdentifier(session)) {
            guard !session.previewContent, let bridge = content.runtime?.watchBridge else { return }
            for await summaries in await bridge.storedSessions() {
                guard !Task.isCancelled else { return }
                today = .now
                session.healthWorkouts = summaries
                // 仅由 status 恢复的运动可能没有实时快照，最终文件同样能确认该场已结束。
                if let target = ending.target, summaries.contains(where: { $0.id == target.id && $0.isFinalFile }) {
                    ending.receive(id: target.id, kind: target.kind, ended: true)
                }
            }
        }
        .task(id: ObjectIdentifier(session)) {
            guard !session.previewContent, let bridge = content.runtime?.watchBridge else { return }
            for await snapshot in await bridge.liveSessionSnapshots() {
                guard !Task.isCancelled else { return }
                guard let snapshot else { continue }
                if ending.receive(id: snapshot.id, kind: snapshot.kind, ended: snapshot.ended) {
                    await ending.refresh { await bridge.sendCommand($0, session: $1) }
                }
            }
        }
        .task(id: phase == .active && linkSnapshot.isReachable) {
            guard phase == .active, linkSnapshot.isReachable, !session.previewContent,
                  let bridge = content.runtime?.watchBridge else { return }
            await ending.refresh { await bridge.sendCommand($0, session: $1) }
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
            if !session.previewContent, let runtime = content.runtime, !Task.isCancelled {
                if let dashboard = try? await runtime.achievementDashboard() {
                    if !Task.isCancelled { liveBadges = BadgeCollection.from(dashboard) }
                }
                if let enhancement = try? await runtime.avatarEnhancement(for: now) {
                    if !Task.isCancelled { avatarEnhancement = enhancement }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { savedSetNotice }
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

    @ViewBuilder private var savedSetNotice: some View {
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

    @ViewBuilder private func root(_ tab: PhonePage, preview: Bool = false) -> some View {
        @Bindable var reading = content.reading
        switch tab {
        case .home:
            TodayView(today: today, progress: progress,
                      isCurrent: preview || (ready && page == .home && homePath.isEmpty
                          && review == nil && !cameraActive && !account.presenting),
                      enhancement: session.previewContent ? nil : avatarEnhancement)
        case .health:
            HealthDashboard(today: today, records: records, focus: progress?.focus, expanded: $reading.expanded,
                            analysisPath: $healthPath)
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
                .modifier(TabSwipeSurface(source: tab, available: ready && !loadingDraft && !cameraActive && review == nil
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
            SportDashboard(today: today, records: records, focus: progress?.focus,
                           watchCard: watchLink.map {
                WatchLinkSummaryCard(snapshot: linkSnapshot, watchLink: $0,
                                     reviewedSegmentIDs: effectiveReviewedSegmentIDs,
                                     onReviewSegment: reviewCandidateSegment)
            })
        case .fitnessAnalysis(let date, let focus):
            let diary = HealthDiary(today: today, session: session, records: records)
            FitnessAnalysisView(report: diary.report(date), journalAvailable: records != nil, focus: focus) { zone in
                if SportDates.calendar.isDate(session.healthDate ?? today, inSameDayAs: date) {
                    session.healthRegion = zone
                }
            }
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
        case .sportCalendar(let date):
            SportCalendarView(date: date, today: today, records: records, focus: progress?.focus)
        case .meals: NutritionView(inProfile: true, today: today)
        case .mealDay(let date): IntakeDayView(date: date, today: today)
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

    private func showWorkoutNotice() {
        guard !cameraActive, let notice = ending.notice else { return }
        watchNotice = notice
        ending.notice = nil
        workoutAlert = true
    }

    private func requestWorkout(_ mode: PhoneWorkoutMode) async {
        defer { session.pendingWorkout = nil }
        guard !Task.isCancelled, !cameraActive, !workoutAlert, !ending.showsEnd, phase == .active else { return }
        #if DEBUG
        if mode.usesCamera, content.syntheticCounter != nil {
            watchNotice = "合成姿态测试，未连接手表。"
            cameraActive = true
            return
        }
        #endif
        guard !session.previewContent, content.runtime != nil else {
            watchNotice = "体验模式不会启动手表上的\(mode.watchKind.displayName)或打开相机。"
            workoutAlert = true
            return
        }
        watchNotice = "正在请求 Apple Watch…"
        let paired = linkSnapshot.isPaired && linkSnapshot.isWatchAppInstalled
        if paired { ending.requestedStart() }
        cameraActive = mode.usesCamera
        var launched = false
        let notice = await mode.send(to: watchLink, connection: watchConnection) {
            launched = true
            if !paired { ending.requestedStart() }
        }
        guard !Task.isCancelled else { return }
        if !launched { ending.launchFailed() }
        guard !workoutAlert else { return }
        watchNotice = notice
        workoutAlert = !cameraActive && !launched
    }

    private func didSaveSet(_ saved: SavedSet) {
        lastSave = saved
        refreshID = UUID()
        guard let watchLink, let sessionID = saved.draft.sessionID,
              sessionID == linkSnapshot.linkedSessionID else { return }
        let elapsedMs = max(0, linkSnapshot.watchMirror?.elapsedMs ?? 0)
        Task {
            do {
                try await watchLink.enqueueSetConfirmed(saved, sessionID: sessionID, elapsedMs: elapsedMs)
            } catch {
                message = "本机日记已保存，但未能写入手表待同步队列，请稍后重试。"
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var phoneRuntime: PhoneWatchRuntime? = nil
    @Entry var watchConnection: WatchConnectionState? = nil
}

#if DEBUG
#Preview("今日 · 合成数据") {
    let account = PhoneAccount()
    let content = PhoneContent(journal: JournalStub(), session: FrontendSession(previewContent: true),
                               space: PersonalSpace())
    PhoneRoot(content: content, account: account, ready: true)
}
#endif
