import Foundation
import Testing
@testable import LymmaPhone

@Test func swipeLocksTheFirstDirectionAndStopsAtTheEnds() throws {
    func swipe(_ page: PhonePage, _ x: CGFloat, _ y: CGFloat = 0) -> TabSwipe? {
        TabSwipe(from: page, translation: CGPoint(x: x, y: y), width: 400)
    }
    #expect(swipe(.home, 20) == nil)
    #expect(swipe(.home, -20)?.target == .health)
    #expect(swipe(.health, 20)?.target == .home)
    #expect(swipe(.health, -20)?.target == .community)
    #expect(swipe(.community, 20)?.target == .health)
    #expect(swipe(.community, -20) == nil)
    #expect(swipe(.health, 14, 12) == nil)
    #expect(swipe(.health, 0, -24) == nil)
    let left = try #require(swipe(.health, -18, 4))
    #expect(left.offset(for: 220) == 0)
    #expect(left.offset(for: -900) == -400)
    #expect(!left.commits(translation: 220, velocity: 1200))
}

@Test func tabSwipeUsesDistanceOrDeliberateFlick() throws {
    for direction in [CGFloat(1), -1] {
        let drag = try #require(TabSwipe(from: .health, translation: CGPoint(x: direction * 20, y: 0), width: 400))
        #expect(!drag.commits(translation: direction * 65, velocity: 0))
        #expect(drag.commits(translation: direction * 105, velocity: 0))
        #expect(drag.commits(translation: direction * 47, velocity: direction * 950))
        #expect(!drag.commits(translation: direction * 12, velocity: direction * 980))
        #expect(!drag.commits(translation: direction * 116, velocity: -direction * 950))
    }
}

@Test func tabSwipeLeavesBothEdgesAndLocalControlsAlone() {
    let frame = CGRect(x: 0, y: 54, width: 390, height: 700)
    let control = CGRect(x: 30, y: 120, width: 330, height: 70)
    func allowed(_ x: CGFloat, _ y: CGFloat) -> Bool {
        TabSwipe.allows(CGPoint(x: x, y: y), in: frame, excluding: [control])
    }
    #expect(!allowed(20, 250))
    #expect(!allowed(370, 250))
    #expect(!allowed(190, 130))
    #expect(!allowed(190, 802))
    #expect(allowed(98, 306))
}
