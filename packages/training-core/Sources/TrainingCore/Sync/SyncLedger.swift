import Foundation

/// 手表端针对单个 `setID` 持久化的最新状态（确认快照或防复活删除墓碑）。
public enum WatchSetState: Codable, Sendable, Equatable {
    case confirmed(TrainingEvent.Confirmation)
    case deleted(revision: Int)

    public var revision: Int {
        switch self {
        case .confirmed(let confirmation):
            return confirmation.revision
        case .deleted(let revision):
            return revision
        }
    }
}

/// 手表端处理手机可靠事件的确定性状态机。
/// 适配器必须在把本账本原子持久化至 `receipt.json` 后，再发送返回的 `ack`（persist-before-ack）。
public struct WatchSyncLedger: Codable, Sendable, Equatable {
    public enum WatchReceiveOutcome: Sendable, Equatable {
        case applied(ack: SyncEnvelope, restUpdated: Bool)
        case duplicate(ack: SyncEnvelope)
        case superseded(ack: SyncEnvelope)
        case conflict
        case sessionMismatch
        case requiresUpgrade
    }

    public static let maxClockSkewForRestSeconds: TimeInterval = 15

    public private(set) var linkedSessionID: UUID?
    public private(set) var sets: [UUID: WatchSetState]
    public private(set) var processedEventDigests: [UUID: Data]
    public private(set) var nextAckSequence: Int64
    public private(set) var activeSetID: UUID?
    public private(set) var activeSetRecordedAtUTC: Date?
    public private(set) var activeRestUntilUTC: Date?
    public private(set) var lastConfirmedReps: Int?
    public private(set) var lastConfirmedExerciseID: String?
    public private(set) var requiresUpgrade: Bool

    private var setRecordedAtUTC: [UUID: Date]
    private var activeSetElapsedMs: Int64?

    public init(linkedSessionID: UUID? = nil) {
        self.linkedSessionID = linkedSessionID
        self.sets = [:]
        self.processedEventDigests = [:]
        self.nextAckSequence = 1
        self.activeSetID = nil
        self.activeSetRecordedAtUTC = nil
        self.activeRestUntilUTC = nil
        self.lastConfirmedReps = nil
        self.lastConfirmedExerciseID = nil
        self.requiresUpgrade = false
        self.setRecordedAtUTC = [:]
        self.activeSetElapsedMs = nil
    }

    public mutating func linkSession(_ sessionID: UUID) {
        guard linkedSessionID != sessionID else { return }
        linkedSessionID = sessionID
        sets = [:]
        processedEventDigests = [:]
        nextAckSequence = 1
        activeSetID = nil
        activeSetRecordedAtUTC = nil
        activeRestUntilUTC = nil
        lastConfirmedReps = nil
        lastConfirmedExerciseID = nil
        requiresUpgrade = false
        setRecordedAtUTC = [:]
        activeSetElapsedMs = nil
    }

    public mutating func unlinkSession() {
        linkedSessionID = nil
        activeRestUntilUTC = nil
    }

    public mutating func clearRest() {
        activeRestUntilUTC = nil
    }

    public mutating func extendRest(by seconds: TimeInterval, now: Date) {
        guard seconds > 0, let current = activeRestUntilUTC else { return }
        let base = current > now ? current : now
        activeRestUntilUTC = base.addingTimeInterval(seconds)
    }

