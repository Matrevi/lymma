import Foundation
import TrainingCore

/// Apple Watch 本机力量训练收据。
/// 仅保存于手表受保护目录，其中 `hkWorkoutUUID` 严禁通过 WatchConnectivity 离开本机。
struct WorkoutReceipt: Codable, Sendable, Equatable {
    static let currentStoreSchema = 1

    var storeSchema: Int
    var minWriterSchema: Int
    var activeSessionID: UUID?
    var startedAtUTC: Date?
    var endingIntent: Bool
    var hkWorkoutUUID: UUID?
    var syncLedger: WatchSyncLedger
    var requiresUpgrade: Bool
    var activityKind: WorkoutActivityKind

    static let empty = WorkoutReceipt()

    init(
        storeSchema: Int = WorkoutReceipt.currentStoreSchema,
        minWriterSchema: Int = WorkoutReceipt.currentStoreSchema,
        activeSessionID: UUID? = nil,
        startedAtUTC: Date? = nil,
        endingIntent: Bool = false,
        hkWorkoutUUID: UUID? = nil,
        syncLedger: WatchSyncLedger = WatchSyncLedger(),
        requiresUpgrade: Bool = false,
        activityKind: WorkoutActivityKind = .strength
    ) {
        self.storeSchema = storeSchema
        self.minWriterSchema = minWriterSchema
        self.activeSessionID = activeSessionID
        self.startedAtUTC = startedAtUTC
        self.endingIntent = endingIntent
        self.hkWorkoutUUID = hkWorkoutUUID
        self.syncLedger = syncLedger
        self.requiresUpgrade = requiresUpgrade
        self.activityKind = activityKind
    }

    enum CodingKeys: String, CodingKey {
        case storeSchema
        case minWriterSchema
        case activeSessionID
        case startedAtUTC
        case endingIntent
        case hkWorkoutUUID
        case syncLedger
        case requiresUpgrade
        case activityKind
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.storeSchema = try container.decode(Int.self, forKey: .storeSchema)
        self.minWriterSchema = try container.decode(Int.self, forKey: .minWriterSchema)
        self.activeSessionID = try container.decodeIfPresent(UUID.self, forKey: .activeSessionID)
        self.startedAtUTC = try container.decodeIfPresent(Date.self, forKey: .startedAtUTC)
        self.endingIntent = try container.decode(Bool.self, forKey: .endingIntent)
        self.hkWorkoutUUID = try container.decodeIfPresent(UUID.self, forKey: .hkWorkoutUUID)
        self.syncLedger = try container.decode(WatchSyncLedger.self, forKey: .syncLedger)
        self.requiresUpgrade = try container.decodeIfPresent(Bool.self, forKey: .requiresUpgrade) ?? false
        self.activityKind = try container.decodeIfPresent(WorkoutActivityKind.self, forKey: .activityKind) ?? .strength
    }

    var isSupportedForCurrentWriter: Bool {
        storeSchema >= 1 && minWriterSchema >= 1 && minWriterSchema <= Self.currentStoreSchema
    }
}

/// 原子持久化 `<Application Support>/training/receipt.json`。
/// 遵循 `docs/production/client.md`：
/// - 目录、临时文件与正式文件均使用 `NSFileProtectionCompleteUnlessOpen` 与 `isExcludedFromBackup = true`。
/// - 若正式文件损坏或来自不兼容新版本（`minWriterSchema > 1`），抛 `TrainingFailure.damagedStore` 且绝不覆盖原件。
actor WorkoutReceiptStore {
    static let defaultFolder: URL = URL.applicationSupportDirectory
        .appending(path: "training", directoryHint: .isDirectory)

    private let folder: URL
    private let fileManager: FileManager

    nonisolated var receiptFileURL: URL {
        folder.appending(path: "receipt.json", directoryHint: .notDirectory)
    }

    init(
        folder: URL = WorkoutReceiptStore.defaultFolder,
        fileManager: FileManager = .default
    ) {
        self.folder = folder
        self.fileManager = fileManager
    }

    func load() throws(TrainingFailure) -> WorkoutReceipt {
        guard fileManager.fileExists(atPath: receiptFileURL.path) else {
            return .empty
        }
        return try readExistingReceipt()
    }

    func save(_ receipt: WorkoutReceipt) throws(TrainingFailure) {
        guard receipt.isSupportedForCurrentWriter else {
            throw .invalidInput
        }
        // 保护已有损坏或较新版本收据，绝不静默覆盖原件。
        if fileManager.fileExists(atPath: receiptFileURL.path) {
            _ = try readExistingReceipt()
        }
        try writeAtomically(receipt)
    }

    @discardableResult
    func update(
        _ mutate: (inout WorkoutReceipt) -> Void
    ) throws(TrainingFailure) -> WorkoutReceipt {
        var current = try load()
        mutate(&current)
        guard current.isSupportedForCurrentWriter else {
            throw .invalidInput
        }
        try writeAtomically(current)
        return current
    }

    @discardableResult
    func clearActiveSession(keepingLedger: Bool) throws(TrainingFailure) -> WorkoutReceipt {
        try update { receipt in
            receipt.activeSessionID = nil
            receipt.startedAtUTC = nil
            receipt.endingIntent = false
            receipt.hkWorkoutUUID = nil
            receipt.activityKind = .strength
            if !keepingLedger {
                receipt.syncLedger = WatchSyncLedger()
                receipt.requiresUpgrade = false
            }
        }
    }

    // MARK: - Private

    private func readExistingReceipt() throws(TrainingFailure) -> WorkoutReceipt {
        let data: Data
        do {
            data = try Data(contentsOf: receiptFileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return .empty
        } catch CocoaError.fileReadNoPermission {
            throw .unavailable
        } catch {
            throw .unavailable
        }

        guard let decoded = try? JSONDecoder().decode(WorkoutReceipt.self, from: data),
              decoded.isSupportedForCurrentWriter else {
            throw .damagedStore
        }
        return decoded
    }

    private func writeAtomically(_ receipt: WorkoutReceipt) throws(TrainingFailure) {
        let encodedData: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            encodedData = try encoder.encode(receipt)
            let verified = try JSONDecoder().decode(WorkoutReceipt.self, from: encodedData)
            guard verified.isSupportedForCurrentWriter else {
                throw TrainingFailure.invalidInput
            }
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw .saveFailed
        }

        do {
            try ensureProtectedDirectory()
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw .saveFailed
        }

        var tempURL = folder.appending(
            path: ".receipt.\(UUID().uuidString).tmp",
            directoryHint: .notDirectory
        )
        do {
            try encodedData.write(to: tempURL, options: [.completeFileProtectionUnlessOpen])
            try applyProtectionAndExcludeBackup(to: &tempURL)

            if fileManager.fileExists(atPath: receiptFileURL.path) {
                _ = try fileManager.replaceItemAt(
                    receiptFileURL,
                    withItemAt: tempURL,
                    backupItemName: nil,
                    options: [.usingNewMetadataOnly]
                )
            } else {
                try fileManager.moveItem(at: tempURL, to: receiptFileURL)
            }

            var finalURL = receiptFileURL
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
}
