import Foundation
import Testing
import TrainingCore

private func syncFixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json",
                                             subdirectory: "Fixtures/Sync"))
    return try Data(contentsOf: url)
}

private let fixtureSessionID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
private let fixtureSetID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
private let fixtureConfirmedEventID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
private let fixtureDeletedEventID = UUID(uuidString: "00000000-0000-4000-8000-000000000011")!
private let fixtureAckEventID = UUID(uuidString: "00000000-0000-4000-8000-000000000021")!

private func utcDate(_ iso: String) -> Date {
    try! Date.ISO8601FormatStyle(timeZone: .gmt).parse(iso)
}

// MARK: - TrainingEvent Construction & Equality

@Test func trainingEventInitValidatesInvariantsAndRoundTrips() throws {
    let issued = utcDate("2026-12-18T08:00:09Z")
    let rest = utcDate("2026-12-18T08:01:00Z")
    let confirmation = try TrainingEvent.Confirmation(
        setID: fixtureSetID,
        revision: 1,
        exerciseID: "bodyweight-squat",
        exerciseVersion: 1,
        confirmedReps: 8,
        restUntilUTC: rest
    )
    let event = try TrainingEvent(
        eventID: fixtureConfirmedEventID,
        sessionID: fixtureSessionID,
        sequence: 1,
        elapsedMs: 69_000,
        recordedAtUTC: issued,
        payload: confirmation
    )
    let fromFixture = try TrainingEvent.decode(try syncFixture("set-confirmed-v1"), for: fixtureSessionID)
    #expect(event == fromFixture)
    #expect(event.payload == fromFixture.payload)

    #expect(throws: TrainingFailure.invalidInput) {
        _ = try TrainingEvent.Confirmation(
            setID: fixtureSetID, revision: 0, exerciseID: "squat", exerciseVersion: 1, confirmedReps: 8
        )
    }
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try TrainingEvent.Confirmation(
            setID: fixtureSetID, revision: 1, exerciseID: "   ", exerciseVersion: 1, confirmedReps: 8
        )
    }
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try TrainingEvent(
            sessionID: fixtureSessionID, sequence: 0, elapsedMs: 1000, recordedAtUTC: issued, payload: confirmation
        )
    }
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try TrainingEvent(
            sessionID: fixtureSessionID, sequence: 1, elapsedMs: -1, recordedAtUTC: issued, payload: confirmation
        )
    }
}

// MARK: - SyncEnvelope Decoding & Error Precedence

@Test func syncEnvelopeDecodesAllV1FixturesAndRoundTrips() throws {
    for name in ["set-confirmed-v1", "set-deleted-v1", "ack-v1"] {
        let raw = try syncFixture(name)
        let envelope = try SyncEnvelope.decode(raw, expectedSessionID: fixtureSessionID)
        let reencoded = try envelope.encoded()
        let originalObj = try JSONSerialization.jsonObject(with: raw) as? NSDictionary
        let roundTripObj = try JSONSerialization.jsonObject(with: reencoded) as? NSDictionary
        #expect(originalObj != nil && originalObj == roundTripObj)

        // Codable persistence round-trip
        let persisted = try JSONEncoder().encode(envelope)
        let restored = try JSONDecoder().decode(SyncEnvelope.self, from: persisted)
        #expect(restored == envelope)
    }

    let deleted = try SyncEnvelope.decode(try syncFixture("set-deleted-v1"), expectedSessionID: fixtureSessionID)
    #expect(deleted.eventID == fixtureDeletedEventID)
    #expect(deleted.kind == .setDeleted)
    #expect(deleted.source == .phone)
    #expect(deleted.payload == .setDeleted(SetDeletion(setID: fixtureSetID, revision: 2)))

    let ack = try SyncEnvelope.decode(try syncFixture("ack-v1"), expectedSessionID: fixtureSessionID)
    #expect(ack.eventID == fixtureAckEventID)
    #expect(ack.kind == .ack)
    #expect(ack.source == .watch)
    #expect(ack.payload == .ack(EventAck(ackedEventID: fixtureConfirmedEventID)))
}

