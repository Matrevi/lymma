import SwiftUI
import Testing
@testable import LymmaPhone

@Test func eightMochiDirectionsUseTheirOwnFrames() {
    let angles: [MochiFrame] = [.front, .right45, .right, .right135, .back, .left135, .left, .left45]
    for (index, frame) in angles.enumerated() {
        for turn in -2...2 {
            let yaw = Float(index + turn * 8) * .pi / 4
            #expect(MochiFrame.view(yaw) == frame)
            #expect(MochiFrame.view(yaw + .pi / 9) == frame)
            #expect(MochiFrame.view(yaw - .pi / 9) == frame)
        }
    }
    #expect(MochiFrame.view(.nan) == .front)
    #expect(MochiFrame.view(.infinity) == .front)
    #expect(Set(angles.map(\.name)).count == 8)
}

@Test func mochiReturnsToRestAndNeverWavesWhileTurned() {
    #expect(MochiFrame.pose(yaw: 0, elapsed: nil, reduced: false) == .front)
    #expect(MochiFrame.pose(yaw: 0, elapsed: 0.25, reduced: false) == .lift)
    #expect(MochiFrame.pose(yaw: 0, elapsed: 0.65, reduced: false) == .wave)
    #expect(MochiFrame.pose(yaw: 0, elapsed: 1, reduced: false) == .waveOut)
    #expect(MochiFrame.pose(yaw: 0, elapsed: 3.6, reduced: false) == .lift)
    #expect(MochiFrame.pose(yaw: 0, elapsed: 3.8, reduced: false) == .front)
    #expect(MochiFrame.pose(yaw: 0, elapsed: 1, reduced: true) == .wave)
    #expect(MochiFrame.pose(yaw: -.pi / 4, elapsed: 1, reduced: false) == .left45)
}

@MainActor @Test func mochiPicturesAreCompleteAndContainAlpha() throws {
    for frame in MochiFrame.allCases {
        let image = try #require(UIImage(named: frame.name)?.cgImage, "Missing image \(frame.name)")
        #expect(image.width > 0 && image.height > 0)
        #expect(image.alphaInfo != .none && image.alphaInfo != .noneSkipFirst && image.alphaInfo != .noneSkipLast)
        // 图集裁切时，邻帧的蹄子或胳膊不能混入另一张图的透明边缘。
        let w = image.width, h = image.height
        let alpha = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w, space: nil, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.alphaOnly.rawValue)))
        alpha.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = try #require(alpha.data?.assumingMemoryBound(to: UInt8.self))
        #expect((0..<h).allSatisfy { max(bytes[$0 * w], bytes[$0 * w + w - 1]) < 32 }, "\(frame)")
        #expect((0..<w).allSatisfy { max(bytes[$0], bytes[(h - 1) * w + $0]) < 32 }, "\(frame)")
    }
    for expression in MochiExpression.allCases {
        #expect(UIImage(named: expression.name) != nil)
    }
    for name in ["mochi-r94", "mochi-stage-v1", "mochi-greet-v1"] {
        #expect(Bundle.main.url(forResource: name, withExtension: "usdz") == nil)
    }
}

struct MochiRenderingTests {
    @MainActor @Test func anglesAndFacialRegistration() throws {
        let sheet = Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                MochiPicture(frame: .left45)
                MochiPicture(frame: .front)
                MochiPicture(frame: .right45)
            }
            GridRow {
                MochiPicture(frame: .front, expression: .blink)
                MochiPicture(frame: .wave, expression: .medium)
                MochiPicture(frame: .waveOut, expression: .wide)
            }
        }
        .frame(width: 540, height: 480)
        .background(.background)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 3
        let result = try #require(renderer.uiImage)
        #expect(result.size == CGSize(width: 540, height: 480))
        let png = try #require(result.pngData())
        Attachment.record(png, named: "Lymma-mochi-frames.png")
    }
}

@MainActor @Test func mochiMissingPicturesDisableOnlyAffectedInteractions() throws {
    let rear = UIImage(), front = UIImage()
    let available: [MochiFrame: UIImage] = [.back: rear, .front: front]
    #expect(MochiFrame.esports.picture { available[$0] } === rear)
    #expect(MochiFrame.esports.picture { $0 == .front ? front : nil } === front)
    #expect(MochiFrame.sleep.picture { available[$0] } === front)
    let incomplete = MochiFrames { $0 != .right45 }
    #expect(!incomplete.canTurn && !incomplete.canGreet)
    #expect(throws: CocoaError.self) { _ = try MochiSprite(frames: incomplete) }
    let noWave = MochiFrames { $0 != .wave }
    #expect(noWave.canTurn && !noWave.canGreet)
    let quiet = try MochiSprite(frames: noWave)
    quiet.place(nil)
    quiet.start(yaw: -.pi / 4, reduced: false, voiceOver: false)
    #expect(quiet.frame == .left45)
    quiet.tap()
    #expect(quiet.frame == .front && !quiet.greetingNow)
    quiet.tap()
    #expect(!quiet.greetingNow)
    quiet.hide()
}

@MainActor @Test func mochiSelectsVisibleFrontAndCancelsOnActivityChange() throws {
    let figure = try MochiSprite()
    figure.place(nil)
    figure.start(yaw: .pi / 13, reduced: true, voiceOver: false)
    figure.tap()
    #expect(figure.greetingNow && figure.frame == .wave)
    figure.rotate(to: .pi / 4)
    #expect(figure.greetingNow && figure.frame == .right45)
    figure.tap()
    #expect(figure.greetingNow && figure.frame == .wave)
    figure.place(.game)
    #expect(!figure.greetingNow && figure.frame == .game)
    figure.place(nil)
    #expect(figure.frame == .front)
    figure.hide()
    #expect(!figure.ready && !figure.greetingNow)
}
