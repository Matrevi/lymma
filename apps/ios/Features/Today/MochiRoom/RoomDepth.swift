import SwiftUI
import ImageIO

/// 正交相机下，每个家具像素存储它在地面的投影深度 (y - 0.5) × 510。
/// 原始灰度同时决定可见范围和点击穿透，避免深色材质被误作远景。
@MainActor final class RoomDepth {
    static let shared = RoomDepth()
    private let map: CGImage
    private let samples: CFData
    private var lastMask: (threshold: CGFloat, image: CGImage)?

    private init?() {
        guard let url = Bundle.main.url(forResource: "lymma-mochi-room-depth", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerPixel == 8, image.colorSpace?.model == .monochrome,
              let data = image.dataProvider?.data,
              CFDataGetLength(data) >= image.bytesPerRow * image.height else { return nil }
        map = image
        samples = data
    }

    private func firstOccluder(at depth: CGFloat) -> CGFloat {
        // 深度图有 8 位精度。给接触点留一个灰阶的余量。
        min(255, max(1, floor((depth - 0.5) * 510) + 2))
    }

    func occludes(_ point: CGPoint, at depth: CGFloat) -> Bool {
        let x = Int(((point.x + 0.15) / 1.3 * CGFloat(map.width)).rounded(.down))
        let y = Int(((point.y + 0.15) / 1.3 * CGFloat(map.height)).rounded(.down))
        guard (0..<map.width).contains(x), (0..<map.height).contains(y),
              let bytes = CFDataGetBytePtr(samples) else { return false }
        return CGFloat(bytes[y * map.bytesPerRow + x]) >= firstOccluder(at: depth)
    }

    func visibility(at depth: CGFloat) -> CGImage? {
        let threshold = firstOccluder(at: depth)
        if let lastMask, lastMask.threshold == threshold { return lastMask.image }
        guard let image = map.copy(maskingColorComponents: [threshold, 255]) else { return nil }
        lastMask = (threshold, image)
        return image
    }
}
