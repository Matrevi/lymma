import Foundation
import TrainingCore

/// iPhone 本机受保护原子存储：持久化从 Apple Watch 收到的完整训练文件（`.lsms` / `.lsroute`）、
/// 元数据（`.meta.json`）、离线分析报告（`.report.json`）以及索引清单（`sessions_index.json`）。
///
/// 关键保证：
/// - 以 `meta.id` 幂等落盘：完整文件（`isFinalFile == true`）总是覆盖实时临时版，临时版绝不覆盖已到达的完整文件；
/// - 并发分析队列（`rerun`）：同一会话正在分析时又到达完整文件，等待当前分析完成后立刻按最终文件重跑；
/// - 文件受 `NSFileProtectionCompleteUnlessOpen` 保护且 `isExcludedFromBackup = true`；
/// - 损坏索引或较高 `minWriterSchema` 一律抛 `.damagedStore` 并保留原件不覆盖。
actor WatchSessionStore {
    private static let currentSchema = 1

    private struct IndexBox: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var sessions: [UUID: WatchStoredSessionSummary]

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
        }
    }

    private struct PendingAnalysis {
        let meta: WatchSessionMeta
        let isFinalFile: Bool
    }

    private let folder: URL
    private let now: @Sendable () -> Date

    private var processingIDs = Set<UUID>()
    private var rerunQueue: [UUID: PendingAnalysis] = [:]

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
            let duration = Int(summary.meta.duration.rounded())
            guard duration > 0 else { return nil }
            return AchievementWorkoutSample(
                sourceID: summary.id,
                performedAt: summary.meta.endDate,
                durationSeconds: duration
            )
        }
    }

    // MARK: - Ingestion (Provisional Live Save & Authoritative Final File)

    /// 落盘临时实时健身样本（若同 ID 已有完整文件则跳过，不覆盖权威版）。
    @discardableResult
    func saveProvisionalMotion(
        meta: WatchSessionMeta,
        samples: [WatchMotionSample],
        journal: LocalJournal? = nil
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary? {
        if let existing = try readIndex().sessions[meta.id], existing.isFinalFile {
            return existing
        }
        guard let packed = try? WatchMotionSampleCodec.compress(WatchMotionSampleCodec.encode(samples)) else {
            throw .saveFailed
        }
        return try await persistAndAnalyze(
            meta: meta,
            payloadData: packed,
            kind: .motion,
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
            kind: .route,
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
        let payloadData: Data
        do {
            payloadData = try Data(contentsOf: stagedFileURL)
        } catch {
            throw .unavailable
        }
        defer { try? FileManager.default.removeItem(at: stagedFileURL) }
        return try await persistAndAnalyze(
            meta: meta,
            payloadData: payloadData,
            kind: kind,
            isFinalFile: true,
            journal: journal
        )
    }

    func deleteSession(sessionID: UUID) throws(TrainingFailure) {
        var box = try readIndex()
        box.sessions[sessionID] = nil
        try writeIndex(&box)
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
        guard summary.meta.resolvedKind == .route else { return }
        let distanceMeters = max(summary.meta.distanceMeters, summary.routeSummary?.distance ?? 0)
        guard distanceMeters.isFinite, distanceMeters > 0 else { return }

        let durationSeconds: Int? = {
            let raw = Int(summary.meta.duration.rounded())
            return raw > 0 ? raw : nil
        }()

        let existing = try? await journal.activityRecords(
            in: DateInterval(start: .distantPast, end: .distantFuture)
        ).first(where: { $0.id == summary.id })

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

    private func persistAndAnalyze(
        meta: WatchSessionMeta,
        payloadData: Data,
        kind: WatchSessionKind,
        isFinalFile: Bool,
        journal: LocalJournal?
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary {
        try ensureProtectedFolder()
        let targetURL = kind == .route ? routeURL(meta.id) : dataURL(meta.id)
        try writeProtectedData(payloadData, to: targetURL)

        guard let metaBytes = try? JSONEncoder.watchLiveLink.encode(meta) else {
            throw .saveFailed
        }
        try writeProtectedData(metaBytes, to: metaURL(meta.id))

        if processingIDs.contains(meta.id) {
            // 正在分析同会话时又收到更新（例如完整文件到达）：排队等待结束后按最新版重跑
            rerunQueue[meta.id] = PendingAnalysis(meta: meta, isFinalFile: isFinalFile)
            if let existing = try readIndex().sessions[meta.id] {
                return existing
            }
        }

        return try await runAnalysisLoop(initialMeta: meta, initialFinal: isFinalFile, kind: kind, journal: journal)
    }

    private func runAnalysisLoop(
        initialMeta: WatchSessionMeta,
        initialFinal: Bool,
        kind: WatchSessionKind,
        journal: LocalJournal?
    ) async throws(TrainingFailure) -> WatchStoredSessionSummary {
        var currentMeta = initialMeta
        var currentFinal = initialFinal
        var latestSummary: WatchStoredSessionSummary?

        processingIDs.insert(initialMeta.id)
        defer { processingIDs.remove(initialMeta.id) }

        while true {
            let analyzedAt = now()
            let summary: WatchStoredSessionSummary

            switch kind {
            case .route:
                let routePoints = try loadRoute(sessionID: currentMeta.id)
                let routeSummary = WatchRouteAnalyzer.summarize(routePoints)
                let report = WatchSessionAnalyzer.analyze(samples: [], meta: currentMeta, analyzedAt: analyzedAt)
                if let reportBytes = try? JSONEncoder.watchLiveLink.encode(report) {
                    try writeProtectedData(reportBytes, to: reportURL(currentMeta.id))
                }
                summary = WatchStoredSessionSummary(
                    id: currentMeta.id,
                    meta: currentMeta,
                    totalSets: 0,
                    totalReps: 0,
                    totalHandTravelMeters: 0,
                    peakExplosiveness: 0,
                    routeSummary: routeSummary,
                    isFinalFile: currentFinal,
                    storedAt: analyzedAt
                )

            case .motion:
                let samples = try loadSamples(sessionID: currentMeta.id)
                let metaForAnalysis = currentMeta
                let report = await Task.detached(priority: .userInitiated) {
                    WatchSessionAnalyzer.analyze(samples: samples, meta: metaForAnalysis, analyzedAt: analyzedAt)
                }.value
                guard let reportBytes = try? JSONEncoder.watchLiveLink.encode(report) else {
                    throw .saveFailed
                }
                try writeProtectedData(reportBytes, to: reportURL(currentMeta.id))
                summary = WatchStoredSessionSummary(
                    id: currentMeta.id,
                    meta: currentMeta,
                    totalSets: report.sets.count,
                    totalReps: report.totalReps,
                    totalHandTravelMeters: report.totalHandTravel,
                    peakExplosiveness: report.peakExplosiveness,
                    routeSummary: nil,
                    isFinalFile: currentFinal,
                    storedAt: analyzedAt
                )
            }

            var box = try readIndex()
            // 保护：如果期间已落盘完整文件，旧临时分析不能降级 `isFinalFile`
            if let existing = box.sessions[summary.id], existing.isFinalFile && !summary.isFinalFile {
                latestSummary = existing
            } else {
                box.sessions[summary.id] = summary
                try writeIndex(&box)
                latestSummary = summary
                if let journal {
                    await syncToJournal(summary: summary, journal: journal)
                }
            }

            if let next = rerunQueue.removeValue(forKey: initialMeta.id) {
                currentMeta = next.meta
                currentFinal = currentFinal || next.isFinalFile
            } else {
                break
            }
        }

        guard let latestSummary else { throw .saveFailed }
        return latestSummary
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
              box.sessions.allSatisfy({ $0.key == $0.value.id }) else {
            throw .damagedStore
        }
        return box
    }

    private func writeIndex(_ box: inout IndexBox) throws(TrainingFailure) {
        try ensureProtectedFolder()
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
