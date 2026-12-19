import Testing
import Foundation
@testable import LymmaPhone

@Test func cartDropUsesActualControlCentres() throws {
    let row = CGRect(x: 324, y: 428, width: 44, height: 44)
    let bar = CGRect(x: 95, y: 680, width: 200, height: 52)
    let drop = try #require(CartDrop(source: row, target: bar, reduceMotion: false))
    #expect(drop.position(at: 0) == CGPoint(x: 346, y: 450))
    #expect(drop.position(at: 1) == CGPoint(x: 195, y: 706))
    let middle = drop.position(at: 0.5)
    #expect(middle.x == (row.midX + bar.midX) / 2)
    #expect(middle.y < (row.midY + bar.midY) / 2)
    #expect(drop.position(at: 2) == drop.end)
}

@Test func cartDropSkipsInaccessibleTargetsAndReducedMotion() {
    let frame = CGRect(x: 50, y: 200, width: 44, height: 44)
    #expect(CartDrop(source: frame, target: .zero, reduceMotion: false) == nil)
    #expect(CartDrop(source: .zero, target: frame, reduceMotion: false) == nil)
    #expect(CartDrop(source: frame, target: frame, reduceMotion: true) == nil)
}