@Test func syncEnvelopeDistinguishesUnsupportedSchemaAndKindBeforeGenericDecode() throws {
    // Future schema 2 with completely alien payload structure
    let futureSchema = Data(#"{"schema": 2, "futureField": true}"#.utf8)
    #expect(throws: SyncDecodeError.unsupportedSchema(2)) {
        _ = try SyncEnvelope.decode(futureSchema, expectedSessionID: fixtureSessionID)
    }

    // Unknown v1 kind with alien payload
    let futureKind = Data(#"{"schema": 1, "kind": "setNoteAdded", "payload": {"note": "felt light"}}"#.utf8)
    #expect(throws: SyncDecodeError.unsupportedKind("setNoteAdded")) {
        _ = try SyncEnvelope.decode(futureKind, expectedSessionID: fixtureSessionID)
    }

    // Wrong source
    let rawConfirmed = String(decoding: try syncFixture("set-confirmed-v1"), as: UTF8.self)
    let wrongSourceConfirmed = rawConfirmed.replacingOccurrences(of: "\"phone\"", with: "\"watch\"")
    #expect(throws: SyncDecodeError.wrongSource(expected: .phone, actual: .watch)) {
        _ = try SyncEnvelope.decode(Data(wrongSourceConfirmed.utf8), expectedSessionID: fixtureSessionID)
    }

    let rawAck = String(decoding: try syncFixture("ack-v1"), as: UTF8.self)
    let wrongSourceAck = rawAck.replacingOccurrences(of: "\"watch\"", with: "\"phone\"")
    #expect(throws: SyncDecodeError.wrongSource(expected: .watch, actual: .phone)) {
        _ = try SyncEnvelope.decode(Data(wrongSourceAck.utf8), expectedSessionID: fixtureSessionID)
    }

    // Session mismatch
    let otherSession = UUID()
    #expect(throws: SyncDecodeError.sessionMismatch(expected: otherSession, actual: fixtureSessionID)) {
        _ = try SyncEnvelope.decode(try syncFixture("set-confirmed-v1"), expectedSessionID: otherSession)
    }

    // Non-UTC / fractional timestamp rejected
    let nonUTC = rawConfirmed.replacingOccurrences(of: "08:00:09Z", with: "08:00:09+00:00")
    #expect(throws: SyncDecodeError.invalidPayload) {
        _ = try SyncEnvelope.decode(Data(nonUTC.utf8), expectedSessionID: fixtureSessionID)
    }
    let fractionalRest = rawConfirmed.replacingOccurrences(of: "08:01:00Z", with: "08:01:00.500Z")
    #expect(throws: SyncDecodeError.invalidPayload) {
        _ = try SyncEnvelope.decode(Data(fractionalRest.utf8), expectedSessionID: fixtureSessionID)
    }

    // Backward-compatible optional extra field is ignored
    let withExtraField = rawConfirmed.replacingOccurrences(
        of: "\"confirmedReps\": 8,",
        with: "\"confirmedReps\": 8, \"futureOptionalNote\": \"ok\","
    )
    let decodedExtra = try SyncEnvelope.decode(Data(withExtraField.utf8), expectedSessionID: fixtureSessionID)
    #expect(decodedExtra.eventID == fixtureConfirmedEventID)
}

// MARK: - WatchSyncLedger State Machine

