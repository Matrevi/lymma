import SwiftUI
import TrainingCore

/// 编号对应 assets/badges/achievements/README.md。界面只消费获得状态，不发放奖励。
enum ProfileBadge: Int, CaseIterable, Identifiable {
    case start = 1, triple, jacks, press, plank, curl, rope, squat, runner, burpee, discipline, allRound, hero

    var id: Int { rawValue }
    var imageName: String { String(format: "badge-%02d", rawValue) }

    var stars: Int {
        switch self {
        case .start, .triple, .jacks: 1
        case .press, .plank, .curl, .rope, .squat: 2
        case .runner, .burpee, .discipline: 3
        case .allRound: 4
        case .hero: 5
        }
    }

    private var text: (title: String, condition: String) {
        switch self {
        case .start: ("一键开燃", "首次单次训练满 5 分钟")
        case .triple: ("三刷玩家", "任意连续 7 天内，至少有 3 个有效训练日")
        case .jacks: ("心跳打碟机", "累计完成 300 次开合跳")
        case .press: ("肩上造浪", "累计完成 150 次哑铃肩上推举")
        case .plank: ("核心锁定", "累计完成 10 分钟平板支撑")
        case .curl: ("麒麟臂觉醒", "累计完成 200 次哑铃弯举")
        case .rope: ("反重力少女", "累计完成 1,000 次跳绳")
        case .squat: ("人间小弹簧", "累计完成 300 次徒手深蹲")
        case .runner: ("破风玩家", "累计跑步 20 公里")
        case .burpee: ("爆燃模式", "累计完成 100 次波比跳")
        case .discipline: ("自律外挂", "连续 4 个自然周，每周至少有 3 个有效训练日")
        case .allRound: ("六边形战马", "累计至少 30 个有效训练日\n且完成至少 5 种不同的训练动作")
        case .hero: ("马力全开", "集齐全部 12 枚不同的角色徽章")
        }
    }

    var title: String { text.title }
    var condition: String { text.condition }
    var usesTrainingDays: Bool { self == .triple || self == .discipline || self == .allRound }
}

struct BadgeProgress {
    let value: Int
    let goal: Int
    let unit: String

    init(_ value: Int, of goal: Int, unit: String) {
        self.value = value
        self.goal = goal
        self.unit = unit
    }
}

/// 只保存本机的陈列顺序。未设置时自动挑选，明确清空则保留空位。
enum BadgeDisplay: Equatable {
    case automatic
    case custom([ProfileBadge])

    static let limit = 3
    static let key = "lymma.badgeDisplay.v1"

    static func load(from defaults: UserDefaults?) -> Self {
        guard let ids = defaults?.array(forKey: key) as? [Int] else { return .automatic }
        let badges = ids.compactMap(ProfileBadge.init(rawValue:))
        return badges.isEmpty && !ids.isEmpty ? .automatic : .custom(badges)
    }

    func save(to defaults: UserDefaults?) {
        switch self {
        case .automatic: defaults?.removeObject(forKey: Self.key)
        case .custom(let badges): defaults?.set(badges.map(\.id), forKey: Self.key)
        }
    }
}

struct BadgeCollection {
    static let empty = BadgeCollection(earned: [])
    static let regular = ProfileBadge.allCases.filter { $0 != .hero }
    let earned: Set<ProfileBadge>
    let progress: [ProfileBadge: [BadgeProgress]]
    let ordered: [ProfileBadge]
    let earnedCount: Int

    var ranked: [ProfileBadge] {
        earned.sorted { ($0.stars, $0.id) > ($1.stars, $1.id) }
    }

    func featured(for display: BadgeDisplay) -> [ProfileBadge] {
        switch display {
        case .automatic:
            return Array(ranked.prefix(BadgeDisplay.limit))
        case .custom(let selection):
            var available = earned
            return Array(selection.filter { available.remove($0) != nil }.prefix(BadgeDisplay.limit))
        }
    }

    init(earned: Set<ProfileBadge>, progress: [ProfileBadge: [BadgeProgress]] = [:]) {
        let obtained = Self.regular.filter(earned.contains)
        let locked = Self.regular.filter { !earned.contains($0) }
        let bonus: [ProfileBadge] = locked.isEmpty ? [.hero] : []
        self.earned = Set(obtained + bonus)
        self.earnedCount = obtained.count
        self.ordered = obtained + locked + bonus
        self.progress = progress
    }

    // 合成的本地界面快照，和训练日记隔离。未提供的进度保持缺失。
    static let preview = BadgeCollection(earned: [.start, .triple, .plank, .runner], progress: [
        .jacks: [.init(180, of: 300, unit: "次")],
        .press: [.init(85, of: 150, unit: "次")],
        .curl: [.init(128, of: 200, unit: "次")],
        .rope: [.init(620, of: 1000, unit: "次")],
        .squat: [.init(104, of: 300, unit: "次")],
        .burpee: [.init(36, of: 100, unit: "次")],
        .discipline: [.init(2, of: 4, unit: "周")],
        .allRound: [.init(16, of: 30, unit: "天"), .init(4, of: 5, unit: "种动作")]
    ])

    /// 将 PB 后端 `AchievementDashboardSnapshot` 投影为前端 13 枚徽章展示集合。
    static func from(_ snapshot: AchievementDashboardSnapshot) -> BadgeCollection {
        func mapID(_ id: AchievementID) -> ProfileBadge? {
            let suffix = id.rawValue.replacingOccurrences(of: "badge-", with: "")
            return Int(suffix).flatMap(ProfileBadge.init(rawValue:))
        }
        var earnedSet = Set<ProfileBadge>()
        var progressMap: [ProfileBadge: [BadgeProgress]] = [:]
        for item in snapshot.items {
            guard let badge = mapID(item.id) else { continue }
            if item.isUnlocked {
                earnedSet.insert(badge)
            }
            if !item.progressItems.isEmpty {
                progressMap[badge] = item.progressItems.map { BadgeProgress($0.value, of: $0.goal, unit: $0.unit) }
            }
        }
        return BadgeCollection(earned: earnedSet, progress: progressMap)
    }
}

extension EnvironmentValues {
    @Entry var profileBadges = BadgeCollection.empty
}
