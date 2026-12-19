import SwiftUI
import TrainingCore

struct PhoneRoot: View {
    let journal: any PhoneJournal
    let watchLink: (any PhoneWatchConnectivity)?
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var colors
    private enum Page { case today, training, partners, meals }
    @State private var page: Page = .today
    @State private var records: [SavedSet]?
    @State private var today = Calendar.current.dateInterval(of: .day, for: Date.now)
    @State private var lastSave: SavedSet?
    @State private var draft: SetDraft?
    @State private var draftIsWristCandidate = false
    @State private var pendingReviewedSegmentID: UUID?
    @State private var reviewedSegmentIDs: Set<UUID> = []
    @State private var message: String?
    @State private var loadingDraft = false
    @State private var refreshID = UUID()
    @State private var deletion: SavedSet?
    @State private var linkSnapshot: PhoneLinkSnapshot = .initial

    init(
        journal: any PhoneJournal,
        watchLink: (any PhoneWatchConnectivity)? = nil
    ) {
        self.journal = journal
        self.watchLink = watchLink
    }

    var body: some View {
        TabView(selection: $page) {
            Tab("今日", systemImage: "sun.max.fill", value: .today) {
                NavigationStack {
                    TodayView(sets: today.flatMap { interval in
                        records?.filter { interval.start <= $0.draft.finishedAt && $0.draft.finishedAt < interval.end }
                    }, start: start, remove: { deletion = $0 })
                    .navigationDestination(for: HistoryRoute.self) { _ in
                        HistoryView(records: records, remove: { deletion = $0 })
                    }
                }
            }
            Tab("训练", systemImage: "dumbbell.fill", value: .training) {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            SquatCard(start: start)
                            Text("动作要点").font(.title2.bold())
                            Label("双脚站稳，屈髋屈膝向下蹲。", systemImage: "1.circle")
                            Label("回到站立位，完成一次。", systemImage: "2.circle")
                            Label("完成一组后手记实际次数。", systemImage: "3.circle")
                            if let watchLink {
                                WatchLinkSummaryCard(
                                    snapshot: linkSnapshot,
                                    watchLink: watchLink,
                                    reviewedSegmentIDs: effectiveReviewedSegmentIDs,
                                    onReviewSegment: reviewCandidateSegment
                                )
                            }
                        }.padding(20)
                    }.navigationTitle("训练").background(Palette.canvas)
                }
            }
            Tab("伙伴", systemImage: "person.2.fill", value: .partners) {
                NavigationStack {
                    ContentUnavailableView("尚未开放小队", systemImage: "person.2",
                        description: Text("你的训练记录只保存在本机。"))
                        .navigationTitle("伙伴")
                }
            }
            Tab("饮食", systemImage: "fork.knife", value: .meals) {
                NavigationStack {
                    ContentUnavailableView("尚未开放记餐", systemImage: "fork.knife",
                        description: Text("当前版本支持在训练页手记深蹲。"))
                        .navigationTitle("饮食")
                }
            }
        }
        .tint(colors == .dark ? Palette.sun : Palette.amber)
        .sheet(item: $draft, onDismiss: {
            draftIsWristCandidate = false
            pendingReviewedSegmentID = nil
        }) { current in
            ReviewSheet(draft: current, journal: journal, isWristCandidate: draftIsWristCandidate) { saved in
                if let reviewedID = pendingReviewedSegmentID {
                    reviewedSegmentIDs.insert(reviewedID)
                }
                lastSave = saved
                page = .today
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
        .task {
            guard let watchLink else { return }
            let stream = await watchLink.stateStream()
            for await snapshot in stream {
                if Task.isCancelled { break }
                linkSnapshot = snapshot
            }
        }
        .task(id: refreshID) {
            today = Calendar.current.dateInterval(of: .day, for: .now)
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
                Label("已保存 · \(ExerciseDisplayName.label(for: lastSave.draft.exerciseID)) \(lastSave.confirmedReps) 次",
                      systemImage: "checkmark.circle.fill")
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
                Task {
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
            Text("将从本机日记中删除\(ExerciseDisplayName.label(for: item.draft.exerciseID)) \(item.confirmedReps) 次。Apple 健康不受影响。")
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

    private func start() {
        guard !loadingDraft, draft == nil else { return }
        loadingDraft = true
        let linkedSessionID = linkSnapshot.linkedSessionID
        Task {
            defer { loadingDraft = false }
            do {
                draftIsWristCandidate = false
                pendingReviewedSegmentID = nil
                if let linkedSessionID, let local = journal as? LocalJournal {
                    draft = try await local.linkedDraft(
                        exerciseID: "bodyweight-squat",
                        sessionID: linkedSessionID,
                        detectedReps: nil
                    )
                } else {
                    draft = try await journal.manualDraft(exerciseID: "bodyweight-squat")
                }
            } catch {
                message = "未能开始手记，请重试。"
            }
        }
    }

    private func reviewCandidateSegment(_ segment: MotionSegmentSummary) {
        guard !loadingDraft, draft == nil, !effectiveReviewedSegmentIDs.contains(segment.eventID) else { return }
        loadingDraft = true
        // 仅当该片段隶属当前显式关联的同一次手表会话时才附加 sessionID，避免历史独练片段错归到新会话。
        let matchingLinkedSessionID: UUID? = (linkSnapshot.linkedSessionID == segment.sessionID)
            ? linkSnapshot.linkedSessionID
            : nil
        let detected = segment.candidateReps > 0 ? segment.candidateReps : nil
        Task {
            defer { loadingDraft = false }
            do {
                draftIsWristCandidate = true
                pendingReviewedSegmentID = segment.eventID
                if let local = journal as? LocalJournal {
                    draft = try await local.linkedDraft(
                        setID: segment.eventID,
                        exerciseID: segment.exerciseID,
                        sessionID: matchingLinkedSessionID,
                        detectedReps: detected,
                        finishedAt: segment.recordedAtUTC
                    )
                } else {
                    draft = SetDraft(
                        setID: segment.eventID,
                        sessionID: matchingLinkedSessionID,
                        exerciseID: segment.exerciseID,
                        exerciseVersion: 1,
                        finishedAt: segment.recordedAtUTC,
                        detectedReps: detected
                    )
                }
            } catch {
                draftIsWristCandidate = false
                pendingReviewedSegmentID = nil
                message = "未能打开候选核对，请重试。"
            }
        }
    }
}

#if DEBUG
#Preview("今日 · 合成数据") { PhoneRoot(journal: JournalStub()) }
#endif
