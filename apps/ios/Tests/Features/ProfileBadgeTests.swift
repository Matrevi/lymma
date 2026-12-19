import Testing
import UIKit
@testable import LymmaPhone

@MainActor @Test func achievementFilesMatchTheCharacterCatalog() throws {
    let badges = ProfileBadge.allCases
    #expect(badges.map(\.rawValue) == Array(1...13))
    #expect(badges.map(\.title) == [
        "一键开燃", "三刷玩家", "心跳打碟机", "肩上造浪", "核心锁定", "麒麟臂觉醒", "反重力少女",
        "人间小弹簧", "破风玩家", "爆燃模式", "自律外挂", "六边形战马", "马力全开"
    ])
    for badge in badges {
        let expected = String(format: "badge-%02d", badge.rawValue)
        #expect(badge.imageName == expected)
        let image = try #require(UIImage(named: expected)?.cgImage)
        #expect(image.width == 1024 && image.height == 1024)
        #expect(!badge.condition.isEmpty)
    }
    #expect(UIImage(named: "achievements-overview") == nil)
    #expect(UIImage(named: "lymma-sport-badges") == nil)
}

@Test func achievementShelfPrioritizesEarnedWithoutChangingNumberOrder() {
    let shelf = BadgeCollection.preview
    #expect(shelf.ordered.map(\.rawValue) == [1, 2, 5, 9, 3, 4, 6, 7, 8, 10, 11, 12])
    #expect(ProfileBadge.allCases.map(\.stars) == [1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 5])
    #expect(shelf.featured(for: .automatic) == [.runner, .plank, .triple])
    #expect(shelf.earnedCount == 4)
    #expect(shelf.ordered.prefix(4).allSatisfy(shelf.earned.contains))
    #expect(shelf.ordered.dropFirst(4).allSatisfy { !shelf.earned.contains($0) })
    let none = BadgeCollection(earned: [])
    #expect(none.ordered.count == 12)
    #expect(none.featured(for: .automatic).isEmpty)
    #expect(none.progress.isEmpty)
    let one = BadgeCollection(earned: [.runner])
    #expect(one.featured(for: .automatic) == [.runner])
    let pair = BadgeCollection(earned: [.start, .runner])
    #expect(pair.featured(for: .automatic) == [.runner, .start])
}

@Test func customDisplayPreservesOrderAndNeverFillsGapsWithLockedBadges() {
    let shelf = BadgeCollection.preview
    let input = BadgeDisplay.custom([.plank, .jacks, .plank, .hero, .start, .runner, .triple])
    #expect(shelf.featured(for: input) == [.plank, .start, .runner])
    #expect(shelf.featured(for: .custom([.start, .burpee])) == [.start])
    #expect(shelf.featured(for: .custom([])).isEmpty)
    #expect(BadgeCollection(earned: []).featured(for: input).isEmpty)
    #expect(shelf.ordered.first == .start)
}

@MainActor @Test func badgeDisplayStoresOnlyTheLocalSelectionAndRestoresAutomatic() throws {
    let id = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    let session = FrontendSession(defaults: store)
    #expect(session.badgeDisplay == .automatic)
    session.badgeDisplay = .custom([.start, .runner])
    #expect(FrontendSession(defaults: store).badgeDisplay == .custom([.start, .runner]))
    #expect(FrontendSession().badgeDisplay == .automatic)
    session.badgeDisplay = .custom([])
    #expect(FrontendSession(defaults: store).badgeDisplay == .custom([]))
    session.badgeDisplay = .automatic
    #expect(store.object(forKey: BadgeDisplay.key) == nil)
    store.set([99, 5, 5, 3, 2], forKey: BadgeDisplay.key)
    #expect(BadgeCollection.preview.featured(for: FrontendSession(defaults: store).badgeDisplay) == [.plank, .triple])
    store.set("bad-data", forKey: BadgeDisplay.key)
    #expect(FrontendSession(defaults: store).badgeDisplay == .automatic)
}

@Test func hiddenBadgeRequiresEveryDistinctStandardBadge() {
    let standard = Array(ProfileBadge.allCases.dropLast())
    for missing in standard {
        let partial = BadgeCollection(earned: Set(standard.filter { $0 != missing } + [.hero, .hero]))
        #expect(partial.earnedCount == 11)
        #expect(!partial.ordered.contains(.hero))
        #expect(!partial.earned.contains(.hero))
    }
    let complete = BadgeCollection(earned: Set(standard + standard))
    #expect(complete.earnedCount == 12)
    #expect(complete.ordered == ProfileBadge.allCases)
    #expect(complete.earned.contains(.hero))
    #expect(complete.featured(for: .automatic) == [.hero, .allRound, .discipline])
    #expect(complete.featured(for: .custom([.start])) == [.start])
    #expect(complete.ordered.last?.condition == "集齐全部 12 枚不同的角色徽章")
}

@Test func achievementConditionsKeepTimeWindowsAndCompoundGoals() {
    #expect(ProfileBadge.start.condition == "首次单次训练满 5 分钟")
    #expect(ProfileBadge.triple.condition.contains("任意连续 7 天"))
    #expect(ProfileBadge.discipline.condition.contains("连续 4 个自然周"))
    #expect(ProfileBadge.allRound.condition.contains("30 个有效训练日"))
    #expect(ProfileBadge.allRound.condition.contains("5 种不同的训练动作"))
    #expect(BadgeCollection.preview.progress[.allRound]?.count == 2)
}