    public mutating func receive(
        _ rawData: Data,
        now: Date,
        clockSkewSeconds: TimeInterval = 0,
        currentElapsedMs: Int64
    ) -> WatchReceiveOutcome {
        let envelope: SyncEnvelope
        do {
            envelope = try SyncEnvelope.decode(rawData, expectedSessionID: nil)
        } catch let error {
            switch error {
            case .unsupportedSchema, .unsupportedKind:
                requiresUpgrade = true
                return .requiresUpgrade
            case .wrongSource, .invalidPayload:
                return .conflict
            case .sessionMismatch:
                return .sessionMismatch
            }
        }

        // 手表只接收手机发来的 setConfirmed / setDeleted，不接收 ack。
        guard envelope.kind != .ack else {
            return .conflict
        }

        guard let linkedSessionID, envelope.sessionID == linkedSessionID else {
            return .sessionMismatch
        }

        guard let canonical = try? envelope.encoded() else {
            return .conflict
        }

        if let existingDigest = processedEventDigests[envelope.eventID] {
            if existingDigest == canonical {
                let ack = mintAck(
                    for: envelope.eventID,
                    sessionID: linkedSessionID,
                    now: now,
                    elapsedMs: currentElapsedMs
                )
                return .duplicate(ack: ack)
            }
            return .conflict
        }

        switch envelope.payload {
        case .setConfirmed(let confirmation):
            return applySetConfirmed(
                confirmation,
                envelope: envelope,
                canonical: canonical,
                sessionID: linkedSessionID,
                now: now,
                clockSkewSeconds: clockSkewSeconds,
                currentElapsedMs: currentElapsedMs
            )

        case .setDeleted(let deletion):
            return applySetDeleted(
                deletion,
                envelope: envelope,
                canonical: canonical,
                sessionID: linkedSessionID,
                now: now,
                currentElapsedMs: currentElapsedMs
            )

        case .ack:
            return .conflict
        }
    }

    private mutating func applySetConfirmed(
        _ confirmation: TrainingEvent.Confirmation,
        envelope: SyncEnvelope,
        canonical: Data,
        sessionID: UUID,
        now: Date,
        clockSkewSeconds: TimeInterval,
        currentElapsedMs: Int64
    ) -> WatchReceiveOutcome {
        let wasAlreadyConfirmed: Bool
        if let existing = sets[confirmation.setID] {
            switch existing {
            case .deleted(let deletedRevision):
                if deletedRevision >= confirmation.revision {
                    processedEventDigests[envelope.eventID] = canonical
                    let ack = mintAck(
                        for: envelope.eventID,
                        sessionID: sessionID,
                        now: now,
                        elapsedMs: currentElapsedMs
                    )
                    return .superseded(ack: ack)
                }
                // 已删除组禁止任何更高修订复活。
                return .conflict

            case .confirmed(let existingConfirmation):
                if existingConfirmation.revision > confirmation.revision {
                    processedEventDigests[envelope.eventID] = canonical
                    let ack = mintAck(
                        for: envelope.eventID,
                        sessionID: sessionID,
                        now: now,
                        elapsedMs: currentElapsedMs
                    )
                    return .superseded(ack: ack)
                }
                if existingConfirmation.revision == confirmation.revision {
                    if existingConfirmation == confirmation {
                        processedEventDigests[envelope.eventID] = canonical
                        let ack = mintAck(
                            for: envelope.eventID,
                            sessionID: sessionID,
                            now: now,
                            elapsedMs: currentElapsedMs
                        )
                        return .superseded(ack: ack)
                    }
                    return .conflict
                }
                wasAlreadyConfirmed = true
            }
        } else {
            wasAlreadyConfirmed = false
        }

        sets[confirmation.setID] = .confirmed(confirmation)
        processedEventDigests[envelope.eventID] = canonical

        if wasAlreadyConfirmed {
            // 编辑已确认组（revision > 1）：更新当前展示次数（若是最新组），但绝不重启正式休息。
            if activeSetID == confirmation.setID {
                lastConfirmedReps = confirmation.confirmedReps
                lastConfirmedExerciseID = confirmation.exerciseID
            } else if activeSetID == nil {
                recomputeLatestConfirmedSummary()
            }
            let ack = mintAck(
                for: envelope.eventID,
                sessionID: sessionID,
                now: now,
                elapsedMs: currentElapsedMs
            )
            return .applied(ack: ack, restUpdated: false)
        }

        setRecordedAtUTC[confirmation.setID] = envelope.recordedAtUTC

        let isLatest = isLatestIncomingSet(
            recordedAtUTC: envelope.recordedAtUTC,
            elapsedMs: envelope.elapsedMs
        )
        var restUpdated = false
        if isLatest {
            activeSetID = confirmation.setID
            activeSetRecordedAtUTC = envelope.recordedAtUTC
            activeSetElapsedMs = envelope.elapsedMs
            lastConfirmedReps = confirmation.confirmedReps
            lastConfirmedExerciseID = confirmation.exerciseID

            if let restUntil = confirmation.restUntilUTC,
               abs(clockSkewSeconds) <= Self.maxClockSkewForRestSeconds,
               restUntil > now {
                activeRestUntilUTC = restUntil
                restUpdated = true
            } else {
                activeRestUntilUTC = nil
            }
        }

        let ack = mintAck(
            for: envelope.eventID,
            sessionID: sessionID,
            now: now,
            elapsedMs: currentElapsedMs
        )
        return .applied(ack: ack, restUpdated: restUpdated)
    }

