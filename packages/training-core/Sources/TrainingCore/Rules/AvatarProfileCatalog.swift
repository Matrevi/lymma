import Foundation

/// 角色与社区头像元数据（对齐 `assets/avatars/README.md`）。
/// 编号仅标识外观，不代表成长等级，也不反推成就达标。
public struct AvatarProfile: Sendable, Codable, Equatable {
    public let id: String
    public let displayName: String
    public let isMascot: Bool

    public init(id: String, displayName: String, isMascot: Bool) {
        self.id = id
        self.displayName = displayName
        self.isMascot = isMascot
    }
}

/// 12 位用户角色（前导零 `"01"`–`"12"`）与默认主 IP 墨驰（`"mochi"`）。
public enum AvatarProfileCatalog {
    public static let defaultMascotID = "mochi"

    public static let communityProfiles: [AvatarProfile] = [
        AvatarProfile(id: "01", displayName: "青柠", isMascot: false),
        AvatarProfile(id: "02", displayName: "布丁", isMascot: false),
        AvatarProfile(id: "03", displayName: "莓桃", isMascot: false),
        AvatarProfile(id: "04", displayName: "海盐", isMascot: false),
        AvatarProfile(id: "05", displayName: "云杉", isMascot: false),
        AvatarProfile(id: "06", displayName: "栗金", isMascot: false),
        AvatarProfile(id: "07", displayName: "轻羽", isMascot: false),
        AvatarProfile(id: "08", displayName: "芋圆", isMascot: false),
        AvatarProfile(id: "09", displayName: "霜刃", isMascot: false),
        AvatarProfile(id: "10", displayName: "赤焰", isMascot: false),
        AvatarProfile(id: "11", displayName: "抹茶", isMascot: false),
        AvatarProfile(id: "12", displayName: "蓝莓", isMascot: false)
    ]

    public static let mascot = AvatarProfile(id: defaultMascotID, displayName: "墨驰", isMascot: true)

    public static let all: [AvatarProfile] = communityProfiles + [mascot]

    private static let byID: [String: AvatarProfile] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    public static func profile(for id: String) -> AvatarProfile? {
        byID[id]
    }

    public static func isValidAvatarID(_ id: String) -> Bool {
        byID[id] != nil
    }
}
