import SwiftUI

enum PhonePage: String, Codable, CaseIterable {
    case home, health, community

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        switch try container.decode(String.self) {
        case "home": self = .home
        case "exercise", "nutrition", "health": self = .health
        case "community", "profile": self = .community
        default: throw DecodingError.dataCorruptedError(in: container, debugDescription: "未知启动页面")
        }
    }

    var label: String {
        switch self {
        case .home: "运动"
        case .health: "健康"
        case .community: "社交"
        }
    }
}

enum PhoneAppearance: String, Codable, CaseIterable {
    case system, light, dark

    var label: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// 仅保存界面与操作偏好。训练目标、记录和饮食排除项不属于这组数据。
struct PhonePreferences: Codable, Equatable {
    static let key = "lymma.phonePreferences.v1"
    static let portionRange = 1...6

    var startup: PhonePage = .home
    var haptics = true
    var appearance: PhoneAppearance = .system
    var weather = true
    var character = true
    var startMuted = false
    var servings = 1
    var community: CommunityScope = .recommended
    var singleColumn = false

    static func load(from defaults: UserDefaults?) -> Self {
        #if DEBUG
        if defaults == nil, ShowcaseProbe.id != nil { return Self(startup: .community) }
        #endif
        guard let data = defaults?.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              portionRange.contains(value.servings) else { return Self() }
        return value
    }

    func save(to defaults: UserDefaults?) {
        guard let defaults, Self.portionRange.contains(servings),
              let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
