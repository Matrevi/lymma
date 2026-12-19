import Foundation
import TrainingCore

/// 单账号隔离的本机受保护个人资料与成长 XP 存储（`profile.json` + `avatar.jpg` + `cover.jpg`）。
/// 与训练日记、社群帖子物理隔离，支持访客态与多登录账号切换不串户。
actor LocalProfileStore: PhoneProfileStore {
    private static let currentSchema = 1

    private struct Storage: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var profile: PhoneProfileRecord
        var growthEvents: [GrowthXPEvent]

        enum CodingKeys: String, CodingKey {
            case schema, minWriterSchema, generation, profile, growthEvents
        }

        init(
            schema: Int = LocalProfileStore.currentSchema,
            minWriterSchema: Int = LocalProfileStore.currentSchema,
            generation: Int64 = 0,
            profile: PhoneProfileRecord = PhoneProfileRecord(),
            growthEvents: [GrowthXPEvent] = []
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.profile = profile
            self.growthEvents = growthEvents
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schema = try container.decode(Int.self, forKey: .schema)
            minWriterSchema = try container.decodeIfPresent(Int.self, forKey: .minWriterSchema) ?? 1
            generation = try container.decodeIfPresent(Int64.self, forKey: .generation) ?? 0
            profile = try container.decodeIfPresent(PhoneProfileRecord.self, forKey: .profile) ?? PhoneProfileRecord()
            growthEvents = try container.decodeIfPresent([GrowthXPEvent].self, forKey: .growthEvents) ?? []
        }
    }

    private let folder: URL
    private var file: URL { folder.appending(path: "profile.json") }
    private func imageURL(for kind: ProfileImageAssetKind) -> URL {
        folder.appending(path: "\(kind.rawValue).jpg")
    }

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Profile")) {
        self.folder = folder
    }

    func profile() throws(TrainingFailure) -> PhoneProfileRecord {
        var record = try read().profile
        record.hasAvatarImage = FileManager.default.fileExists(atPath: imageURL(for: .avatar).path)
        record.hasCoverImage = FileManager.default.fileExists(atPath: imageURL(for: .cover).path)
        return record
    }

    @discardableResult
    func setNickname(_ nickname: String) throws(TrainingFailure) -> PhoneProfileRecord {
        let cleaned = String(nickname.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PhoneProfileRecord.maxNicknameLength))
        var storage = try read()
        storage.profile.nickname = cleaned
        try write(&storage)
        return try profile()
    }

    @discardableResult
    func setSignature(_ signature: String) throws(TrainingFailure) -> PhoneProfileRecord {
        let cleaned = String(signature.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PhoneProfileRecord.maxSignatureLength))
        var storage = try read()
        storage.profile.signature = cleaned
        try write(&storage)
        return try profile()
    }

    @discardableResult
    func setOutfit(_ outfitID: String) throws(TrainingFailure) -> PhoneProfileRecord {
        let cleaned = outfitID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw .invalidInput }
        var storage = try read()
        storage.profile.outfitID = cleaned
        try write(&storage)
        return try profile()
    }

    @discardableResult
    func setSelectedAvatar(_ avatarID: String) throws(TrainingFailure) -> PhoneProfileRecord {
        guard AvatarProfileCatalog.isValidAvatarID(avatarID) else { throw .invalidInput }
        var storage = try read()
        storage.profile.selectedAvatarID = avatarID
        try write(&storage)
        return try profile()
    }

    func replaceImage(_ kind: ProfileImageAssetKind, data: Data?) throws(TrainingFailure) {
        let url = imageURL(for: kind)
        var storage = try read()
        do {
            if let data {
                guard !data.isEmpty else { throw TrainingFailure.invalidInput }
                try ensureProtectedDirectory()
                var target = url
                try data.write(to: target, options: [.atomic, .completeFileProtectionUnlessOpen])
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try target.setResourceValues(values)
                switch kind {
                case .avatar: storage.profile.hasAvatarImage = true
                case .cover: storage.profile.hasCoverImage = true
                }
            } else {
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                switch kind {
                case .avatar: storage.profile.hasAvatarImage = false
                case .cover: storage.profile.hasCoverImage = false
                }
            }
        } catch let failure as TrainingFailure {
            throw failure
        } catch {
            throw .saveFailed
        }
        try write(&storage)
    }

    func loadImageData(_ kind: ProfileImageAssetKind) throws(TrainingFailure) -> Data? {
        let url = imageURL(for: kind)
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw .unavailable
        }
    }

    /// 幂等记录一次成长 XP 事件并重算当前五级桌宠快照（按 `sourceKey + ruleVersion` 去重）。
    @discardableResult
    func recordGrowthEvent(
        _ event: GrowthXPEvent,
        currentLocalDate: String
    ) throws(TrainingFailure) -> AvatarGrowthSnapshot {
        guard CalendarDayPlan.isValidLocalDateKey(event.localDate),
              CalendarDayPlan.isValidLocalDateKey(currentLocalDate),
              !event.sourceKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .invalidInput
        }
        var storage = try read()
        let alreadyExists = storage.growthEvents.contains {
            $0.sourceKey == event.sourceKey && $0.ruleVersion == event.ruleVersion
        }
        if !alreadyExists {
            storage.growthEvents.append(event)
        }
        let snapshot = AvatarGrowthEngine.evaluate(
            events: storage.growthEvents,
            currentLocalDate: currentLocalDate,
            historicalPeakTier: storage.profile.peakTierReached,
            historicalFirstSetHeadband: storage.profile.hasFirstSetHeadband
        )
        storage.profile.peakTierReached = max(storage.profile.peakTierReached, snapshot.peakTierReached)
        storage.profile.hasFirstSetHeadband = storage.profile.hasFirstSetHeadband || snapshot.hasFirstSetHeadband
        try write(&storage)
        return snapshot
    }

    func growthSnapshot(currentLocalDate: String) throws(TrainingFailure) -> AvatarGrowthSnapshot {
        guard CalendarDayPlan.isValidLocalDateKey(currentLocalDate) else { throw .invalidInput }
        let storage = try read()
        return AvatarGrowthEngine.evaluate(
            events: storage.growthEvents,
            currentLocalDate: currentLocalDate,
            historicalPeakTier: storage.profile.peakTierReached,
            historicalFirstSetHeadband: storage.profile.hasFirstSetHeadband
        )
    }

    // MARK: - Atomic Protected Storage

    private func ensureProtectedDirectory() throws {
        var directory = folder
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )
        var dirValues = URLResourceValues()
        dirValues.isExcludedFromBackup = true
        try directory.setResourceValues(dirValues)
    }

    private func read() throws(TrainingFailure) -> Storage {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return Storage()
        } catch {
            throw .unavailable
        }

        guard let value = try? JSONDecoder().decode(Storage.self, from: data),
              value.schema == Self.currentSchema,
              value.minWriterSchema <= Self.currentSchema,
              value.generation >= 0,
              AvatarProfileCatalog.isValidAvatarID(value.profile.selectedAvatarID) else {
            throw .damagedStore
        }
        return value
    }

    private func write(_ storage: inout Storage) throws(TrainingFailure) {
        do {
            try ensureProtectedDirectory()
            storage.generation += 1
            let data = try JSONEncoder().encode(storage)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])

            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var target = file
            try target.setResourceValues(fileValues)
        } catch {
            throw .saveFailed
        }
    }
}
