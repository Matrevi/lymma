import RealityKit
import SwiftUI

enum MochiModel {
    static let poster = "lymma-mochi-front"
    static var url: URL? { Bundle.main.url(forResource: "mochi-r94", withExtension: "usdz") }

    @MainActor static func load(from url: URL?) async throws -> Entity {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let asset = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        let bounds = asset.visualBounds(relativeTo: nil)
        guard bounds.extents.y.isFinite, bounds.extents.y > 0, applyAtlas(to: asset) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // 平移单独放在子层，保留 USDZ 根节点从 Z 向上到 Y 向上的变换。
        let center = Entity()
        center.addChild(asset)
        center.position = -bounds.center
        let pivot = Entity()
        pivot.addChild(center)
        pivot.scale = SIMD3(repeating: 1 / bounds.extents.y)
        return pivot
    }

    // R94 的灯光与表面细节已经烘焙，避免在浅深色窗口中重复打光。
    @MainActor private static func applyAtlas(to node: Entity) -> Bool {
        if var model = node.components[ModelComponent.self],
           let original = model.materials.first as? PhysicallyBasedMaterial,
           let texture = original.baseColor.texture {
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.faceCulling = .none
            material.color = .init(tint: .white, texture: texture)
            model.materials = [material]
            node.components.set(model)
            return true
        }
        return node.children.contains { applyAtlas(to: $0) }
    }
}

enum MochiTurn {
    static func delta(_ motion: CGSize, width: CGFloat) -> Float {
        guard width > 0, abs(motion.width) > abs(motion.height) else { return 0 }
        return Float(motion.width / width) * 2 * .pi
    }
}

struct MochiPortrait: View {
    var body: some View {
        if let poster = UIImage(named: MochiModel.poster) {
            Image(uiImage: poster).resizable().scaledToFit()
        } else {
            Text("墨驰").font(.headline)
        }
    }
}

struct MochiStage<Content: View>: View {
    var fillsWindow = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height, proxy.size.width / 0.75) * (fillsWindow ? 0.985 : 0.94)
            ZStack {
                Ellipse()
                    .fill(Color.black.opacity(0.24))
                    .frame(width: height * 0.45, height: height * 0.036)
                    .blur(radius: height * 0.015)
                    .offset(y: height * 0.465)
                content()
                    .frame(width: height * 0.75, height: height)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

struct MochiViewer: View {
    let isCurrent: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var figure: Entity?
    @State private var angle: Float = 0
    @State private var origin: Float?

    private var visible: Bool { isCurrent && phase == .active }

    private var direction: String {
        guard figure != nil else { return "正面静帧" }
        let yaw = angle.remainder(dividingBy: 2 * .pi)
        if abs(yaw) < .pi / 4 { return "正面" }
        if abs(yaw) > 3 * .pi / 4 { return "背面" }
        return yaw < 0 ? "左侧面" : "右侧面"
    }

    var body: some View {
        GeometryReader { proxy in
            MochiStage(fillsWindow: true) {
                if visible, let figure {
                    RealityView { content in
                        content.camera = .virtual
                        let camera = Entity()
                        var lens = OrthographicCameraComponent()
                        lens.scaleDirection = .vertical
                        // 镜头取半高，归一化的模型最终占首页窗口高度约 93%。
                        lens.scale = 0.53
                        lens.near = 0.01
                        lens.far = 5
                        camera.components.set(lens)
                        camera.position.z = 2
                        content.add(camera)
                        content.add(figure)
                    } placeholder: {
                        MochiPortrait()
                    }
                } else {
                    MochiPortrait()
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { drag in
                let delta = MochiTurn.delta(drag.translation, width: proxy.size.width)
                guard delta != 0 || origin != nil else { return }
                if origin == nil { origin = angle }
                rotate(to: (origin ?? angle) + delta, animated: false)
            }.onEnded { _ in origin = nil })
            .onTapGesture { rotate(to: 0) }
        }
        .task(id: visible) {
            guard visible, figure == nil, let model = try? await MochiModel.load(from: MochiModel.url),
                  !Task.isCancelled else { return }
            figure = model
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("homeMochi")
        .accessibilityLabel("墨驰")
        .accessibilityValue(direction)
        .accessibilityHint(figure == nil ? "" : "左右拖动旋转，轻点回正")
        .accessibilityAdjustableAction { adjustment in
            rotate(to: angle + (adjustment == .increment ? .pi / 2 : -.pi / 2))
        }
        .accessibilityAction(named: "回到正面") { rotate(to: 0) }
    }

    private func rotate(to target: Float, animated: Bool = true) {
        guard let figure else { return }
        angle = target.remainder(dividingBy: 2 * .pi)
        var transform = figure.transform
        transform.rotation = simd_quatf(angle: angle, axis: [0, 1, 0])
        figure.stopAllAnimations()
        if animated && !reduceMotion {
            figure.move(to: transform, relativeTo: nil, duration: 0.24, timingFunction: .easeOut)
        } else {
            figure.transform = transform
        }
    }
}
