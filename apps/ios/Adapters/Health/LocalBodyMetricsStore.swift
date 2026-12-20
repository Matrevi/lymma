import Foundation
import TrainingCore

/// 本机受保护原子存储：持久化用户手工录入的每日体重、体脂率与活动能量消耗。
/// - 严格遵循「缺测不填零」：未录入字段保持 `nil`，所有字段清除后自动移除当日条目；
/// - 允许用户显式录入 `0` 大卡（对齐 v3 `EnergyProgress.parse(..., allowZero: true)`）。
actor LocalBodyMetricsStore: PhoneBodyMetricsStore {
    private static let currentSchema = 1

    private struct Storage: Codable {
        let schema: Int
        let minWriterSchema: Int
        var generation: Int64
        var records: [String: StoredBodyMetricRecord]

        init(
            schema: Int = LocalBodyMetricsStore.currentSchema,
            minWriterSchema: Int = LocalBodyMetricsStore.currentSchema,
            generation: Int64 = 0,
            records: [String: StoredBodyMetricRecord] = [:]
        ) {
            self.schema = schema
            self.minWriterSchema = minWriterSchema
            self.generation = generation
            self.records = records
        }
    }

    private let folder: URL
    private let now: @Sendable () -> Date
    private var file: URL { folder.appending(path: "body_metrics.json") }
    // 仅复用趋势页已经读到的体重和体脂。不落盘，账号实例结束后销毁。
    private var healthReadings: [String: DailyBodyMetricInput] = [:]
    private var readingTimeZone: String?

    func refreshBodyMeasurements(_ samples: [ExtendedHealthDaySample]?, in interval: DateInterval, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = SportDates.key(interval.start, calendar: calendar)
        let end = SportDates.key(interval.end, calendar: calendar)
        let first = calendar.date(byAdding: .day, value: -90, to: interval.end) ?? interval.start
        let oldest = SportDates.key(first, calendar: calendar)
        if readingTimeZone != timeZone.identifier || samples == nil {
            healthReadings.removeAll()
        }
        readingTimeZone = timeZone.identifier
        healthReadings = healthReadings.filter { oldest <= $0.key && $0.key < start }
        for item in samples ?? [] where start <= item.localDate && item.localDate < end {
            guard item.weightKg != nil || item.bodyFatPercent != nil else { continue }
            healthReadings[item.localDate] = DailyBodyMetricInput(localDate: item.localDate,
                weightKg: item.weightKg, bodyFatPercent: item.bodyFatPercent)
        }
    }

    func availableBodyMeasurements(timeZone: TimeZone) async -> [DailyBodyMetricInput] {
        guard readingTimeZone == timeZone.identifier else { return [] }
        return healthReadings.values.sorted { $0.localDate < $1.localDate }
    }

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "BodyMetrics"),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.folder = folder
        self.now = now
    }

    func record(for localDate: String) throws(TrainingFailure) -> StoredBodyMetricRecord? {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        return try read().records[localDate]
    }

    func allRecords() throws(TrainingFailure) -> [StoredBodyMetricRecord] {
        try read().records.values.sorted { $0.localDate < $1.localDate }
    }

    @discardableResult
    func saveWeight(_ weightKg: Double?, for localDate: String) throws(TrainingFailure) -> StoredBodyMetricRecord? {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        if let weightKg, (!weightKg.isFinite || weightKg < 10.0 || weightKg > 400.0) {
            throw .invalidInput
        }
        return try mutate(localDate: localDate) { rec in
            rec.weightKg = weightKg.map { ($0 * 10.0).rounded() / 10.0 }
        }
    }

    @discardableResult
    func saveBodyFatPercent(_ bodyFatPercent: Double?, for localDate: String) throws(TrainingFailure) -> StoredBodyMetricRecord? {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        if let bodyFatPercent, (!bodyFatPercent.isFinite || bodyFatPercent < 1.0 || bodyFatPercent >= 80.0) {
            throw .invalidInput
        }
        return try mutate(localDate: localDate) { rec in
            rec.bodyFatPercent = bodyFatPercent.map { ($0 * 10.0).rounded() / 10.0 }
        }
    }

    @discardableResult
    func saveActiveEnergyKcal(_ kcal: Double?, for localDate: String) throws(TrainingFailure) -> StoredBodyMetricRecord? {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        if let kcal, (!kcal.isFinite || kcal < 0.0 || kcal > 99_999.0) {
            throw .invalidInput
        }
        return try mutate(localDate: localDate) { rec in
            rec.activeEnergyKcal = kcal.map { $0.rounded() }
        }
    }

    func clearRecord(for localDate: String) throws(TrainingFailure) {
        guard CalendarDayPlan.isValidLocalDateKey(localDate) else { throw .invalidInput }
        var storage = try read()
        guard storage.records.removeValue(forKey: localDate) != nil else { return }
        try write(&storage)
    }

    // MARK: - Internal Helpers

    private func mutate(
        localDate: String,
        transform: (inout StoredBodyMetricRecord) -> Void
    ) throws(TrainingFailure) -> StoredBodyMetricRecord? {
        var storage = try read()
        var current = storage.records[localDate] ?? StoredBodyMetricRecord(localDate: localDate, updatedAt: now())
        transform(&current)
        current.updatedAt = now()

        if current.isEmpty {
            storage.records[localDate] = nil
            try write(&storage)
            return nil
        }

        storage.records[localDate] = current
        try write(&storage)
        return current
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
              value.records.allSatisfy({ key, record in
                  key == record.localDate && CalendarDayPlan.isValidLocalDateKey(key) && Self.isValidRecord(record)
              }) else {
            throw .damagedStore
        }
        return value
    }

    private static func isValidRecord(_ record: StoredBodyMetricRecord) -> Bool {
        if let w = record.weightKg, (!w.isFinite || w < 10.0 || w > 400.0) { return false }
        if let f = record.bodyFatPercent, (!f.isFinite || f < 1.0 || f >= 80.0) { return false }
        if let e = record.activeEnergyKcal, (!e.isFinite || e < 0.0 || e > 99_999.0) { return false }
        return !record.isEmpty
    }

    private func write(_ storage: inout Storage) throws(TrainingFailure) {
        do {
            var directory = folder
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            try directory.setResourceValues(dirValues)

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
