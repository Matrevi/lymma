import Foundation
import TrainingCore

/// 待传输的受保护表端辅助文件条目（如 `.lwr1` 有氧路线、`.mtrace.jsonl` 运动轨迹导出）。
/// 严格隔离于 `lymmaEvent` 与 `receipt.json`。
struct PendingWatchFile: Codable, Sendable, Equatable {
    let id: UUID
    let fileName: String
    let kind: String
    let sessionID: UUID
    let createdAtUTC: Date
    var attemptCount: Int
    var nextRetryAtUTC: Date?

    var transferMetadata: [String: String] {
        [
            ConnectivityKeys.fileKindKey: kind,
            ConnectivityKeys.fileSessionIDKey: sessionID.uuidString,
        ]
    }
}

/// 待传输的受保护腕部候选片段摘要条目（`transferUserInfo["lymmaSegment"]`）。
/// 严格隔离于 `lymmaEvent` 与 `receipt.json`。
struct PendingWatchSegment: Codable, Sendable, Equatable {
    let eventID: UUID
    let rawData: Data
    let createdAtUTC: Date
    var attemptCount: Int
    var nextRetryAtUTC: Date?
}

/// Apple Watch 持久化出站队列清单（`<Application Support>/training/outbox/outbox-manifest.json`）。
private struct WatchOutboxManifest: Codable, Sendable, Equatable {
    static let currentSchema = 1

    var schema: Int
    var files: [PendingWatchFile]
    var segments: [PendingWatchSegment]

    static let empty = WatchOutboxManifest(schema: currentSchema, files: [], segments: [])

    init(
        schema: Int = WatchOutboxManifest.currentSchema,
        files: [PendingWatchFile] = [],
        segments: [PendingWatchSegment] = []
    ) {
        self.schema = schema
        self.files = files
        self.segments = segments
    }

    var isSupportedForCurrentWriter: Bool {
        schema == Self.currentSchema
    }
}

