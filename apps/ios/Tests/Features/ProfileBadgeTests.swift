import Testing
import UIKit
@testable import LymmaPhone

@MainActor @Test func profileUsesTheFirstThreeLibraryBadges() throws {
    let badges = ProfileBadge.allCases
    #expect(badges.count == 12)
    #expect(Array(ProfileBadge.featured) == [.debut, .flame, .summit])
    #expect(Set(badges.map(\.id)).count == badges.count)
    var regions = [CGRect]()
    for badge in badges {
        let image = try #require(badge.artwork)
        #expect(image.width == image.height)
        #expect(image.width >= 300)
        #expect(!regions.contains { $0.intersects(badge.region) })
        regions.append(badge.region)
    }
}
