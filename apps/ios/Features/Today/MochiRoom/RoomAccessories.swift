import SwiftUI

/// 绳柄中心和端点以两张角色图的原始像素测量。绳索在轮换前后景时与手柄连续相接。
struct SkippingRope: View {
    let cycle: RopeCycle

    var body: some View {
        Canvas { context, size in
            let h = size.width / 0.825
            let inset = size.width * (cycle.airborne ? 0.078 : 0.063)
            let y = (size.height - h) / 2 + h * (cycle.airborne ? 0.635 : 0.645)
            let middle = y + h * cycle.arc
            let sweep = abs(cycle.arc) * 0.12 * h
            var path = Path()
            path.move(to: CGPoint(x: inset, y: y))
            path.addCurve(to: CGPoint(x: size.width / 2, y: middle),
                          control1: CGPoint(x: inset - sweep, y: y + h * cycle.arc * 0.35),
                          control2: CGPoint(x: inset * 0.32, y: middle))
            path.addCurve(to: CGPoint(x: size.width - inset, y: y),
                          control1: CGPoint(x: size.width - inset * 0.32, y: middle),
                          control2: CGPoint(x: size.width - inset + sweep, y: y + h * cycle.arc * 0.35))
            context.stroke(path, with: .color(.brown.opacity(0.7)), lineWidth: max(2.6, h * 0.017))
            context.stroke(path, with: .color(Color(red: 1, green: 0.73, blue: 0.12)),
                           lineWidth: max(1.6, h * 0.011))
        }
        // 为过顶和过脚留出画布边缘，避免绳弧被裁断。
        .padding(.vertical, -32)
    }
}
