import RealityKit
import Testing
import UIKit
@testable import LymmaPhone

@MainActor @Test func mochiLoadsTheMobileModelAndMatchingPoster() async throws {
    let url = try #require(MochiModel.url)
    let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    #expect(bytes > 0 && bytes < 15_000_000)
    let front = try #require(UIImage(named: MochiModel.poster)?.cgImage)
    #expect(front.width * 4 == front.height * 3)
    let root = try await MochiModel.load(from: url)
    let bounds = root.visualBounds(relativeTo: nil)
    #expect(abs(bounds.extents.y - 1) < 0.01)
    #expect(abs(bounds.center.y) < 0.01)
    #expect(bounds.extents.x < bounds.extents.y)
    #expect(bounds.extents.z > 0.2)
    await #expect(throws: (any Error).self) {
        _ = try await MochiModel.load(from: nil)
    }
}

@Test func mochiIgnoresVerticalDragsAndTurnsOnceAcrossItsWindow() {
    #expect(MochiTurn.delta(CGSize(width: 30, height: 80), width: 300) == 0)
    #expect(MochiTurn.delta(CGSize(width: 150, height: 1), width: 300) == .pi)
    #expect(MochiTurn.delta(CGSize(width: -75, height: 4), width: 300) == -.pi / 2)
    #expect(MochiTurn.delta(CGSize(width: 45, height: 0), width: 0) == 0)
}
