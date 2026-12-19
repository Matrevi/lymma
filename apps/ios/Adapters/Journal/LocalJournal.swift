import Foundation
import TrainingCore

/// 已确认力量组的负重与复盘详情（可空字段绝不填零，绑定到已保存的 `setID`）。
struct SetDetailRecord: Sendable, Codable, Equatable {
    let setID: UUID
    let loadValue: Double?
    let loadUnit: WeightUnit
    let loadScope: LoadScope
    let workingSide: WorkingSide?
    let rpe: Int?
    let restSeconds: Int?
    let evaluatedReps: Int?
    let cleanReps: Int?

    /// 外部负重训练量（kg·次）；仅在单位与口径均明确时计算，否则返回 nil。
    func volumeKgReps(confirmedReps: Int) -> Double? {
        guard let loadValue else { return nil }
        return LoadCalculator.volumeKgReps(
            value: loadValue,
            unit: loadUnit,
            scope: loadScope,
            confirmedReps: confirmedReps
        )
    }
}

/// 计时（秒，如平板支撑）或距离（米，如跑步）型已确认运动记录。
/// 与 `SavedSet` 独立存储在 `journal.json` 的可选扩展表中，保持 `PhoneJournal` 零破坏兼容。
struct ActivityMetricRecord: Sendable, Codable, Equatable {
    let id: UUID
    let sessionID: UUID?
    let exerciseID: String
    let exerciseVersion: Int
    let finishedAt: Date
    let durationSeconds: Int?
    let distanceMeters: Double?
    let revision: Int
}

/// 与组记录同一次原子提交落盘的跨端待发事件。
struct PendingSyncEvent: Sendable, Codable, Equatable {
    enum Kind: String, Sendable, Codable, Equatable {
        case setConfirmed
        case setDeleted
    }

    let eventID: UUID
    let sessionID: UUID
    let sequence: Int64
    let recordedAtUTC: Date
    let elapsedMs: Int64
    let kind: Kind
    let setID: UUID
    let revision: Int
    let exerciseID: String?
    let exerciseVersion: Int?
    let confirmedReps: Int?
    let restUntilUTC: Date?
}

