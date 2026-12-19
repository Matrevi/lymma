import Foundation
import MotionKit

/// 本地训练历史存储错误。
enum HistoryStoreError: Error, Equatable, Sendable {
    case damagedStore
    case saveFailed
}

/// 持久化在手表本地的单条训练回看记录（与 `WorkoutRecap` 同源字段，支持离线复看图表）。
struct WatchWorkoutHistoryItem: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var finishedAt: Date
    var kindRaw: String
    var title: String
    var duration: TimeInterval
    var setReps: [Int]
    var totalReps: Int
    var distanceMeters: Double
    var splitPaces: [Double]
    var averagePace: Double
    var averageHeartRate: Double?
    var heartSeries: [Double]
    var targetMeters: Double?
    var goalReached: Bool

    var kind: SessionKind {
        kindRaw == "route" ? .route : .motion
    }

    var recap: WorkoutRecap {
        WorkoutRecap(
            kind: kind,
            title: title,
            duration: duration,
            setReps: setReps,
            totalReps: totalReps,
            distanceMeters: distanceMeters,
            splitPaces: splitPaces,
            averagePace: averagePace,
            averageHeartRate: averageHeartRate,
            heartSeries: heartSeries,
            targetMeters: targetMeters,
            goalReached: goalReached
        )
    }

    init(id: UUID = UUID(), finishedAt: Date, recap: WorkoutRecap) {
        self.id = id
        self.finishedAt = finishedAt
        self.kindRaw = recap.kind == .route ? "route" : "motion"
        self.title = recap.title
        self.duration = recap.duration
        self.setReps = recap.setReps
        self.totalReps = recap.totalReps
        self.distanceMeters = recap.distanceMeters
        self.splitPaces = recap.splitPaces
        self.averagePace = recap.averagePace
        self.averageHeartRate = recap.averageHeartRate
        self.heartSeries = recap.heartSeries
        self.targetMeters = recap.targetMeters
        self.goalReached = recap.goalReached
    }
}

/// 手表端本地训练历史原子持久化存储。
/// 存放于 `<Application Support>/Recaps/history.json`，最多保留最近 20 条，
/// 目录与文件均启用 `FileProtectionType.completeUnlessOpen` 并排除 iCloud 备份。
/// 遇到损坏或不支持 schema 的文件时抛出 `HistoryStoreError.damagedStore` 且绝不覆盖原损坏字节。
final class WorkoutHistoryStore: Sendable {
    static let maxItems = 20

    static let defaultFolder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Recaps", isDirectory: true)
    }()

    let folder: URL

    var fileURL: URL {
        folder.appendingPathComponent("history.json")
    }

    init(folder: URL = WorkoutHistoryStore.defaultFolder) {
        self.folder = folder
    }

    private struct Envelope: Codable {
        static let currentSchema = 1

        let schema: Int
        var items: [WatchWorkoutHistoryItem]
    }

    func load() throws -> [WatchWorkoutHistoryItem] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return []
        } catch {
            throw HistoryStoreError.damagedStore
        }

        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: data),
              envelope.schema == Envelope.currentSchema,
              envelope.items.allSatisfy(Self.isValid) else {
            throw HistoryStoreError.damagedStore
        }
        return envelope.items
    }

    @discardableResult
    func append(_ item: WatchWorkoutHistoryItem) throws -> [WatchWorkoutHistoryItem] {
        guard Self.isValid(item) else {
            throw HistoryStoreError.saveFailed
        }
        var items = try load()
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        items.sort { $0.finishedAt > $1.finishedAt }
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        try write(items)
        return items
    }

    @discardableResult
    func delete(id: UUID) throws -> [WatchWorkoutHistoryItem] {
        var items = try load()
        items.removeAll { $0.id == id }
        try write(items)
        return items
    }

    func resetDamagedStore() throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: fileURL.path) {
            do {
                try fileManager.removeItem(at: fileURL)
            } catch {
                throw HistoryStoreError.saveFailed
            }
        }
        try write([])
    }

    private static func isValid(_ item: WatchWorkoutHistoryItem) -> Bool {
        guard item.kindRaw == "motion" || item.kindRaw == "route" else { return false }
        guard item.duration.isFinite, item.duration >= 0 else { return false }
        guard item.distanceMeters.isFinite, item.distanceMeters >= 0 else { return false }
        guard item.averagePace.isFinite, item.averagePace >= 0 else { return false }
        guard item.totalReps >= 0, item.setReps.allSatisfy({ $0 >= 0 }) else { return false }
        guard item.splitPaces.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return false }
        guard item.heartSeries.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return false }
        if let hr = item.averageHeartRate, (!hr.isFinite || hr < 0) { return false }
        if let target = item.targetMeters, (!target.isFinite || target < 0) { return false }
        return true
    }

    private func prepareFolder(fileManager: FileManager) throws {
        try fileManager.createDirectory(
            at: folder,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )
        try applyProtectionAndBackupExclusion(to: folder, fileManager: fileManager)
    }

    private func applyProtectionAndBackupExclusion(to url: URL, fileManager: FileManager) throws {
        try fileManager.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: url.path
        )
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
    }

    private func write(_ items: [WatchWorkoutHistoryItem]) throws {
        let fileManager = FileManager.default
        let envelope = Envelope(schema: Envelope.currentSchema, items: items)
        do {
            try prepareFolder(fileManager: fileManager)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(envelope)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
            try applyProtectionAndBackupExclusion(to: fileURL, fileManager: fileManager)
        } catch {
            throw HistoryStoreError.saveFailed
        }
    }
}