@Test func watchLedgerRequiresExplicitLinkAndHandlesUnknownVersionWithoutAck() throws {
    var ledger = WatchSyncLedger()
    let now = utcDate("2026-12-18T08:00:10Z")
    let confirmedData = try syncFixture("set-confirmed-v1")

    // Unlinked rejects without ack
    let unlinkedResult = ledger.receive(confirmedData, now: now, currentElapsedMs: 70_000)
    #expect(unlinkedResult == .sessionMismatch)
    #expect(ledger.sets.isEmpty)
    #expect(ledger.nextAckSequence == 1)

    // Wrong session rejects without ack
    ledger.linkSession(UUID())
    let wrongSessionResult = ledger.receive(confirmedData, now: now, currentElapsedMs: 70_000)
    #expect(wrongSessionResult == .sessionMismatch)

    // Link correct session and apply set 1
    ledger.linkSession(fixtureSessionID)
    let applied = ledger.receive(confirmedData, now: now, currentElapsedMs: 70_000)
    guard case .applied(let ack, let restUpdated) = applied else {
        Issue.record("Expected applied outcome, got \(applied)")
        return
    }
    #expect(restUpdated)
    #expect(ack.source == .watch)
    #expect(ack.sequence == 1)
    #expect(ack.payload == .ack(EventAck(ackedEventID: fixtureConfirmedEventID)))
    #expect(ledger.activeSetID == fixtureSetID)
    #expect(ledger.lastConfirmedReps == 8)
    #expect(ledger.lastConfirmedExerciseID == "bodyweight-squat")
    #expect(ledger.activeRestUntilUTC == utcDate("2026-12-18T08:01:00Z"))

    // Unknown schema sets requiresUpgrade, preserves existing sets, mints no ack
    let futureSchema = Data(#"{"schema": 3, "eventID": "00000000-0000-4000-8000-000000000099"}"#.utf8)
    let upgradeResult = ledger.receive(futureSchema, now: now, currentElapsedMs: 71_000)
    #expect(upgradeResult == .requiresUpgrade)
    #expect(ledger.requiresUpgrade)
    #expect(ledger.sets.count == 1)
    #expect(ledger.nextAckSequence == 2) // unchanged
}

@Test func watchLedgerDedupConflictEditAndLateHistoricalSetRules() throws {
    var ledger = WatchSyncLedger(linkedSessionID: fixtureSessionID)
    let now = utcDate("2026-12-18T08:00:10Z")
    let confirmedData = try syncFixture("set-confirmed-v1")

    // Apply v1
    guard case .applied(_, let firstRest) = ledger.receive(confirmedData, now: now, currentElapsedMs: 70_000) else {
        Issue.record("Expected first apply")
        return
    }
    #expect(firstRest)

    // Clear rest locally, then replay exact same event -> duplicate ack, NO rest restart
    ledger.clearRest()
    #expect(ledger.activeRestUntilUTC == nil)
    guard case .duplicate(let dupAck) = ledger.receive(confirmedData, now: now, currentElapsedMs: 71_000) else {
        Issue.record("Expected duplicate")
        return
    }
    #expect(dupAck.payload == .ack(EventAck(ackedEventID: fixtureConfirmedEventID)))
    #expect(ledger.activeRestUntilUTC == nil)

    // Same eventID with modified reps -> conflict, no ack, no overwrite
    let tampered = String(decoding: confirmedData, as: UTF8.self)
        .replacingOccurrences(of: "\"confirmedReps\": 8", with: "\"confirmedReps\": 12")
    let conflictResult = ledger.receive(Data(tampered.utf8), now: now, currentElapsedMs: 72_000)
    #expect(conflictResult == .conflict)
    #expect(ledger.lastConfirmedReps == 8)

    // Edit existing set (revision 2) -> updates reps, does NOT restart formal rest!
    let editEnvelope = try SyncEnvelope(
        eventID: UUID(),
        sessionID: fixtureSessionID,
        source: .phone,
        sequence: 2,
        elapsedMs: 80_000,
        recordedAtUTC: utcDate("2026-12-18T08:00:20Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: fixtureSetID,
            revision: 2,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 9,
            restUntilUTC: utcDate("2026-12-18T08:02:00Z")
        ))
    )
    let editOutcome = ledger.receive(try editEnvelope.encoded(), now: utcDate("2026-12-18T08:00:21Z"), currentElapsedMs: 81_000)
    guard case .applied(_, let editRestUpdated) = editOutcome else {
        Issue.record("Expected edit apply")
        return
    }
    #expect(!editRestUpdated)
    #expect(ledger.lastConfirmedReps == 9)
    #expect(ledger.activeRestUntilUTC == nil)

    // Confirm a newer set 2 with active rest
    let set2ID = UUID()
    let set2Env = try SyncEnvelope(
        eventID: UUID(),
        sessionID: fixtureSessionID,
        source: .phone,
        sequence: 3,
        elapsedMs: 140_000,
        recordedAtUTC: utcDate("2026-12-18T08:01:20Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: set2ID,
            revision: 1,
            exerciseID: "dumbbell-curl",
            exerciseVersion: 1,
            confirmedReps: 10,
            restUntilUTC: utcDate("2026-12-18T08:02:20Z")
        ))
    )
    let set2Outcome = ledger.receive(try set2Env.encoded(), now: utcDate("2026-12-18T08:01:21Z"), currentElapsedMs: 141_000)
    guard case .applied(_, let set2Rest) = set2Outcome else {
        Issue.record("Expected set2 apply")
        return
    }
    #expect(set2Rest)
    #expect(ledger.activeSetID == set2ID)
    #expect(ledger.lastConfirmedReps == 10)
    #expect(ledger.lastConfirmedExerciseID == "dumbbell-curl")

    // Late historical set 0 arrives AFTER set 2 -> persisted & acked, MUST NOT clobber set 2 or rest!
    let set0ID = UUID()
    let lateEnv = try SyncEnvelope(
        eventID: UUID(),
        sessionID: fixtureSessionID,
        source: .phone,
        sequence: 4,
        elapsedMs: 30_000,
        recordedAtUTC: utcDate("2026-12-18T07:59:30Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: set0ID,
            revision: 1,
            exerciseID: "dumbbell-row",
            exerciseVersion: 1,
            confirmedReps: 6,
            restUntilUTC: utcDate("2026-12-18T08:05:00Z")
        ))
    )
    let lateOutcome = ledger.receive(try lateEnv.encoded(), now: utcDate("2026-12-18T08:01:25Z"), currentElapsedMs: 145_000)
    guard case .applied(_, let lateRest) = lateOutcome else {
        Issue.record("Expected late set apply")
        return
    }
    #expect(!lateRest)
    #expect(ledger.sets[set0ID] != nil)
    #expect(ledger.activeSetID == set2ID)
    #expect(ledger.lastConfirmedReps == 10)
    #expect(ledger.activeRestUntilUTC == utcDate("2026-12-18T08:02:20Z"))
}