    private mutating func applySetDeleted(
        _ deletion: SetDeletion,
        envelope: SyncEnvelope,
        canonical: Data,
        sessionID: UUID,
        now: Date,
        currentElapsedMs: Int64
    ) -> WatchReceiveOutcome {
        if let existing = sets[deletion.setID] {
            if existing.revision > deletion.revision {
                processedEventDigests[envelope.eventID] = canonical
                let ack = mintAck(
                    for: envelope.eventID,
                    sessionID: sessionID,
                    now: now,
                    elapsedMs: currentElapsedMs
                )
                return .superseded(ack: ack)
            }
            if existing.revision == deletion.revision {
                if case .deleted = existing {
                    processedEventDigests[envelope.eventID] = canonical
                    let ack = mintAck(
                        for: envelope.eventID,
                        sessionID: sessionID,
                        now: now,
                        elapsedMs: currentElapsedMs
                    )
                    return .superseded(ack: ack)
                }
                return .conflict
            }
        }

        sets[deletion.setID] = .deleted(revision: deletion.revision)
        setRecordedAtUTC.removeValue(forKey: deletion.setID)
        processedEventDigests[envelope.eventID] = canonical

        var restCleared = false
        if activeSetID == deletion.setID {
            restCleared = activeRestUntilUTC != nil
            activeRestUntilUTC = nil
            activeSetID = nil
            activeSetRecordedAtUTC = nil
            activeSetElapsedMs = nil
            recomputeLatestConfirmedSummary()
        } else if activeSetID == nil {
            recomputeLatestConfirmedSummary()
        }

        let ack = mintAck(
            for: envelope.eventID,
            sessionID: sessionID,
            now: now,
            elapsedMs: currentElapsedMs
        )
        return .applied(ack: ack, restUpdated: restCleared)
    }

    private func isLatestIncomingSet(recordedAtUTC: Date, elapsedMs: Int64) -> Bool {
        if let activeTime = activeSetRecordedAtUTC {
            if recordedAtUTC < activeTime {
                return false
            }
            if recordedAtUTC == activeTime, let activeElapsed = activeSetElapsedMs, elapsedMs < activeElapsed {
                return false
            }
            return true
        }
        if let latestExisting = setRecordedAtUTC.values.max(), recordedAtUTC < latestExisting {
            return false
        }
        return true
    }

    private mutating func recomputeLatestConfirmedSummary() {
        var best: (id: UUID, recordedAt: Date, confirmation: TrainingEvent.Confirmation)?
        for (id, state) in sets {
            guard case .confirmed(let confirmation) = state else { continue }
            let timestamp = setRecordedAtUTC[id] ?? .distantPast
            if let currentBest = best {
                if timestamp > currentBest.recordedAt
                    || (timestamp == currentBest.recordedAt && id.uuidString > currentBest.id.uuidString) {
                    best = (id, timestamp, confirmation)
                }
            } else {
                best = (id, timestamp, confirmation)
            }
        }
        lastConfirmedReps = best?.confirmation.confirmedReps
        lastConfirmedExerciseID = best?.confirmation.exerciseID
    }

    private mutating func mintAck(
        for eventID: UUID,
        sessionID: UUID,
        now: Date,
        elapsedMs: Int64
    ) -> SyncEnvelope {
        let sequence = nextAckSequence
        nextAckSequence += 1
        do {
            return try SyncEnvelope(
                schema: SyncEnvelope.currentSchema,
                eventID: UUID(),
                sessionID: sessionID,
                source: .watch,
                sequence: sequence,
                elapsedMs: max(0, elapsedMs),
                recordedAtUTC: now,
                payload: .ack(EventAck(ackedEventID: eventID))
            )
        } catch {
            preconditionFailure("Ack envelope invariants are statically satisfied: \(error)")
        }
    }
}

