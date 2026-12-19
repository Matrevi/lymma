import SwiftUI

enum MochiTurn {
    static func delta(_ motion: CGSize, width: CGFloat) -> Float {
        guard width > 0, abs(motion.width) > abs(motion.height) else { return 0 }
        return Float(motion.width / width) * 2 * .pi
    }
}

struct MochiPortrait: View {
    var body: some View {
        if let poster = UIImage(named: MochiFrame.front.name) {
            Image(uiImage: poster).resizable().scaledToFit()
        } else {
            Text("墨驰").font(.headline)
        }
    }
}

struct MochiStage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height, proxy.size.width / 0.75) * 0.94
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

/// 形象选择只翻阅静帧，独立于小屋的计时、语音和方向。
struct MochiTurntable: View {
    @Binding var yaw: Float
    @State private var origin: Float?

    var body: some View {
        if MochiFrames.bundled.canTurn {
            GeometryReader { proxy in
                let pose = MochiFrame.view(yaw)
                MochiStage { MochiPicture(frame: pose) }
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { drag in
                        guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                        if origin == nil { origin = yaw }
                        yaw = (origin ?? 0) + MochiTurn.delta(drag.translation, width: proxy.size.width)
                    }.onEnded { _ in
                        origin = nil
                        yaw = (yaw / MochiFrame.interval).rounded() * MochiFrame.interval
                    })
                    .onTapGesture { yaw = 0 }
                    .accessibilityRepresentation {
                        Text("墨驰")
                            .accessibilityIdentifier("mochiTurntable")
                            .accessibilityValue(pose.direction)
                            .accessibilityHint("左右调整角度，轻点回到正面")
                            .accessibilityAdjustableAction { direction in
                                yaw += direction == .increment ? MochiFrame.interval : -MochiFrame.interval
                            }
                            .accessibilityAction { yaw = 0 }
                    }
            }
        } else {
            MochiStage { MochiPortrait() }
        }
    }
}
