import Foundation
import Testing
import TrainingCore
@testable import LymmaWatch

private func makeTemporaryReceiptFolder() -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "lymma-receipt-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
}

@Test func receiptStoreAtomicSaveReloadAndBackupExclusion() async throws {
    let folder = makeTemporaryReceiptFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = WorkoutReceiptStore(folder: folder)

    // 首次读取不存在文件返回空收据，且不提前创建文件。
    let initial = try await store.load()
    #expect(initial == .empty)
    #expect(!FileManager.default.fileExists(atPath: store.receiptFileURL.path))

    let sessionID = UUID()
    let setID = UUID()
    let hkUUID = UUID()
    let startDate = Date(timeIntervalSince1970: 1_766_044_800)

    var ledger = WatchSyncLedger()
    ledger.linkSession(sessionID)
    let confirmation = try TrainingEvent.Confirmation(
        setID: setID,
        revision: 1,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        confirmedReps: 8,
        restUntilUTC: startDate.addingTimeInterval(60)
    )
    let envelope = try SyncEnvelope(
        sessionID: sessionID,
        source: .phone,
        sequence: 1,
        elapsedMs: 12_000,
        recordedAtUTC: startDate.addingTimeInterval(9),
        payload: .setConfirmed(confirmation)
    )
    let outcome = ledger.receive(
        try envelope.encoded(),
        now: startDate.addingTimeInterval(9),
        clockSkewSeconds: 0,
        currentElapsedMs: 12_000
    )
    guard case .applied = outcome else {
        Issue.record("Expected applied ledger outcome")
        return
    }

    let receipt = WorkoutReceipt(
        activeSessionID: sessionID,
        startedAtUTC: startDate,
        endingIntent: true,
        hkWorkoutUUID: hkUUID,
        syncLedger: ledger
    )
    try await store.save(receipt)

    let reloaded = try await store.load()
    #expect(reloaded == receipt)
    #expect(reloaded.hkWorkoutUUID == hkUUID)
    #expect(reloaded.syncLedger.lastConfirmedReps == 8)

    // 校验目录和文件均设置 isExcludedFromBackup = true（docs/production/client.md:31）。
    let folderValues = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    let fileValues = try store.receiptFileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(folderValues.isExcludedFromBackup == true)
    #expect(fileValues.isExcludedFromBackup == true)

    // 校验二次原子替换仍保留排除备份属性并正确更新。
    let updated = try await store.update { current in
        current.endingIntent = false
    }
    #expect(updated.endingIntent == false)
    #expect(updated.hkWorkoutUUID == hkUUID)
    let fileValuesAfterReplace = try store.receiptFileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(fileValuesAfterReplace.isExcludedFromBackup == true)
}

@Test func receiptStoreCorruptFileThrowsDamagedStoreWithoutOverwriting() async throws {
    let folder = makeTemporaryReceiptFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let store = WorkoutReceiptStore(folder: folder)
    let corruptBytes = Data("{corrupt-json-bytes-must-survive".utf8)
    try corruptBytes.write(to: store.receiptFileURL)

    do {
        _ = try await store.load()
        Issue.record("Expected load() to throw TrainingFailure.damagedStore")
    } catch let error {
        #expect(error == .damagedStore)
    }

    do {
        try await store.save(.empty)
        Issue.record("Expected save() not to overwrite corrupt file")
    } catch let error {
        #expect(error == .damagedStore)
    }

    do {
        _ = try await store.clearActiveSession(keepingLedger: false)
        Issue.record("Expected clearActiveSession() not to overwrite corrupt file")
    } catch let error {
        #expect(error == .damagedStore)
    }

    let bytesAfter = try Data(contentsOf: store.receiptFileURL)
    #expect(bytesAfter == corruptBytes)
}

@Test func receiptStoreUnsupportedFutureMinWriterSchemaPreservesOriginalBytes() async throws {
    let folder = makeTemporaryReceiptFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let store = WorkoutReceiptStore(folder: folder)

    let futureReceipt = WorkoutReceipt(
        storeSchema: 2,
        minWriterSchema: 2,
        activeSessionID: UUID(),
        startedAtUTC: Date(timeIntervalSince1970: 1_766_044_800),
        endingIntent: true,
        hkWorkoutUUID: nil,
        syncLedger: WatchSyncLedger()
    )
    let futureBytes = try JSONEncoder().encode(futureReceipt)
    try futureBytes.write(to: store.receiptFileURL)

    do {
        _ = try await store.load()
        Issue.record("Expected load() to reject minWriterSchema > 1")
    } catch let error {
        #expect(error == .damagedStore)
    }

    do {
        try await store.save(.empty)
        Issue.record("Expected save() to reject overwriting newer schema")
    } catch let error {
        #expect(error == .damagedStore)
    }

    #expect(try Data(contentsOf: store.receiptFileURL) == futureBytes)
}

@Test func receiptStoreClearActiveSessionRespectsKeepingLedger() async throws {
    let folder = makeTemporaryReceiptFolder()
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = WorkoutReceiptStore(folder: folder)
    let sessionID = UUID()
    var ledger = WatchSyncLedger()
    ledger.linkSession(sessionID)

    let saved = WorkoutReceipt(
        activeSessionID: sessionID,
        startedAtUTC: Date(timeIntervalSince1970: 1_766_044_800),
        endingIntent: true,
        hkWorkoutUUID: UUID(),
        syncLedger: ledger
    )
    try await store.save(saved)

    let kept = try await store.clearActiveSession(keepingLedger: true)
    #expect(kept.activeSessionID == nil)
    #expect(kept.startedAtUTC == nil)
    #expect(kept.endingIntent == false)
    #expect(kept.hkWorkoutUUID == nil)
    #expect(kept.syncLedger.linkedSessionID == sessionID)

    let cleared = try await store.clearActiveSession(keepingLedger: false)
    #expect(cleared.syncLedger.linkedSessionID == nil)
}
