import Foundation
import TrainingCore

/// 持久化于 `<Application Support>/training/watch-outbox.json` 的版本化出站队列快照。
struct PhoneOutboxRecord: Codable, Sendable, Equatable {
    static let currentSchema = 1

    let storeSchema: Int
    let minWriterSchema: Int
    let outbox: PhoneSyncOutbox

    init(
        storeSchema: Int = Self.currentSchema,
        minWriterSchema: Int = Self.currentSchema,
        outbox: PhoneSyncOutbox = PhoneSyncOutbox()
    ) {
        self.storeSchema = storeSchema
        self.minWriterSchema = minWriterSchema
        self.outbox = outbox
    }
}

/// 手机端可靠事件出站队列原子持久化存储。
/// 遵循 `docs/production/client.md`：目录、临时文件与目标文件均采用 `.completeUnlessOpen` 保护并排除 iCloud 备份；
/// 遇到损坏文件或更高写入版本要求时抛出 `.damagedStore` 且绝不覆盖原件。
actor PhoneOutboxStore {
    private let folder: URL
    var fileURL: URL { folder.appending(path: "watch-outbox.json") }

    init(
        folder: URL = URL.applicationSupportDirectory
            .appending(path: "training", directoryHint: .isDirectory)
    ) {
        self.folder = folder
    }

    func load() throws(TrainingFailure) -> PhoneSyncOutbox {
        guard let record = try readExistingRecordIfPresent() else {
            return PhoneSyncOutbox()
        }
        return record.outbox
    }

    func save(_ outbox: PhoneSyncOutbox) throws(TrainingFailure) {
        // 若磁盘上已存在损坏或高版本文件，禁止覆盖原件。
        _ = try readExistingRecordIfPresent()

        let record = PhoneOutboxRecord(
            storeSchema: PhoneOutboxRecord.currentSchema,
            minWriterSchema: PhoneOutboxRecord.currentSchema,
            outbox: outbox
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(record)
        } catch {
            throw .saveFailed
        }

        // 写盘前执行候选解码校验，确保不会写出不可读快照。
        _ = try Self.decodeAndValidate(data)

        let fileManager = FileManager.default
        let tempURL = folder.appending(path: ".watch-outbox-\(UUID().uuidString).tmp")
        defer {
            if fileManager.fileExists(atPath: tempURL.path) {
                try? fileManager.removeItem(at: tempURL)
            }
        }

        do {
            try prepareProtectedDirectory(fileManager: fileManager)

            try data.write(to: tempURL, options: [.completeFileProtectionUnlessOpen])
            try applyProtectionAndBackupExclusion(to: tempURL, fileManager: fileManager)

            if fileManager.fileExists(atPath: fileURL.path) {
                _ = try fileManager.replaceItemAt(
                    fileURL,
                    withItemAt: tempURL,
                    backupItemName: nil,
                    options: [.usingNewMetadataOnly]
                )
            } else {
                try fileManager.moveItem(at: tempURL, to: fileURL)
            }

            try applyProtectionAndBackupExclusion(to: fileURL, fileManager: fileManager)
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw .saveFailed
        }
    }

    private func readExistingRecordIfPresent() throws(TrainingFailure) -> PhoneOutboxRecord? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw .unavailable
        }
        return try Self.decodeAndValidate(data)
    }

    private static func decodeAndValidate(_ data: Data) throws(TrainingFailure) -> PhoneOutboxRecord {
        let decoder = JSONDecoder()
        guard let record = try? decoder.decode(PhoneOutboxRecord.self, from: data) else {
            throw .damagedStore
        }
        guard record.storeSchema >= 1,
              record.minWriterSchema >= 1,
              record.minWriterSchema <= PhoneOutboxRecord.currentSchema,
              record.outbox.maxInFlight >= 1,
              record.outbox.backlogWarningThreshold >= 1,
              record.outbox.nextSequence >= 1,
              record.outbox.pending.allSatisfy({ eventID, item in
                  item.envelope.eventID == eventID && item.attemptCount >= 0 && !item.rawData.isEmpty
              }) else {
            throw .damagedStore
        }
        return record
    }

    private func prepareProtectedDirectory(fileManager: FileManager) throws {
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
}
