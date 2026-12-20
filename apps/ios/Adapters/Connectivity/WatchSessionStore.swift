import Foundation
import TrainingCore

/// iPhone 本机受保护原子存储：持久化从 Apple Watch 收到的完整训练文件（`.lsms` / `.lsroute`）、
/// 元数据（`.meta.json`）、离线分析报告（`.report.json`）以及索引清单（`sessions_index.json`）。
///
/// 关键保证：
/// - 以 `meta.id` 幂等落盘：完整文件（`isFinalFile == true`）总是覆盖实时临时版，临时版绝不覆盖已到达的完整文件；
/// - 按会话标记在途分析，完整文件优先，删除或新版本到达后丢弃迟到分析；
/// - 文件受 `NSFileProtectionCompleteUnlessOpen` 保护且 `isExcludedFromBackup = true`；
/// - 损坏索引或较高 `minWriterSchema` 一律抛 `.damagedStore` 并保留原件不覆盖。
actor WatchSessionStore {
    private static let currentSchema = 1

    private struct IndexBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var sessions: [UUID: WatchStoredSessionSummary]
        // 仅在删除后写入。旧索引无需迁移，补发的摘要或文件不会使记录复活。
        var deletedIDs: Set<UUID>?

        init(
            schema: Int = WatchSessionStore.currentSchema,
            minWriterSchema: Int = WatchSessionStore.currentSchema,
            generation: Int64 = 0,
            sessions: [UUID: WatchStoredSessionSummary] = [:]
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.sessions = sessions
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schema = try container.decode(Int.self, forKey: .schema)
            minWriterSchema = try container.decodeIfPresent(Int.self, forKey: .minWriterSchema) ?? 1
            generation = try container.decodeIfPresent(Int64.self, forKey: .generation) ?? 0
            sessions = try container.decode([UUID: WatchStoredSessionSummary].self, forKey: .sessions)
            deletedIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .deletedIDs)
        }
    }

    private struct PendingAnalysis {
        let token = UUID()
        let isFinalFile: Bool
    }

    private let folder: URL
    private let now: @Sendable () -> Date

    private var pending: [UUID: PendingAnalysis] = [:]

    private var indexFile: URL { folder.appending(path: "sessions_index.json") }
    private func dataURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).lsms") }
    private func routeURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).lsroute") }
    private func metaURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).meta.json") }
    private func reportURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).report.json") }

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "WatchSessions"),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.folder = folder
        self.now = now
    }

    // MARK: - Queries

    func listSummaries() throws(TrainingFailure) -> [WatchStoredSessionSummary] {
        try readIndex().sessions.values.sorted { lhs, rhs in
            if lhs.meta.startDate != rhs.meta.startDate {
                return lhs.meta.startDate > rhs.meta.startDate
            }
            return lhs.storedAt > rhs.storedAt
        }
    }

    /// 订阅端使用的只读副本。只查看分组异常或恢复场次的报告，不加载原始腕部文件。
    func listDisplaySummaries() throws(TrainingFailure) -> [WatchStoredSessionSummary] {
        try listSummaries().map { item in
            guard Self.needsDisplayReview(item), let report = try? loadReport(sessionID: item.id) else { return item }
            return Self.reviewedSummary(item, report: report)
        }
    }

    private static func needsDisplayReview(_ item: WatchStoredSessionSummary) -> Bool {
        let meta = item.meta
        guard !meta.isDemo, meta.resolvedKind == .motion else { return false }
        if meta.liveRepCount > 0 {
            return item.isFinalFile &&
                WatchStoredSessionSummary.hasUncertainGrouping(reps: meta.liveRepCount, sets: meta.setCount)
        }
        guard item.totalSets > 0, item.totalReps > 0 else { return false }
        if meta.activityName == "训练（已恢复）", meta.sampleCount > 0 { return true }
        return WatchStoredSessionSummary.hasUncertainGrouping(reps: item.totalReps, sets: item.totalSets)
    }

    private static func reviewedSummary(_ item: WatchStoredSessionSummary,
                                        report: WatchSessionReport) -> WatchStoredSessionSummary {
        guard (1...3).contains(report.analyzerVersion), report.meta == item.meta,
              report.analyzedAt == item.storedAt, report.totalHandTravel == item.totalHandTravelMeters,
              report.peakExplosiveness == item.peakExplosiveness,
              report.sets.count == item.totalSets, report.totalReps == item.totalReps else { return item }

        let legacy = report.analyzerVersion < 3
        var observed = 0
        var sets = 0
        var reps = 0
        for (index, set) in report.sets.enumerated() {
            guard set.index == index + 1, !set.reps.isEmpty else { return item }
            let before = reps
            for (offset, rep) in set.reps.enumerated() {
                guard rep.index == offset + 1 else { return item }
                observed += 1
                if !legacy || rep.hasMotionEvidence { reps += 1 }
            }
            if reps > before { sets += 1 }
        }
        guard observed == item.totalReps else { return item }
        var meta = item.meta
        if meta.liveRepCount > 0 {
            // 已有正的实时次数时，离线报告必须覆盖全部候选，且确实排除了弱动作。
            let rejected = legacy ? observed - reps : report.rejectedMotionCount ?? 0
            let (candidates, overflow) = reps.addingReportingOverflow(rejected)
            guard rejected > 0, !overflow, candidates >= meta.liveRepCount, reps < meta.liveRepCount else { return item }
            meta.liveRepCount = 0
            meta.setCount = nil
        } else if reps == observed {
            return item
        }
        return WatchStoredSessionSummary(
            id: item.id, meta: meta, totalSets: sets, totalReps: reps,
            totalHandTravelMeters: item.totalHandTravelMeters, peakExplosiveness: item.peakExplosiveness,
            routeSummary: item.routeSummary, isFinalFile: item.isFinalFile, storedAt: item.storedAt
        )
    }

    func summary(for sessionID: UUID) throws(TrainingFailure) -> WatchStoredSessionSummary? {
        try readIndex().sessions[sessionID]
    }

    func loadReport(sessionID: UUID) throws(TrainingFailure) -> WatchSessionReport? {
        let url = reportURL(sessionID)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw .unavailable
        }
        guard let report = try? JSONDecoder.watchLiveLink.decode(WatchSessionReport.self, from: data) else {
            throw .damagedStore
        }
        return report
    }

    func loadRoute(sessionID: UUID) throws(TrainingFailure) -> [WatchRoutePoint] {
        let url = routeURL(sessionID)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            throw .unavailable
        }
        guard let points = try? JSONDecoder().decode([WatchRoutePoint].self, from: data) else {
            throw .damagedStore
        }
        return WatchRouteAnalyzer.deduplicatedValid(points)
    }

    func loadSamples(sessionID: UUID) throws(TrainingFailure) -> [WatchMotionSample] {
        let url = dataURL(sessionID)
        let packed: Data
        do {
            packed = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            throw .unavailable
        }
        guard let raw = try? WatchMotionSampleCodec.decompress(packed) else {
            throw .damagedStore
        }
        return WatchMotionSampleCodec.decode(raw)
    }

    /// 导出供 `AchievementEngine` / `LocalAchievementStore` 消费的 Watch 训练会话样本（以 `meta.id` 作为 `sourceID` 去重）。
    func achievementWorkoutSamples() throws(TrainingFailure) -> [AchievementWorkoutSample] {
        try listSummaries().compactMap { summary in
            guard !summary.meta.isDemo else { return nil }
            let duration = Int(summary.meta.trainingDuration.rounded())
            guard duration > 0 else { return nil }
            return AchievementWorkoutSample(
                sourceID: summary.id,
                performedAt: summary.meta.endDate,
                durationSeconds: duration
            )
        }
    }

    // MARK: - Ingestion (Provisional Live Save & Authoritative Final File)

    /// lsEnd 已提供本场指标。临时文件只写实际收到的样本，迟到的摘要复用断联时已保存的数据。
    func saveEndSummary(
        meta: WatchSessionMeta,
        samples: [WatchMotionSample],
        points: [WatchRoutePoint],
        journal: LocalJournal?
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary? {
        guard !meta.isDemo, pending[meta.id]?.isFinalFile != true else { return nil }
        let index = try readIndex()
        guard index.deletedIDs?.contains(meta.id) != true else { return nil }
        let existing = index.sessions[meta.id]
        if let existing {
            guard !existing.isFinalFile else { return nil }
            guard existing.meta.resolvedKind == meta.resolvedKind else { throw .damagedStore }
        }
        var local = meta
        let storedCount = existing?.meta.sampleCount ?? 0
        let receivedCount = meta.resolvedKind == .motion ? samples.count : points.count
        local.sampleCount = max(storedCount, receivedCount)
        guard existing?.meta != local else { return nil }
        switch meta.resolvedKind {
        case .motion:
            let frames = storedCount > receivedCount ? try loadSamples(sessionID: meta.id) : samples
            local.sampleCount = frames.count
            return try await saveProvisionalMotion(meta: local, samples: frames, journal: journal)
        case .route:
            let route = storedCount > receivedCount ? try loadRoute(sessionID: meta.id) : points
            local.sampleCount = route.count
            return try await saveProvisionalRoute(meta: local, points: route, journal: journal)
        }
    }

    /// 落盘临时实时健身样本（若同 ID 已有完整文件则跳过，不覆盖权威版）。
    @discardableResult
    func saveProvisionalMotion(
        meta: WatchSessionMeta,
        samples: [WatchMotionSample],
        journal: LocalJournal? = nil
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary? {
        guard !meta.isDemo, pending[meta.id]?.isFinalFile != true else { return nil }
        if let existing = try readIndex().sessions[meta.id], existing.isFinalFile {
            return existing
        }
        guard let packed = try? WatchMotionSampleCodec.compress(WatchMotionSampleCodec.encode(samples)) else {
            throw .saveFailed
        }
        return try await persistAndAnalyze(
            meta: meta,
            payloadData: packed,
            content: .motion(samples),
            isFinalFile: false,
            journal: journal
        )
    }

    /// 落盘临时实时跑步路线（若同 ID 已有完整文件则跳过，不覆盖权威版）。
    @discardableResult
    func saveProvisionalRoute(
        meta: WatchSessionMeta,
        points: [WatchRoutePoint],
        journal: LocalJournal? = nil
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary? {
        guard !meta.isDemo, pending[meta.id]?.isFinalFile != true else { return nil }
        if let existing = try readIndex().sessions[meta.id], existing.isFinalFile {
            return existing
        }
        let deduped = WatchRouteAnalyzer.deduplicatedValid(points)
        guard let json = try? JSONEncoder().encode(deduped) else {
            throw .saveFailed
        }
        return try await persistAndAnalyze(
            meta: meta,
            payloadData: json,
            content: .route(deduped),
            isFinalFile: false,
            journal: journal
        )
    }

    /// 落盘从 `WCSession.didReceive file:` 收到的权威完整文件（`.lsms` 或 `.lsroute`），幂等覆盖临时版本。
    @discardableResult
    func ingestFinalFile(
        at stagedFileURL: URL,
        kind: WatchSessionKind,
        meta: WatchSessionMeta,
        journal: LocalJournal? = nil
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary {
        guard !meta.isDemo else { throw .invalidInput }
        let payloadData: Data
        do {
            payloadData = try Data(contentsOf: stagedFileURL)
        } catch {
            throw .unavailable
        }
        // 先验证数据与索引，再替换已有权威文件。失败时保留暂存原件供恢复。
        guard meta.resolvedKind == kind, meta.endDate >= meta.startDate,
              meta.duration < Double(Int.max), meta.sampleCount >= 0 else { throw .damagedStore }
        let content: Content
        switch kind {
        case .motion:
            guard let raw = try? WatchMotionSampleCodec.decompress(payloadData),
                  raw.count.isMultiple(of: WatchMotionSampleCodec.recordSize),
                  raw.count / WatchMotionSampleCodec.recordSize == meta.sampleCount else { throw .damagedStore }
            let frames = WatchMotionSampleCodec.decode(raw)
            guard frames.count == meta.sampleCount else { throw .damagedStore }
            content = .motion(frames)
        case .route:
            guard let points = try? JSONDecoder().decode([WatchRoutePoint].self, from: payloadData),
                  points.count == meta.sampleCount else { throw .damagedStore }
            content = .route(WatchRouteAnalyzer.deduplicatedValid(points))
        }
        let result = try await persistAndAnalyze(
            meta: meta,
            payloadData: payloadData,
            content: content,
            isFinalFile: true,
            journal: journal
        )
        try? FileManager.default.removeItem(at: stagedFileURL)
        return result
    }

    func deleteSession(sessionID: UUID) throws(TrainingFailure) {
        var box = try readIndex()
        box.sessions[sessionID] = nil
        if box.deletedIDs == nil { box.deletedIDs = [] }
        box.deletedIDs?.insert(sessionID)
        try writeIndex(&box)
        pending[sessionID] = nil
        for url in [dataURL(sessionID), routeURL(sessionID), metaURL(sessionID), reportURL(sessionID)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Journal Bridge

    /// 将 Watch 跑步记录幂等写入 `LocalJournal`（以 `meta.id` 作为记录 ID，重复接收或由临时版升级到完整版只更新修订不重复入账）。
    func syncToJournal(
        summary: WatchStoredSessionSummary,
        journal: LocalJournal
    ) async {
        guard !summary.meta.isDemo, summary.meta.resolvedKind == .route else { return }
        let distanceMeters = summary.preferredDistance
        guard distanceMeters.isFinite, distanceMeters > 0 else { return }

        let durationSeconds: Int? = {
            let raw = Int(summary.meta.trainingDuration.rounded())
            return raw > 0 ? raw : nil
        }()

        let existing = try? await journal.activityRecords(
            in: DateInterval(start: .distantPast, end: .distantFuture)
        ).first(where: { $0.id == summary.id })

        if let existing {
            guard existing.sessionID == summary.id, existing.exerciseID == "outdoor_running" else { return }
            if existing.distanceMeters == distanceMeters, existing.durationSeconds == durationSeconds { return }
        }
        let expectedRevision = existing?.revision ?? 0
        _ = try? await journal.recordDistance(
            id: summary.id,
            sessionID: summary.id,
            exerciseID: "outdoor_running",
            distanceMeters: distanceMeters,
            durationSeconds: durationSeconds,
            finishedAt: summary.meta.endDate,
            expectedRevision: expectedRevision
        )
    }

    // MARK: - Internal Persistence & Analysis

    private enum Content {
        case motion([WatchMotionSample])
        case route([WatchRoutePoint])
    }

    private func persistAndAnalyze(
        meta: WatchSessionMeta,
        payloadData: Data,
        content: Content,
        isFinalFile: Bool,
        journal: LocalJournal?
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary {
        guard meta.endDate >= meta.startDate, meta.duration < Double(Int.max),
              meta.sampleCount >= 0, meta.sampleRate.isFinite, (0...1000).contains(meta.sampleRate)
        else { throw .damagedStore }

        let now = now()
        let report: WatchSessionReport
        let route: WatchRouteSummary?
        let target: URL
        switch content {
        case .motion(let samples):
            guard meta.resolvedKind == .motion else { throw .damagedStore }
            let job = PendingAnalysis(isFinalFile: isFinalFile)
            pending[meta.id] = job
            report = await Task.detached(priority: .userInitiated) {
                WatchSessionAnalyzer.analyze(samples: samples, meta: meta, analyzedAt: now)
            }.value
            // 只有仍拥有此 ID 的任务能提交。分析期间若删除或收到更新，原文件保持不动。
            guard pending[meta.id]?.token == job.token else { throw .staleRevision }
            pending[meta.id] = nil
            route = nil
            target = dataURL(meta.id)
        case .route(let points):
            guard meta.resolvedKind == .route, pending[meta.id] == nil else { throw .damagedStore }
            report = WatchSessionAnalyzer.analyze(samples: [], meta: meta, analyzedAt: now)
            route = WatchRouteAnalyzer.summarize(points)
            target = routeURL(meta.id)
        }

        // 所有异步计算完成后重新读索引，写入期间不让出 actor。
        var box = try readIndex()
        guard box.generation < Int64.max else { throw .damagedStore }
        guard box.deletedIDs?.contains(meta.id) != true else { throw .staleRevision }
        if let previous = box.sessions[meta.id] {
            guard previous.meta.resolvedKind == meta.resolvedKind else { throw .damagedStore }
            if previous.isFinalFile && !isFinalFile { return previous }
        }
        guard let metaBytes = try? JSONEncoder.watchLiveLink.encode(meta),
              let reportBytes = try? JSONEncoder.watchLiveLink.encode(report) else { throw .saveFailed }
        let summary = WatchStoredSessionSummary(
            id: meta.id, meta: meta, totalSets: report.sets.count, totalReps: report.totalReps,
            totalHandTravelMeters: report.totalHandTravel, peakExplosiveness: report.peakExplosiveness,
            routeSummary: route, isFinalFile: isFinalFile, storedAt: now
        )
        try ensureProtectedFolder()
        try writeProtectedData(payloadData, to: target)
        try writeProtectedData(metaBytes, to: metaURL(meta.id))
        try writeProtectedData(reportBytes, to: reportURL(meta.id))
        box.sessions[meta.id] = summary
        try writeIndex(&box)
        if let journal { await syncToJournal(summary: summary, journal: journal) }
        return summary
    }

    // MARK: - Low-level Protected Atomic File I/O

    private func readIndex() throws(TrainingFailure) -> IndexBox {
        let data: Data
        do {
            data = try Data(contentsOf: indexFile)
        } catch CocoaError.fileReadNoSuchFile {
            return IndexBox()
        } catch {
            throw .unavailable
        }

        guard let box = try? JSONDecoder.watchLiveLink.decode(IndexBox.self, from: data),
              box.schema == Self.currentSchema,
              box.minWriterSchema <= Self.currentSchema,
              box.generation >= 0,
              box.sessions.allSatisfy({ $0.key == $0.value.id && $0.key == $0.value.meta.id &&
                  $0.value.meta.duration < Double(Int.max) }) else {
            throw .damagedStore
        }
        return box
    }

    private func writeIndex(_ box: inout IndexBox) throws(TrainingFailure) {
        try ensureProtectedFolder()
        guard box.generation < Int64.max else { throw .damagedStore }
        box.generation += 1
        guard let data = try? JSONEncoder.watchLiveLink.encode(box) else {
            throw .saveFailed
        }
        try writeProtectedData(data, to: indexFile)
    }

    private func ensureProtectedFolder() throws(TrainingFailure) {
        do {
            var dir = folder
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
        } catch {
            throw .saveFailed
        }
    }

    private func writeProtectedData(_ data: Data, to url: URL) throws(TrainingFailure) {
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            var target = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try target.setResourceValues(values)
        } catch {
            throw .saveFailed
        }
    }
}
