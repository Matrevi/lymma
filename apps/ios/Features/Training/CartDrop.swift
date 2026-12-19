import SwiftUI

/// 记录本次点击的位置。滚动列表里的其他行不需要持续上报坐标。
struct CartDrop: Identifiable {
    let id = UUID()
    let start: CGPoint
    let end: CGPoint

    init?(source: CGRect, target: CGRect, reduceMotion: Bool) {
        guard !reduceMotion, !source.isEmpty, !target.isEmpty else { return nil }
        start = CGPoint(x: source.midX, y: source.midY)
        end = CGPoint(x: target.midX, y: target.midY)
    }

    func position(at fraction: CGFloat) -> CGPoint {
        let t = min(1, max(0, fraction))
        let height = min(58, hypot(end.x - start.x, end.y - start.y) * 0.25)
        return CGPoint(x: start.x + t * (end.x - start.x),
                       y: start.y + t * (end.y - start.y) - 4 * height * t * (1 - t))
    }
}

struct CartDropOverlay: View {
    let drop: CartDrop
    let landed: (UUID) -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            CartToken(drop: drop, origin: proxy.frame(in: .global).origin, progress: progress)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeIn(duration: 0.43)) {
                progress = 1
            } completion: {
                landed(drop.id)
            }
        }
    }
}

private struct CartToken: View, Animatable {
    let drop: CartDrop
    let origin: CGPoint
    nonisolated var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let point = drop.position(at: progress)
        Image(systemName: "plus")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Palette.ink)
            .frame(width: 22, height: 22)
            .background(Palette.sun.gradient, in: Circle())
            .overlay(Circle().stroke(Palette.amber.opacity(0.5), lineWidth: 1))
            .scaleEffect(1 - 0.6 * progress * progress)
            .opacity(min(1, 7 * (1 - progress)))
            .position(x: point.x - origin.x, y: point.y - origin.y)
    }
}