@Test func watchLedgerTombstoneAntiResurrectionAndActiveSetDeletionRecomputesSummary() throws {
    var ledger = WatchSyncLedger(linkedSessionID: fixtureSessionID)
    let now = utcDate("2026-12-18T08:02:16Z")

    // Out-of-order: receive setDeleted v2 BEFORE setConfirmed v1
    let deleteData = try syncFixture("set-deleted-v1")
    let confirmData = try syncFixture("set-confirmed-v1")

    guard case .applied(_, let deleteRest) = ledger.receive(deleteData, now: now, currentElapsedMs: 196_000) else {
        Issue.record("Expected tombstone apply")
        return
    }
    #expect(!deleteRest)
    #expect(ledger.sets[fixtureSetID] == .deleted(revision: 2))

    // Late v1 confirmation MUST be superseded and NEVER resurrect!
    guard case .superseded(let supAck) = ledger.receive(confirmData, now: now, currentElapsedMs: 197_000) else {
        Issue.record("Expected superseded")
        return
    }
    #expect(supAck.payload == .ack(EventAck(ackedEventID: fixtureConfirmedEventID)))
    #expect(ledger.sets[fixtureSetID] == .deleted(revision: 2))
    #expect(ledger.lastConfirmedReps == nil)
    #expect(ledger.activeRestUntilUTC == nil)

    // Bogus v3 confirmation against deleted tombstone -> conflict (no resurrection!)
    let resurrectEnv = try SyncEnvelope(
        eventID: UUID(),
        sessionID: fixtureSessionID,
        source: .phone,
        sequence: 9,
        elapsedMs: 200_000,
        recordedAtUTC: utcDate("2026-12-18T08:02:20Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: fixtureSetID,
            revision: 3,
            exerciseID: "bodyweight-squat",
            exerciseVersion: 1,
            confirmedReps: 10,
            restUntilUTC: nil
        ))
    )
    let resurrectResult = ledger.receive(try resurrectEnv.encoded(), now: now, currentElapsedMs: 201_000)
    #expect(resurrectResult == .conflict)
    #expect(ledger.sets[fixtureSetID] == .deleted(revision: 2))

    // Now test active set deletion clearing rest and recomputing from remaining confirmed sets
    let setA = UUID()
    let setB = UUID()
    let envA = try SyncEnvelope(
        sessionID: fixtureSessionID, source: .phone, sequence: 10, elapsedMs: 210_000,
        recordedAtUTC: utcDate("2026-12-18T08:03:00Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setA, revision: 1, exerciseID: "dumbbell-row", exerciseVersion: 1,
            confirmedReps: 12, restUntilUTC: nil
        ))
    )
    let envB = try SyncEnvelope(
        sessionID: fixtureSessionID, source: .phone, sequence: 11, elapsedMs: 260_000,
        recordedAtUTC: utcDate("2026-12-18T08:04:00Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: setB, revision: 1, exerciseID: "dumbbell-press", exerciseVersion: 1,
            confirmedReps: 6, restUntilUTC: utcDate("2026-12-18T08:05:00Z")
        ))
    )
    _ = ledger.receive(try envA.encoded(), now: utcDate("2026-12-18T08:03:01Z"), currentElapsedMs: 211_000)
    _ = ledger.receive(try envB.encoded(), now: utcDate("2026-12-18T08:04:01Z"), currentElapsedMs: 261_000)
    #expect(ledger.activeSetID == setB)
    #expect(ledger.activeRestUntilUTC == utcDate("2026-12-18T08:05:00Z"))
    #expect(ledger.lastConfirmedReps == 6)

    // Extend rest works while active
    ledger.extendRest(by: 30, now: utcDate("2026-12-18T08:04:10Z"))
    #expect(ledger.activeRestUntilUTC == utcDate("2026-12-18T08:05:30Z"))

    // Delete active set B -> clears rest and activeSetID, recomputes lastConfirmedReps from set A
    let delB = try SyncEnvelope(
        sessionID: fixtureSessionID, source: .phone, sequence: 12, elapsedMs: 270_000,
        recordedAtUTC: utcDate("2026-12-18T08:04:10Z"),
        payload: .setDeleted(SetDeletion(setID: setB, revision: 2))
    )
    guard case .applied(_, let restCleared) = ledger.receive(try delB.encoded(), now: utcDate("2026-12-18T08:04:11Z"), currentElapsedMs: 271_000) else {
        Issue.record("Expected delete B apply")
        return
    }
    #expect(restCleared)
    #expect(ledger.activeRestUntilUTC == nil)
    #expect(ledger.activeSetID == nil)
    #expect(ledger.lastConfirmedReps == 12)
    #expect(ledger.lastConfirmedExerciseID == "dumbbell-row")

    // Extend rest is a no-op when no active rest exists
    ledger.extendRest(by: 30, now: utcDate("2026-12-18T08:04:15Z"))
    #expect(ledger.activeRestUntilUTC == nil)

    // Delete remaining set A -> lastConfirmedReps becomes nil
    let delA = try SyncEnvelope(
        sessionID: fixtureSessionID, source: .phone, sequence: 13, elapsedMs: 280_000,
        recordedAtUTC: utcDate("2026-12-18T08:04:20Z"),
        payload: .setDeleted(SetDeletion(setID: setA, revision: 2))
    )
    _ = ledger.receive(try delA.encoded(), now: utcDate("2026-12-18T08:04:21Z"), currentElapsedMs: 281_000)
    #expect(ledger.lastConfirmedReps == nil)
    #expect(ledger.lastConfirmedExerciseID == nil)
}