/// Apple Watch 持久化、受保护的辅助文件与复盘片段出站存储。
/// - 目录、临时文件、数据文件与清单均使用 `FileProtectionType.completeUnlessOpen` 与 `isExcludedFromBackup = true`。
/// - 严格隔离于 `lymmaEvent` 与 `receipt.json`。
/// - 清单损坏时不崩溃、不阻断训练保存，并将损坏原件备份隔离后安全恢复。
actor WatchOutboxStore {
    static let defaultFolder: URL = URL.applicationSupportDirectory
        .appending(path: "training", directoryHint: .isDirectory)
        .appending(path: "outbox", directoryHint: .isDirectory)

    static let maxPendingSegments = 50
    static let maxBackoffSeconds: TimeInterval = 300.0

    private let folder: URL
    private let fileManager: FileManager

    nonisolated var folderURL: URL {
        folder
    }

    nonisolated var manifestFileURL: URL {
        folder.appending(path: "outbox-manifest.json", directoryHint: .notDirectory)
    }

    init(
        folder: URL = WatchOutboxStore.defaultFolder,
        fileManager: FileManager = .default
    ) {
        self.folder = folder
        self.fileManager = fileManager
    }

    // MARK: - Durable Auxiliary Files (.lwr1 / .mtrace.jsonl)

    /// 原子写入受保护辅助文件至 `outbox/` 并持久化更新 `outbox-manifest.json`。
    func stageFile(
        data: Data,
        fileExtension: String,
        kind: String,
        sessionID: UUID,
        now: Date
    ) throws(TrainingFailure) -> (PendingWatchFile, URL) {
        // 先读取并校验现有清单：若清单处于锁屏不可读等 I/O 异常状态，拒绝覆盖原清单且不残留孤立文件。
        var manifest = try loadManifestStrict()

        let entryID = UUID()
        let cleanExtension = Self.sanitizedExtension(fileExtension)
        let cleanKind = Self.sanitizedPathComponent(kind, fallback: "aux")
        let fileName = "lymma-\(cleanKind)-\(sessionID.uuidString.lowercased())-\(entryID.uuidString.lowercased()).\(cleanExtension)"
        let targetURL = fileURL(forFileName: fileName)

        try writeProtectedAtomically(data, to: targetURL, tempPrefix: "aux")

        let entry = PendingWatchFile(
            id: entryID,
            fileName: fileName,
            kind: kind,
            sessionID: sessionID,
            createdAtUTC: now,
            attemptCount: 0,
            nextRetryAtUTC: nil
        )
        manifest.files.append(entry)

        do {
            try writeManifestAtomically(manifest)
        } catch {
            try? fileManager.removeItem(at: targetURL)
            throw error
        }

        return (entry, targetURL)
    }

    /// 加载待发文件清单，过滤磁盘上已不存在的陈旧条目，返回 `(entry, fileURL)` 列表。
    func pendingFiles() -> [(PendingWatchFile, URL)] {
        guard var manifest = try? loadManifestStrict() else {
            return []
        }
        var existingPairs: [(PendingWatchFile, URL)] = []
        var keptEntries: [PendingWatchFile] = []
        existingPairs.reserveCapacity(manifest.files.count)
        keptEntries.reserveCapacity(manifest.files.count)

        for entry in manifest.files {
            let url = fileURL(forFileName: entry.fileName)
            if fileManager.fileExists(atPath: url.path) {
                keptEntries.append(entry)
                existingPairs.append((entry, url))
            }
        }

        if keptEntries.count != manifest.files.count {
            manifest.files = keptEntries
            try? writeManifestAtomically(manifest)
        }

        return existingPairs
    }

    /// 在 `didFinish(fileTransfer:error:nil)` 后同时删除数据文件与清单条目。
    func removeFile(matchingURL fileURL: URL) {
        guard var manifest = try? loadManifestStrict() else { return }
        var removedAny = false

        manifest.files.removeAll { entry in
            guard matches(entry: entry, targetURL: fileURL) else {
                return false
            }
            removedAny = true
            let entryURL = self.fileURL(forFileName: entry.fileName)
            try? fileManager.removeItem(at: entryURL)
            return true
        }

        if removedAny {
            try? writeManifestAtomically(manifest)
        }
    }

    /// 传输失败时递增 `attemptCount` 并写入指数退避 `nextRetryAtUTC`（2 s, 4 s, 8 s, ... 最大 300 s），保留文件。
    func markFileTransferFailed(matchingURL fileURL: URL, now: Date) {
        guard var manifest = try? loadManifestStrict() else { return }
        var didUpdate = false

        for idx in manifest.files.indices {
            if matches(entry: manifest.files[idx], targetURL: fileURL) {
                manifest.files[idx].attemptCount += 1
                let delay = Self.backoffSeconds(forAttempt: manifest.files[idx].attemptCount)
                manifest.files[idx].nextRetryAtUTC = now.addingTimeInterval(delay)
                didUpdate = true
            }
        }

        if didUpdate {
            try? writeManifestAtomically(manifest)
        }
    }

    // MARK: - Durable Segment Summaries (lymmaSegment)

    /// 按 `eventID` 去重并持久化写入 `outbox-manifest.json`（有界最多保留 50 条）。
    func enqueueSegment(
        eventID: UUID,
        rawData: Data,
        now: Date
    ) throws(TrainingFailure) {
        var manifest = try loadManifestStrict()
        if manifest.segments.contains(where: { $0.eventID == eventID }) {
            return
        }

        let entry = PendingWatchSegment(
            eventID: eventID,
            rawData: rawData,
            createdAtUTC: now,
            attemptCount: 0,
            nextRetryAtUTC: nil
        )
        manifest.segments.append(entry)

        if manifest.segments.count > Self.maxPendingSegments {
            let overflow = manifest.segments.count - Self.maxPendingSegments
            manifest.segments.removeFirst(overflow)
        }

        try writeManifestAtomically(manifest)
    }

    /// 返回当前持久化待发的 `lymmaSegment` 摘要列表。
    func pendingSegments() -> [PendingWatchSegment] {
        (try? loadManifestStrict())?.segments ?? []
    }

    /// 在 `didFinish(userInfoTransfer:error:nil)` 后从持久化清单移除对应摘要。
    func removeSegment(eventID: UUID) {
        guard var manifest = try? loadManifestStrict() else { return }
        let before = manifest.segments.count
        manifest.segments.removeAll { $0.eventID == eventID }
        if manifest.segments.count != before {
            try? writeManifestAtomically(manifest)
        }
    }

    /// 摘要传输失败时应用指数退避，保留离线摘要绝不丢弃。
    func markSegmentFailed(eventID: UUID, now: Date) {
        guard var manifest = try? loadManifestStrict() else { return }
        var didUpdate = false

        for idx in manifest.segments.indices where manifest.segments[idx].eventID == eventID {
            manifest.segments[idx].attemptCount += 1
            let delay = Self.backoffSeconds(forAttempt: manifest.segments[idx].attemptCount)
            manifest.segments[idx].nextRetryAtUTC = now.addingTimeInterval(delay)
            didUpdate = true
        }

        if didUpdate {
            try? writeManifestAtomically(manifest)
        }
    }

    // MARK: - Shared Helpers

    nonisolated static func backoffSeconds(forAttempt attemptCount: Int) -> TimeInterval {
        let effectiveAttempt = max(1, attemptCount)
        let exponent = min(effectiveAttempt - 1, 8)
        return min(maxBackoffSeconds, Double(1 << exponent) * 2.0)
    }

    nonisolated static func canonicalFileURL(_ url: URL) -> URL {
        let standardized = url.standardizedFileURL
        let parent = standardized.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        return parent
            .appending(path: standardized.lastPathComponent, directoryHint: .notDirectory)
            .standardizedFileURL
    }

    // MARK: - Private Storage & Corrupt Manifest Safety

    private func fileURL(forFileName fileName: String) -> URL {
        folder.appending(path: fileName, directoryHint: .notDirectory).standardizedFileURL
    }

    private func matches(entry: PendingWatchFile, targetURL: URL) -> Bool {
        let entryURL = fileURL(forFileName: entry.fileName)
        if entryURL.standardizedFileURL == targetURL.standardizedFileURL {
            return true
        }
        if Self.canonicalFileURL(entryURL) == Self.canonicalFileURL(targetURL) {
            return true
        }
        // 兼容 watchOS 应用更新后沙盒容器 UUID 迁移：entry.fileName 内含唯一 entryID UUID 且限定同级目录名匹配。
        let standardizedTarget = targetURL.standardizedFileURL
        return standardizedTarget.lastPathComponent == entry.fileName
            && standardizedTarget.deletingLastPathComponent().lastPathComponent == folder.lastPathComponent
    }

    /// 严格区分「不存在」（返回空）、「读取失败/受锁屏保护」（抛 `.unavailable` 绝不覆写）与「字节损坏」（隔离备份后返回空）。
    private func loadManifestStrict() throws(TrainingFailure) -> WatchOutboxManifest {
        let data: Data
        do {
            data = try Data(contentsOf: manifestFileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .empty
        } catch {
            throw .unavailable
        }

        let decoder = JSONDecoder()
        if let decoded = try? decoder.decode(WatchOutboxManifest.self, from: data),
           decoded.isSupportedForCurrentWriter {
            return decoded
        }

        // 清单损坏或版本不兼容：保留损坏备份，不崩溃也不阻断后续训练保存与新出站入队。
        quarantineCorruptManifest()
        return .empty
    }

    private func quarantineCorruptManifest() {
        guard fileManager.fileExists(atPath: manifestFileURL.path) else { return }
        var backupURL = folder.appending(
            path: "outbox-manifest.corrupt-\(UUID().uuidString.prefix(8).lowercased()).json",
            directoryHint: .notDirectory
        )
        do {
            try fileManager.moveItem(at: manifestFileURL, to: backupURL)
            try? applyProtectionAndExcludeBackup(to: &backupURL)
        } catch {
            // 隔离失败时保持静默降级，绝不崩溃或阻断训练保存。
        }
    }

    private func writeManifestAtomically(_ manifest: WatchOutboxManifest) throws(TrainingFailure) {
        let encodedData: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            encodedData = try encoder.encode(manifest)
            let verified = try JSONDecoder().decode(WatchOutboxManifest.self, from: encodedData)
            guard verified.isSupportedForCurrentWriter else {
                throw TrainingFailure.invalidInput
            }
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw .saveFailed
        }

        try writeProtectedAtomically(encodedData, to: manifestFileURL, tempPrefix: "outbox-manifest")
    }

    private func writeProtectedAtomically(
        _ data: Data,
        to targetURL: URL,
        tempPrefix: String
    ) throws(TrainingFailure) {
        do {
            try ensureProtectedDirectory()
        } catch {
            throw .saveFailed
        }

        var tempURL = folder.appending(
            path: ".\(tempPrefix).\(UUID().uuidString).tmp",
            directoryHint: .notDirectory
        )
        do {
            try data.write(to: tempURL, options: [.completeFileProtectionUnlessOpen])
            try applyProtectionAndExcludeBackup(to: &tempURL)

            if fileManager.fileExists(atPath: targetURL.path) {
                _ = try fileManager.replaceItemAt(
                    targetURL,
                    withItemAt: tempURL,
                    backupItemName: nil,
                    options: [.usingNewMetadataOnly]
                )
            } else {
                try fileManager.moveItem(at: tempURL, to: targetURL)
            }

            var finalURL = targetURL
            try applyProtectionAndExcludeBackup(to: &finalURL)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw .saveFailed
        }
    }

    private func ensureProtectedDirectory() throws {
        try fileManager.createDirectory(
            at: folder,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )
        var directoryURL = folder
        try applyProtectionAndExcludeBackup(to: &directoryURL)
    }

    private func applyProtectionAndExcludeBackup(to url: inout URL) throws {
        try fileManager.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: url.path
        )
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try url.setResourceValues(resourceValues)
    }

    private static func sanitizedExtension(_ raw: String) -> String {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        let cleaned = String(trimmed.unicodeScalars.filter { allowed.contains($0) })
        guard !cleaned.isEmpty, !cleaned.contains("..") else {
            return "bin"
        }
        return cleaned
    }

    private static func sanitizedPathComponent(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = String(trimmed.unicodeScalars.filter { allowed.contains($0) }).lowercased()
        return cleaned.isEmpty ? fallback : cleaned
    }
}