/// 手机端可靠事件出站队列：负责序号分配、在途合并、并发上限、指数退避与同会话回执确认。
public struct PhoneSyncOutbox: Codable, Sendable, Equatable {
    public struct PendingSyncEvent: Codable, Sendable, Equatable {
        public let envelope: SyncEnvelope
        public let rawData: Data
        public var attemptCount: Int
        public var nextRetryAtUTC: Date?
        public var pausedUnsupported: Bool

        public init(
            envelope: SyncEnvelope,
            rawData: Data,
            attemptCount: Int = 0,
            nextRetryAtUTC: Date? = nil,
            pausedUnsupported: Bool = false
        ) {
            self.envelope = envelope
            self.rawData = rawData
            self.attemptCount = attemptCount
            self.nextRetryAtUTC = nextRetryAtUTC
            self.pausedUnsupported = pausedUnsupported
        }
    }

    public private(set) var linkedSessionID: UUID?
    public private(set) var nextSequence: Int64
    public private(set) var pending: [UUID: PendingSyncEvent]
    public private(set) var inFlightEventIDs: Set<UUID>
    public var maxInFlight: Int
    public var backlogWarningThreshold: Int

    private var sessionSequences: [UUID: Int64]

    public var isBacklogged: Bool {
        pending.count >= backlogWarningThreshold
    }

    public init(
        linkedSessionID: UUID? = nil,
        maxInFlight: Int = 4,
        backlogWarningThreshold: Int = 20
    ) {
        self.linkedSessionID = linkedSessionID
        self.nextSequence = 1
        self.pending = [:]
        self.inFlightEventIDs = []
        self.maxInFlight = max(1, maxInFlight)
        self.backlogWarningThreshold = max(1, backlogWarningThreshold)
        self.sessionSequences = [:]
        if let linkedSessionID {
            self.sessionSequences[linkedSessionID] = 1
        }
    }

    public mutating func linkSession(_ sessionID: UUID) {
        if let current = linkedSessionID {
            sessionSequences[current] = nextSequence
        }
        linkedSessionID = sessionID
        nextSequence = sessionSequences[sessionID] ?? 1
        sessionSequences[sessionID] = nextSequence
    }

    public mutating func unlinkSession() {
        if let current = linkedSessionID {
            sessionSequences[current] = nextSequence
        }
        linkedSessionID = nil
    }

    @discardableResult
    public mutating func enqueueSetConfirmed(
        eventID: UUID = UUID(),
        setID: UUID,
        revision: Int,
        exerciseID: String,
        exerciseVersion: Int,
        confirmedReps: Int,
        restUntilUTC: Date?,
        sessionID: UUID,
        elapsedMs: Int64,
        recordedAtUTC: Date
    ) throws -> PendingSyncEvent {
        let confirmation = try TrainingEvent.Confirmation(
            setID: setID,
            revision: revision,
            exerciseID: exerciseID,
            exerciseVersion: exerciseVersion,
            confirmedReps: confirmedReps,
            restUntilUTC: restUntilUTC
        )
        return try enqueue(
            eventID: eventID,
            sessionID: sessionID,
            elapsedMs: elapsedMs,
            recordedAtUTC: recordedAtUTC,
            payload: .setConfirmed(confirmation)
        )
    }

    @discardableResult
    public mutating func enqueueSetDeleted(
        eventID: UUID = UUID(),
        setID: UUID,
        revision: Int,
        sessionID: UUID,
        elapsedMs: Int64,
        recordedAtUTC: Date
    ) throws -> PendingSyncEvent {
        try enqueue(
            eventID: eventID,
            sessionID: sessionID,
            elapsedMs: elapsedMs,
            recordedAtUTC: recordedAtUTC,
            payload: .setDeleted(SetDeletion(setID: setID, revision: revision))
        )
    }