@Test func watchLedgerSkipsRestWhenClockSkewedOrExpired() throws {
    var ledger = WatchSyncLedger(linkedSessionID: fixtureSessionID)
    let confirmedData = try syncFixture("set-confirmed-v1") // restUntil = 08:01:00Z

    // Clock skew > 15s -> no rest started
    guard case .applied(_, let skewedRest) = ledger.receive(
        confirmedData, now: utcDate("2026-12-18T08:00:10Z"), clockSkewSeconds: 16.0, currentElapsedMs: 70_000
    ) else {
        Issue.record("Expected apply")
        return
    }
    #expect(!skewedRest)
    #expect(ledger.activeRestUntilUTC == nil)

    // Expired restUntilUTC <= now -> no rest started
    let set2 = UUID()
    let expiredEnv = try SyncEnvelope(
        sessionID: fixtureSessionID, source: .phone, sequence: 2, elapsedMs: 120_000,
        recordedAtUTC: utcDate("2026-12-18T08:02:00Z"),
        payload: .setConfirmed(try TrainingEvent.Confirmation(
            setID: set2, revision: 1, exerciseID: "bodyweight-squat", exerciseVersion: 1,
            confirmedReps: 8, restUntilUTC: utcDate("2026-12-18T08:02:30Z")
        ))
    )
    guard case .applied(_, let expiredRest) = ledger.receive(
        try expiredEnv.encoded(), now: utcDate("2026-12-18T08:02:30Z"), clockSkewSeconds: 0, currentElapsedMs: 150_000
    ) else {
        Issue.record("Expected apply")
        return
    }
    #expect(!expiredRest)
    #expect(ledger.activeRestUntilUTC == nil)
}

