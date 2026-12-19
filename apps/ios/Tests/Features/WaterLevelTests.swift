import Foundation
import SwiftUI
import Testing
@testable import LymmaPhone

@Test func homeWaterFollowsGravityWithoutTrackingFlatPhones() {
    #expect(CupLevel.direction(x: 0, y: -1) == 0)
    #expect(CupLevel.direction(x: 0.01, y: 0.01) == 0)
    #expect(CupLevel.direction(x: .nan, y: -1) == 0)
    #expect(CupLevel.direction(x: .infinity, y: 0) == 0)
    for degrees in [-170, -90, -45, -5, 5, 45, 90, 170, 180] {
        let tilt = Double(degrees) * .pi / 180
        let angle = CupLevel.direction(x: sin(tilt), y: -cos(tilt))
        #expect(abs(sin(tilt + angle)) < 0.000001)
        #expect(cos(tilt + angle) > 0)
    }
}

@Test func homeWaterDoesNotSpinOrJitterAtTheAngleBoundary() {
    var level = CupLevel()
    level.update(x: 0.001, y: -1)
    #expect(level.angle == 0)
    for _ in 0..<20 { level.update(x: 0.7, y: -0.7) }
    #expect(abs(level.angle + .pi / 4) < 0.01)
    for _ in 0..<20 { level.update(x: 0.03, y: 1) }
    let before = level.angle
    level.update(x: -0.03, y: 1)
    #expect(abs(level.angle - before) < 0.06)
    for _ in 0..<20 { level.update(x: 0, y: 0) }
    #expect(abs(sin(level.angle)) < 0.01)
    #expect(cos(level.angle) > 0)
}

@Test func homeWaterPreservesFillWhenTilted() {
    let size = CGSize(width: 30, height: 31)
    for angle in [0.0, 0.4, -0.72, .pi / 2, 2.2, .pi] {
        for fill in [0.0, 0.05, 0.375, 0.5, 0.91, 1.0] {
            let cutoff = CupLevel.offset(size: size, angle: angle, fraction: fill)
            var count = 0
            // 独立取样像素中心，核对任意方向下水面以下的面积比例。
            for i in 0..<120 {
                for j in 0..<124 {
                    let x = (Double(i) + 0.5) / 4 - 15
                    let y = (Double(j) + 0.5) / 4 - 15.5
                    if y * cos(angle) - x * sin(angle) >= cutoff { count += 1 }
                }
            }
            #expect(abs(Double(count) / (120 * 124) - fill) < 0.005)
        }
    }
}

@Test func homeWaterRequiresAnActiveVisibleGlass() {
    for bits in 0..<32 {
        let enabled = CupLevel.shouldTrack(onHome: bits & 1 != 0, visible: bits & 2 != 0,
                                           active: bits & 4 != 0, reduceMotion: bits & 8 != 0,
                                           hasWater: bits & 16 != 0)
        #expect(enabled == (bits == 23))
    }
}

@Test func tiltedWaterStaysInsideAccessibleBounds() {
    let rect = CGRect(x: 0, y: 0, width: 30, height: 31)
    for angle in [0.0, 0.5, -1.1, 1.8, .pi] {
        let empty = WaterLevel(level: 0, wave: 0.5, angle: angle).path(in: rect)
        #expect(empty.isEmpty)
        for wave in [-0.8, 0, 0.8] {
            let water = WaterLevel(level: 0.375, wave: wave, angle: angle).path(in: rect)
            #expect(!water.isEmpty)
            #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(water.boundingRect))
        }
    }
}