    private mutating func enqueue(
        eventID: UUID,
        sessionID: UUID,
        elapsedMs: Int64,
        recordedAtUTC: Date,
        payload: SyncPayload
    ) throws -> PendingSyncEvent {
        guard let linkedSessionID, linkedSessionID == sessionID else {
            throw TrainingFailure.invalidInput
        }

        if let existing = pending[eventID] {
            let candidate = try SyncEnvelope(
                schema: SyncEnvelope.currentSchema,
                eventID: eventID,
                sessionID: sessionID,
                source: .phone,
                sequence: existing.envelope.sequence,
                elapsedMs: elapsedMs,
                recordedAtUTC: recordedAtUTC,
                payload: payload
            )
            if existing.envelope == candidate {
                return existing
            }
            throw TrainingFailure.staleRevision
        }

        guard nextSequence > 0, nextSequence < Int64.max else { throw TrainingFailure.damagedStore }
        let sequence = nextSequence
        let envelope = try SyncEnvelope(
            schema: SyncEnvelope.currentSchema,
            eventID: eventID,
            sessionID: sessionID,
            source: .phone,
            sequence: sequence,
            elapsedMs: elapsedMs,
            recordedAtUTC: recordedAtUTC,
            payload: payload
        )
        let rawData = try envelope.encoded()
        nextSequence += 1
        sessionSequences[sessionID] = nextSequence

        let item = PendingSyncEvent(
            envelope: envelope,
            rawData: rawData,
            attemptCount: 0,
            nextRetryAtUTC: nil,
            pausedUnsupported: false
        )
        pending[eventID] = item
        return item
    }

    public mutating func nextBatchToDispatch(
        now: Date,
        outstandingEventIDs: Set<UUID>
    ) -> [PendingSyncEvent] {
        // 清理已不在 pending 中的陈旧在途标识。
        let pendingIDs = Set(pending.keys)
        inFlightEventIDs.formIntersection(pendingIDs)

        guard let linkedSessionID else { return [] }

        let occupied = inFlightEventIDs.union(outstandingEventIDs.intersection(pendingIDs))
        let availableSlots = max(0, maxInFlight - occupied.count)
        guard availableSlots > 0 else { return [] }

        let eligible = pending.values
            .filter { item in
                guard item.envelope.sessionID == linkedSessionID,
                      !item.pausedUnsupported,
                      !occupied.contains(item.envelope.eventID) else {
                    return false
                }
                if let nextRetry = item.nextRetryAtUTC, nextRetry > now {
                    return false
                }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.envelope.sequence != rhs.envelope.sequence {
                    return lhs.envelope.sequence < rhs.envelope.sequence
                }
                if lhs.envelope.recordedAtUTC != rhs.envelope.recordedAtUTC {
                    return lhs.envelope.recordedAtUTC < rhs.envelope.recordedAtUTC
                }
                return lhs.envelope.eventID.uuidString < rhs.envelope.eventID.uuidString
            }

        return Array(eligible.prefix(availableSlots))
    }

    public mutating func markDispatched(_ eventID: UUID) {
        guard var item = pending[eventID] else { return }
        item.attemptCount += 1
        item.nextRetryAtUTC = nil
        pending[eventID] = item
        inFlightEventIDs.insert(eventID)
    }

    public mutating func markTransferFailed(_ eventID: UUID, now: Date) {
        inFlightEventIDs.remove(eventID)
        guard var item = pending[eventID] else { return }
        let effectiveAttempt = max(1, item.attemptCount)
        let exponent = min(effectiveAttempt - 1, 8)
        let delaySeconds = min(300.0, Double(1 << exponent) * 2.0)
        item.nextRetryAtUTC = now.addingTimeInterval(delaySeconds)
        pending[eventID] = item
    }

    public mutating func markPeerUnsupported(_ eventID: UUID) {
        inFlightEventIDs.remove(eventID)
        guard var item = pending[eventID] else { return }
        item.pausedUnsupported = true
        pending[eventID] = item
    }

    public mutating func clearInFlight(_ eventID: UUID) {
        inFlightEventIDs.remove(eventID)
    }

    @discardableResult
    public mutating func applyAck(_ rawData: Data) -> Bool {
        guard let envelope = try? SyncEnvelope.decode(rawData, expectedSessionID: nil),
              case .ack(let ack) = envelope.payload,
              let pendingItem = pending[ack.ackedEventID],
              pendingItem.envelope.sessionID == envelope.sessionID else {
            return false
        }
        pending.removeValue(forKey: ack.ackedEventID)
        inFlightEventIDs.remove(ack.ackedEventID)
        return true
    }
}
