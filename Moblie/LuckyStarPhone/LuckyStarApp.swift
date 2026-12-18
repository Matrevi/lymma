import SwiftUI

@main
struct LuckyStarApp: App {
    @StateObject private var library = SessionLibrary()
    @StateObject private var health = HealthService()
    @StateObject private var community = CommunityStore.shared

    init() {
        WatchConnector.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(health)
                .environmentObject(community)
                .tint(.orange)
                .onAppear {
                    WatchConnector.shared.library = library
                    LiveSessionStore.shared.library = library
                    library.load()
                }
        }
    }
}

// MARK: - 格式化

enum Fmt {
    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    static func km(_ m: Double) -> String { String(format: "%.2f", m / 1000) }
    static func cm(_ m: Double) -> String { String(format: "%.0f", m * 100) }
    static func f1(_ v: Double) -> String { String(format: "%.1f", v) }
    static func f2(_ v: Double) -> String { String(format: "%.2f", v) }
}

/// 指标小卡片。
struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(color)
                if !unit.isEmpty { Text(unit).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}