// MARK: - PhoneSyncOutbox Coalescing, Backoff, Backlog & End-to-End Ack Loop

@Test func phoneOutboxCoalescingBackoffBacklogAndEndToEndAck() throws {
    var outbox = PhoneSyncOutbox(maxInFlight: 2, backlogWarningThreshold: 3)
    let baseTime = utcDate("2026-12-18T08:00:00Z")

    // Unlinked enqueue fails
    #expect(throws: TrainingFailure.invalidInput) {
        _ = try outbox.enqueueSetConfirmed(
            setID: UUID(), revision: 1, exerciseID: "bodyweight-squat", exerciseVersion: 1,
            confirmedReps: 8, restUntilUTC: nil, sessionID: fixtureSessionID, elapsedMs: 1000,
            recordedAtUTC: baseTime
        )
    }

    outbox.linkSession(fixtureSessionID)
    let set1 = UUID()
    let set2 = UUID()
    let set3 = UUID()
    let ev1 = try outbox.enqueueSetConfirmed(
        setID: set1, revision: 1, exerciseID: "bodyweight-squat", exerciseVersion: 1,
        confirmedReps: 8, restUntilUTC: utcDate("2026-12-18T08:01:00Z"),
        sessionID: fixtureSessionID, elapsedMs: 10_000, recordedAtUTC: baseTime
    )
    let ev2 = try outbox.enqueueSetConfirmed(
        setID: set2, revision: 1, exerciseID: "dumbbell-curl", exerciseVersion: 1,
        confirmedReps: 10, restUntilUTC: nil,
        sessionID: fixtureSessionID, elapsedMs: 20_000, recordedAtUTC: baseTime.addingTimeInterval(10)
    )
    let ev3 = try outbox.enqueueSetDeleted(
        setID: set3, revision: 2, sessionID: fixtureSessionID, elapsedMs: 30_000,
        recordedAtUTC: baseTime.addingTimeInterval(20)
    )
    #expect(ev1.envelope.sequence == 1)
    #expect(ev2.envelope.sequence == 2)
    #expect(ev3.envelope.sequence == 3)
    #expect(outbox.isBacklogged)

    // Respect maxInFlight == 2 and sequence order
    let batch1 = outbox.nextBatchToDispatch(now: baseTime, outstandingEventIDs: [])
    #expect(batch1.map(\.envelope.eventID) == [ev1.envelope.eventID, ev2.envelope.eventID])

    // Mark ev1 dispatched; simulate ev2 already in WCSession.outstandingUserInfoTransfers
    outbox.markDispatched(ev1.envelope.eventID)
    let coalesced = outbox.nextBatchToDispatch(now: baseTime, outstandingEventIDs: [ev2.envelope.eventID])
    #expect(coalesced.isEmpty) // 2 slots occupied (1 inFlight + 1 outstanding)

    // Simulate ev1 transfer failure -> backoff 2s
    outbox.markTransferFailed(ev1.envelope.eventID, now: baseTime)
    #expect(!outbox.inFlightEventIDs.contains(ev1.envelope.eventID))
    let duringBackoff = outbox.nextBatchToDispatch(now: baseTime.addingTimeInterval(1), outstandingEventIDs: [ev2.envelope.eventID])
    #expect(duringBackoff.map(\.envelope.eventID) == [ev3.envelope.eventID])

    // After backoff expires, ev1 becomes eligible again
    outbox.markPeerUnsupported(ev3.envelope.eventID)
    let afterBackoff = outbox.nextBatchToDispatch(now: baseTime.addingTimeInterval(2), outstandingEventIDs: [ev2.envelope.eventID])
    #expect(afterBackoff.map(\.envelope.eventID) == [ev1.envelope.eventID])

    // End-to-end delivery into WatchSyncLedger -> ack -> applyAck on PhoneSyncOutbox
    var watchLedger = WatchSyncLedger(linkedSessionID: fixtureSessionID)
    guard case .applied(let ack1, let restUpdated) = watchLedger.receive(
        ev1.rawData, now: baseTime.addingTimeInterval(3), currentElapsedMs: 13_000
    ) else {
        Issue.record("Expected watch apply")
        return
    }
    #expect(restUpdated)

    // Cross-session ack must NOT remove ev1
    let wrongSessionAck = try SyncEnvelope(
        sessionID: UUID(), source: .watch, sequence: 1, elapsedMs: 13_000,
        recordedAtUTC: baseTime.addingTimeInterval(3),
        payload: .ack(EventAck(ackedEventID: ev1.envelope.eventID))
    )
    let wrongAckApplied = outbox.applyAck(try wrongSessionAck.encoded())
    #expect(!wrongAckApplied)
    #expect(outbox.pending[ev1.envelope.eventID] != nil)

    // Matching-session ack removes ev1
    let ack1Data = try ack1.encoded()
    let ackApplied = outbox.applyAck(ack1Data)
    #expect(ackApplied)
    #expect(outbox.pending[ev1.envelope.eventID] == nil)
    #expect(!outbox.isBacklogged)
    // Duplicate ack returns false
    let dupAckApplied = outbox.applyAck(ack1Data)
    #expect(!dupAckApplied)

    // Persistence round-trip for both state machines
    let encodedOutbox = try JSONEncoder().encode(outbox)
    let decodedOutbox = try JSONDecoder().decode(PhoneSyncOutbox.self, from: encodedOutbox)
    #expect(decodedOutbox == outbox)

    let encodedLedger = try JSONEncoder().encode(watchLedger)
    let decodedLedger = try JSONDecoder().decode(WatchSyncLedger.self, from: encodedLedger)
    #expect(decodedLedger == watchLedger)
}
