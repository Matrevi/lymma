import Testing
import UIKit
@testable import LymmaPhone

@MainActor @Test func characterPickerStartsWithMochiBeforeTheTwelvePreviews() throws {
    let portraits = CharacterPreview.catalog
    #expect(portraits.map(\.name) == ["墨驰", "青柠", "布丁", "莓桃", "海盐", "云杉", "栗金",
                                    "轻羽", "芋圆", "霜刃", "赤焰", "抹茶", "蓝莓"])
    #expect(portraits.map(\.id) == Array(0...12))
    for (index, item) in portraits.enumerated() {
        let expected = index == 0 ? "lymma-mochi-portrait" : String(format: "avatar-community-%02d", index)
        #expect(item.imageName == expected)
        let image = try #require(UIImage(named: item.imageName)?.cgImage)
        #expect(image.width == 256 && image.height == 256)
    }
}

@Test func mochiIgnoresVerticalDragsAndTurnsOnceAcrossItsWindow() {
    #expect(MochiTurn.delta(CGSize(width: 30, height: 80), width: 300) == 0)
    #expect(MochiTurn.delta(CGSize(width: 150, height: 1), width: 300) == .pi)
    #expect(MochiTurn.delta(CGSize(width: -75, height: 4), width: 300) == -.pi / 2)
    #expect(MochiTurn.delta(CGSize(width: 45, height: 0), width: 0) == 0)
}

@Test func obliqueViewsReturnToFrontWithoutStartingAGreeting() {
    for distance: CGFloat in [-40, 40] {
        let angle = MochiTurn.delta(CGSize(width: distance, height: 0), width: 320)
        #expect(angle == (distance < 0 ? -Float.pi / 4 : Float.pi / 4))
        var performance = MochiPerformance()
        #expect(performance.tap(yaw: angle, now: 0) == .center)
        #expect(performance.active == nil)
    }
}