/// App 为每个日记目录持有唯一实例，所有读写在同一 actor 内连续完成。
/// 保持与 `PhoneJournal` 零破坏兼容，同时在同一原子提交点管理组记录、删除标记、草稿检查点与跨端待发队列。
actor LocalJournal: PhoneJournal {
    private static let currentSchema = 1

    private struct Journal: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var sets: [UUID: SavedSet]
        var deleted: [UUID: Int]
        var pendingDrafts: [UUID: SetDraft]
        var sessionSequences: [UUID: Int64]
        var outbox: [PendingSyncEvent]
        var activityRecords: [UUID: ActivityMetricRecord]
        var deletedActivityRecords: [UUID: Int]
        var setDetails: [UUID: SetDetailRecord]

        enum CodingKeys: String, CodingKey {
            case schema, minWriterSchema, generation, sets, deleted
            case pendingDrafts, sessionSequences, outbox
            case activityRecords, deletedActivityRecords, setDetails
        }

        init(
            schema: Int = LocalJournal.currentSchema,
            minWriterSchema: Int = LocalJournal.currentSchema,
            generation: Int64 = 0,
            sets: [UUID: SavedSet] = [:],
            deleted: [UUID: Int] = [:],
            pendingDrafts: [UUID: SetDraft] = [:],
            sessionSequences: [UUID: Int64] = [:],
            outbox: [PendingSyncEvent] = [],
            activityRecords: [UUID: ActivityMetricRecord] = [:],
            deletedActivityRecords: [UUID: Int] = [:],
            setDetails: [UUID: SetDetailRecord] = [:]
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.sets = sets
            self.deleted = deleted
            self.pendingDrafts = pendingDrafts
            self.sessionSequences = sessionSequences
            self.outbox = outbox
            self.activityRecords = activityRecords
            self.deletedActivityRecords = deletedActivityRecords
            self.setDetails = setDetails
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schema = try container.decode(Int.self, forKey: .schema)
            minWriterSchema = try container.decodeIfPresent(Int.self, forKey: .minWriterSchema) ?? 1
            generation = try container.decodeIfPresent(Int64.self, forKey: .generation) ?? 0
            // UUID 字典通常编码为交替的键值数组，早期空文件也有空对象形式。
            func records<T: Decodable>(_ key: CodingKeys) throws -> [UUID: T] {
                if let empty = try? container.decode([String: T].self, forKey: key), empty.isEmpty { return [:] }
                return try container.decode([UUID: T].self, forKey: key)
            }
            sets = try records(.sets)
            deleted = try records(.deleted)
            pendingDrafts = try container.decodeIfPresent([UUID: SetDraft].self, forKey: .pendingDrafts) ?? [:]
            sessionSequences = try container.decodeIfPresent([UUID: Int64].self, forKey: .sessionSequences) ?? [:]
            outbox = try container.decodeIfPresent([PendingSyncEvent].self, forKey: .outbox) ?? []
            activityRecords = try container.decodeIfPresent([UUID: ActivityMetricRecord].self, forKey: .activityRecords) ?? [:]
            deletedActivityRecords = try container.decodeIfPresent([UUID: Int].self, forKey: .deletedActivityRecords) ?? [:]
            setDetails = try container.decodeIfPresent([UUID: SetDetailRecord].self, forKey: .setDetails) ?? [:]
        }
    }

    static let formalRestDurationSeconds: TimeInterval = 60

    static let supportedExerciseIDs: Set<String> = {
        var ids: Set<String> = ["bodyweight-squat"]
        for exercise in SupportedWatchCandidateExercise.allCases {
            ids.insert(exercise.rawValue)
        }
        return ids
    }()

    private let folder: URL
    private let restTargetSeconds: TimeInterval?
    private let now: @Sendable () -> Date
    private let sessionElapsedMs: @Sendable (UUID) -> Int64
    private var file: URL { folder.appending(path: "journal.json") }
    // 仅复用已验证的最新版本。仍从磁盘读取，锁屏不可读、同大小替换及损坏不能被缓存掩盖。
    private var lastRead: (bytes: Data, journal: Journal)?

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "Journal"),
        restTargetSeconds: TimeInterval? = nil,
        now: @escaping @Sendable () -> Date = { .now },
        sessionElapsedMs: @escaping @Sendable (UUID) -> Int64 = { _ in 0 }
    ) {
        self.folder = folder
        self.restTargetSeconds = restTargetSeconds
        self.now = now
        self.sessionElapsedMs = sessionElapsedMs
    }

    func manualDraft(exerciseID: String) throws(TrainingFailure) -> SetDraft {
        guard let resolved = FreeExerciseCatalog.canonicalJournalID(for: exerciseID) else {
            throw .invalidInput
        }
        return SetDraft(
            setID: UUID(),
            sessionID: nil,
            exerciseID: resolved.id,
            exerciseVersion: resolved.version,
            finishedAt: now(),
            detectedReps: nil
        )
    }

    func linkedDraft(
        setID: UUID = UUID(),
        exerciseID: String,
        sessionID: UUID?,
        detectedReps: Int?,
        finishedAt: Date = .now
    ) throws(TrainingFailure) -> SetDraft {
        guard Self.supportedExerciseIDs.contains(exerciseID) else { throw .invalidInput }
        if let detectedReps, detectedReps <= 0 { throw .invalidInput }
        return SetDraft(
            setID: setID,
            sessionID: sessionID,
            exerciseID: exerciseID,
            exerciseVersion: 1,
            finishedAt: finishedAt,
            detectedReps: detectedReps
        )
    }

    func confirm(_ draft: SetDraft, reps: Int, expectedRevision: Int) throws(TrainingFailure) -> SavedSet {
        guard Self.accepts(draft) else { throw .invalidInput }
        var journal = try read()
        let id = draft.setID
        let current = journal.sets[id]
        guard current == nil || current?.draft == draft,
              journal.pendingDrafts[id].map({ $0 == draft }) ?? true else { throw .staleRevision }
        let request = JournalWrite(expected: expectedRevision, operation: .confirm(reps))
        guard let revision = try revision(in: journal, for: id, request: request) else {
            guard let current else { throw .staleRevision }
            return current
        }

        let confirmedAt = now()
        let restUntil: Date?
        if let current {
            restUntil = current.restUntil
        } else if draft.sessionID != nil {
            restUntil = RestTimerPolicy.restUntil(
                finishedAt: draft.finishedAt,
                confirmedAt: confirmedAt,
                targetSeconds: restTargetSeconds ?? Self.formalRestDurationSeconds
            )
        } else {
            restUntil = nil
        }

        let result = SavedSet(draft: draft, confirmedReps: reps, revision: revision, restUntil: restUntil)
        journal.sets[id] = result
        journal.pendingDrafts[id] = nil

        if let sessionID = draft.sessionID {
            let previous = journal.sessionSequences[sessionID] ?? 0
            guard previous < Int64.max else { throw .damagedStore }
            let nextSeq = previous + 1
            journal.sessionSequences[sessionID] = nextSeq
            let elapsed = max(0, sessionElapsedMs(sessionID))
            journal.outbox.append(PendingSyncEvent(
                eventID: UUID(),
                sessionID: sessionID,
                sequence: nextSeq,
                recordedAtUTC: Self.wholeSecondUTC(confirmedAt),
                elapsedMs: elapsed,
                kind: .setConfirmed,
                setID: id,
                revision: revision,
                exerciseID: draft.exerciseID,
                exerciseVersion: draft.exerciseVersion,
                confirmedReps: reps,
                restUntilUTC: restUntil.map(Self.wholeSecondUTC)
            ))
        }

        try write(&journal)
        return result
    }

    func delete(setID: UUID, expectedRevision: Int) throws(TrainingFailure) {
        var journal = try read()
        let request = JournalWrite(expected: expectedRevision, operation: .delete)
        guard let revision = try revision(in: journal, for: setID, request: request) else { return }
        let existing = journal.sets[setID]
        journal.sets[setID] = nil
        journal.pendingDrafts[setID] = nil
        journal.setDetails[setID] = nil
        journal.deleted[setID] = revision

        if let sessionID = existing?.draft.sessionID {
            let previous = journal.sessionSequences[sessionID] ?? 0
            guard previous < Int64.max else { throw .damagedStore }
            let nextSeq = previous + 1
            journal.sessionSequences[sessionID] = nextSeq
            let elapsed = max(0, sessionElapsedMs(sessionID))
            journal.outbox.append(PendingSyncEvent(
                eventID: UUID(),
                sessionID: sessionID,
                sequence: nextSeq,
                recordedAtUTC: Self.wholeSecondUTC(now()),
                elapsedMs: elapsed,
                kind: .setDeleted,
                setID: setID,
                revision: revision,
                exerciseID: nil,
                exerciseVersion: nil,
                confirmedReps: nil,
                restUntilUTC: nil
            ))
        }

        try write(&journal)
    }

    func sets(in interval: DateInterval) throws(TrainingFailure) -> [SavedSet] {
        try read().sets.values.filter {
            interval.start <= $0.draft.finishedAt && $0.draft.finishedAt < interval.end
        }.sorted { $0.draft.finishedAt > $1.draft.finishedAt }
    }

    /// 持久化未确认草稿检查点，进程中断重启后可恢复；不计入正式日记与汇总。
    func saveDraftCheckpoint(_ draft: SetDraft) throws(TrainingFailure) {
        guard Self.accepts(draft) else { throw .invalidInput }
        var journal = try read()
        guard journal.deleted[draft.setID] == nil, journal.sets[draft.setID] == nil else { throw .staleRevision }
        if let prior = journal.pendingDrafts[draft.setID] {
            guard prior == draft else { throw .staleRevision }
            return
        }
        journal.pendingDrafts[draft.setID] = draft
        try write(&journal)
    }

    func pendingDrafts() throws(TrainingFailure) -> [SetDraft] {
        try read().pendingDrafts.values.sorted { $0.finishedAt > $1.finishedAt }
    }

    func discardDraft(setID: UUID) throws(TrainingFailure) {
        var journal = try read()
        guard journal.pendingDrafts.removeValue(forKey: setID) != nil else { return }
        try write(&journal)
    }

    /// 读取待投递的跨端事件队列（按会话过滤或全部）。
    func pendingSyncEvents(for sessionID: UUID? = nil) throws(TrainingFailure) -> [PendingSyncEvent] {
        let events = try read().outbox
        guard let sessionID else { return events }
        return events.filter { $0.sessionID == sessionID }
    }

    /// 收到手表持久化回执后，仅移除同一会话中匹配的待发项（幂等）。
    func acknowledgeSyncEvent(eventID: UUID, sessionID: UUID) throws(TrainingFailure) {
        var journal = try read()
        let beforeCount = journal.outbox.count
        journal.outbox.removeAll { $0.eventID == eventID && $0.sessionID == sessionID }
        guard journal.outbox.count != beforeCount else { return }
        try write(&journal)
    }

    /// 为已确认保存的组写入或更新负重、工作侧与可评价统计详情（不改写历史其他组）。
    func saveSetDetail(_ detail: SetDetailRecord) throws(TrainingFailure) {
        guard Self.acceptsSetDetail(detail) else { throw .invalidInput }
        var journal = try read()
        guard journal.sets[detail.setID] != nil else { throw .staleRevision }
        journal.setDetails[detail.setID] = detail
        try write(&journal)
    }

    func setDetail(for setID: UUID) throws(TrainingFailure) -> SetDetailRecord? {
        try read().setDetails[setID]
    }

    /// 持久化计时型已确认记录（如平板支撑秒数），支持与 `confirm` 一致的乐观锁与幂等重放。
    func recordDuration(
        id: UUID = UUID(),
        sessionID: UUID? = nil,
        exerciseID: String,
        durationSeconds: Int,
        finishedAt: Date? = nil,
        expectedRevision: Int = 0
    ) throws(TrainingFailure) -> ActivityMetricRecord {
        guard let definition = ExerciseCatalog.definition(for: exerciseID),
              definition.metricKind == .durationSeconds,
              durationSeconds > 0,
              expectedRevision >= 0 else {
            throw .invalidInput
        }
        return try upsertActivityRecord(
            id: id,
            sessionID: sessionID,
            definition: definition,
            finishedAt: finishedAt ?? now(),
            durationSeconds: durationSeconds,
            distanceMeters: nil,
            expectedRevision: expectedRevision
        )
    }

    /// 持久化距离型已确认记录（如跑步米数），支持乐观锁与幂等重放。
    func recordDistance(
        id: UUID = UUID(),
        sessionID: UUID? = nil,
        exerciseID: String,
        distanceMeters: Double,
        durationSeconds: Int? = nil,
        finishedAt: Date? = nil,
        expectedRevision: Int = 0
    ) throws(TrainingFailure) -> ActivityMetricRecord {
        guard let definition = ExerciseCatalog.definition(for: exerciseID),
              definition.metricKind == .distanceMeters,
              distanceMeters.isFinite,
              distanceMeters > 0,
              expectedRevision >= 0 else {
            throw .invalidInput
        }
        if let durationSeconds, durationSeconds <= 0 {
            throw .invalidInput
        }
        return try upsertActivityRecord(
            id: id,
            sessionID: sessionID,
            definition: definition,
            finishedAt: finishedAt ?? now(),
            durationSeconds: durationSeconds,
            distanceMeters: distanceMeters,
            expectedRevision: expectedRevision
        )
    }

    func deleteActivityRecord(id: UUID, expectedRevision: Int) throws(TrainingFailure) {
        guard expectedRevision > 0 else { throw .invalidInput }
        var journal = try read()
        if let deletedRev = journal.deletedActivityRecords[id] {
            if expectedRevision == deletedRev - 1 {
                return
            }
            throw .staleRevision
        }
        guard let existing = journal.activityRecords[id] else {
            throw .staleRevision
        }
        guard existing.revision == expectedRevision else {
            throw .staleRevision
        }
        guard existing.revision < Int.max else { throw .damagedStore }
        journal.activityRecords[id] = nil
        journal.deletedActivityRecords[id] = existing.revision + 1
        try write(&journal)
    }

    func activityRecords(in interval: DateInterval) throws(TrainingFailure) -> [ActivityMetricRecord] {
        try read().activityRecords.values.filter {
            interval.start <= $0.finishedAt && $0.finishedAt < interval.end
        }.sorted { $0.finishedAt > $1.finishedAt }
    }

    /// 导出供 `AchievementEngine` 消费的已确认动作样本（合并计次组与计时/距离记录）。
    func achievementExerciseSamples() throws(TrainingFailure) -> [AchievementExerciseSample] {
        let journal = try read()
        var samples: [AchievementExerciseSample] = []
        samples.reserveCapacity(journal.sets.count + journal.activityRecords.count)

        for item in journal.sets.values {
            samples.append(AchievementExerciseSample(
                sourceID: item.draft.setID,
                performedAt: item.draft.finishedAt,
                exerciseID: item.draft.exerciseID,
                reps: item.confirmedReps
            ))
        }
        for record in journal.activityRecords.values {
            samples.append(AchievementExerciseSample(
                sourceID: record.id,
                performedAt: record.finishedAt,
                exerciseID: record.exerciseID,
                durationSeconds: record.durationSeconds,
                distanceMeters: record.distanceMeters
            ))
        }
        return samples
    }

    private func upsertActivityRecord(
        id: UUID,
        sessionID: UUID?,
        definition: ExerciseDefinition,
        finishedAt: Date,
        durationSeconds: Int?,
        distanceMeters: Double?,
        expectedRevision: Int
    ) throws(TrainingFailure) -> ActivityMetricRecord {
        var journal = try read()
        if journal.deletedActivityRecords[id] != nil {
            throw .staleRevision
        }
        if let existing = journal.activityRecords[id] {
            let isSamePayload = existing.sessionID == sessionID &&
                existing.exerciseID == definition.id &&
                existing.exerciseVersion == definition.version &&
                existing.durationSeconds == durationSeconds &&
                existing.distanceMeters == distanceMeters
            if expectedRevision == existing.revision - 1 && isSamePayload {
                return existing
            }
            guard expectedRevision == existing.revision else {
                throw .staleRevision
            }
            guard existing.revision < Int.max else { throw .damagedStore }
            let updated = ActivityMetricRecord(
                id: id,
                sessionID: sessionID,
                exerciseID: definition.id,
                exerciseVersion: definition.version,
                finishedAt: existing.finishedAt,
                durationSeconds: durationSeconds,
                distanceMeters: distanceMeters,
                revision: existing.revision + 1
            )
            journal.activityRecords[id] = updated
            try write(&journal)
            return updated
        }

        guard expectedRevision == 0 else {
            throw .staleRevision
        }
        let created = ActivityMetricRecord(
            id: id,
            sessionID: sessionID,
            exerciseID: definition.id,
            exerciseVersion: definition.version,
            finishedAt: finishedAt,
            durationSeconds: durationSeconds,
            distanceMeters: distanceMeters,
            revision: 1
        )
        journal.activityRecords[id] = created
        try write(&journal)
        return created
    }

    private func revision(
        in journal: Journal,
        for id: UUID,
        request: JournalWrite
    ) throws(TrainingFailure) -> Int? {
        let last = journal.sets[id].map {
            JournalWrite(expected: $0.revision - 1, operation: .confirm($0.confirmedReps))
        } ?? journal.deleted[id].map { JournalWrite(expected: $0 - 1, operation: .delete) }
        switch decideJournalWrite(last: last, request: request) {
        case .invalid: throw .invalidInput
        case .conflict: throw .staleRevision
        case .replay: return nil
        case .apply(let revision): return revision
        }
    }

    private static func accepts(_ draft: SetDraft) -> Bool {
        guard FreeExerciseCatalog.supportsForJournal(draft.exerciseID, version: draft.exerciseVersion) else {
            return false
        }
        if let detected = draft.detectedReps, detected < 0 {
            return false
        }
        return true
    }

    private static func wholeSecondUTC(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }

    private func read() throws(TrainingFailure) -> Journal {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            lastRead = nil
            return Journal()
        } catch {
            lastRead = nil
            throw .unavailable
        }

        if let lastRead, lastRead.bytes == data { return lastRead.journal }
        lastRead = nil
        guard let value = try? JSONDecoder().decode(Journal.self, from: data),
              value.schema == Self.currentSchema,
              value.minWriterSchema <= Self.currentSchema,
              value.generation >= 0,
              value.sessionSequences.values.allSatisfy({ $0 >= 0 }),
              Set(value.outbox.map(\.eventID)).count == value.outbox.count,
              value.deleted.values.allSatisfy({ $0 > 1 }),
              value.sets.allSatisfy({ id, item in
                  id == item.draft.setID &&
                  value.deleted[id] == nil &&
                  item.revision > 0 &&
                  item.confirmedReps > 0 &&
                  (item.restUntil.map { item.draft.sessionID != nil && $0 >= item.draft.finishedAt } ?? true) &&
                  Self.accepts(item.draft)
              }),
              value.pendingDrafts.allSatisfy({ id, draft in
                  id == draft.setID && Self.accepts(draft)
              }),
              value.outbox.allSatisfy({ event in
                  event.sequence > 0 && event.sequence <= (value.sessionSequences[event.sessionID] ?? 0) &&
                  event.elapsedMs >= 0 && event.revision > 0
              }),
              value.deletedActivityRecords.values.allSatisfy({ $0 > 1 }),
              value.activityRecords.allSatisfy({ id, record in
                  Self.acceptsActivityRecord(id: id, record: record, deleted: value.deletedActivityRecords)
              }),
              value.setDetails.allSatisfy({ id, detail in
                  id == detail.setID && value.sets[id] != nil && Self.acceptsSetDetail(detail)
              }) else {
            throw .damagedStore
        }
        lastRead = (data, value)
        return value
    }

    private static func acceptsSetDetail(_ detail: SetDetailRecord) -> Bool {
        if let load = detail.loadValue, (!load.isFinite || load <= 0) {
            return false
        }
        if let rpe = detail.rpe, !(1...10).contains(rpe) {
            return false
        }
        if let rest = detail.restSeconds, rest < 0 {
            return false
        }
        if let eval = detail.evaluatedReps, eval < 0 {
            return false
        }
        if let clean = detail.cleanReps {
            if clean < 0 { return false }
            if let eval = detail.evaluatedReps, clean > eval { return false }
        }
        return true
    }

    private static func acceptsActivityRecord(
        id: UUID,
        record: ActivityMetricRecord,
        deleted: [UUID: Int]
    ) -> Bool {
        guard id == record.id,
              deleted[id] == nil,
              record.revision > 0,
              let def = ExerciseCatalog.definition(for: record.exerciseID),
              def.version == record.exerciseVersion else {
            return false
        }
        switch def.metricKind {
        case .durationSeconds:
            return (record.durationSeconds ?? 0) > 0 && record.distanceMeters == nil
        case .distanceMeters:
            guard let meters = record.distanceMeters, meters.isFinite, meters > 0 else {
                return false
            }
            if let sec = record.durationSeconds, sec <= 0 {
                return false
            }
            return true
        case .reps:
            return false
        }
    }

    private func write(_ journal: inout Journal) throws(TrainingFailure) {
        guard journal.generation < Int64.max else { throw .damagedStore }
        do {
            var directory = folder
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var directoryValues = URLResourceValues()
            directoryValues.isExcludedFromBackup = true
            try directory.setResourceValues(directoryValues)

            journal.generation += 1
            let data = try JSONEncoder().encode(journal)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])

            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var targetFile = file
            try targetFile.setResourceValues(fileValues)
            lastRead = (data, journal)
        } catch {
            lastRead = nil
            throw .saveFailed
        }
    }
}
