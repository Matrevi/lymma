import Foundation
import SwiftUI
import RepCore

@MainActor
final class SetJournal: ObservableObject {
    @Published private(set) var entries: [TrainingSet] = []
    @Published var error: String?
    private var file: URL?

    init() { load() }

    func load() {
        do {
            let base = try FileManager.default.url(for: .applicationSupportDirectory,
                                                   in: .userDomainMask, appropriateFor: nil, create: true)
            var directory = base.appendingPathComponent("PrivateSets", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var settings = URLResourceValues()
            settings.isExcludedFromBackup = true
            try directory.setResourceValues(settings)
            let url = directory.appendingPathComponent("sets.json")
            if FileManager.default.fileExists(atPath: url.path) {
                entries = try JSONDecoder().decode([TrainingSet].self, from: Data(contentsOf: url))
            }
            file = url
            error = nil
        } catch {
            file = nil
            self.error = "无法打开训练记录。请解锁设备后重试，原文件将保留。"
        }
    }

    @discardableResult
    func replace(with sets: [TrainingSet]) -> Bool {
        guard let file else {
            error = "训练记录尚未载入，请先重试。"
            return false
        }
        do {
            let data = try JSONEncoder().encode(sets)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            entries = sets
            return true
        } catch {
            self.error = "写入失败，请检查可用存储空间。"
            return false
        }
    }
}
