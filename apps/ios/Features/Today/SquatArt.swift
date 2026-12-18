import SwiftUI

/// 以 184 × 156 的坐标绘制侧身深蹲，装饰图不承载操作或次数。
struct SquatArt: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 184, y: size.height / 156)
            let ink = Color(red: 0.13, green: 0.12, blue: 0.11)
            let skin = Color(red: 0.82, green: 0.41, blue: 0.22)
            let light = Color(red: 1, green: 0.68, blue: 0.42)
            func disc(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
            }
            func line(_ a: CGPoint, _ b: CGPoint, _ width: Double, _ color: Color) {
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            func shape(_ points: [CGPoint], _ color: Color) {
                var shape = Path()
                shape.addLines(points)
                shape.closeSubpath()
                context.fill(shape, with: .color(color))
            }
            disc(21, 9, 134, 134, Palette.sun)
            disc(30, 136, 140, 10, ink.opacity(0.15))
            line(.init(x: 112, y: 55), .init(x: 162, y: 50), 10, skin)
            line(.init(x: 70, y: 87), .init(x: 128, y: 81), 23, ink.opacity(0.76))
            line(.init(x: 128, y: 81), .init(x: 107, y: 132), 15, skin)
            line(.init(x: 106, y: 136), .init(x: 129, y: 136), 9, ink)
            line(.init(x: 63, y: 90), .init(x: 108, y: 86), 26, ink)
            line(.init(x: 111, y: 86), .init(x: 91, y: 133), 15, light)
            line(.init(x: 97, y: 86), .init(x: 108, y: 85), 25, ink)
            line(.init(x: 96, y: 120), .init(x: 91, y: 133), 15, .white)
            line(.init(x: 88, y: 136), .init(x: 108, y: 138), 10, ink)
            line(.init(x: 88, y: 141), .init(x: 114, y: 141), 3, .white)
            line(.init(x: 96, y: 51), .init(x: 108, y: 35), 15, skin)
            disc(100, 12, 27, 32, light)
            disc(94, 7, 31, 20, ink)
            disc(92, 14, 16, 20, ink)
            disc(87, 6, 15, 14, ink)
            disc(108, 25, 6, 7, light)
            disc(120, 27, 2.5, 3, ink)
            shape([.init(x: 49, y: 83), .init(x: 80, y: 44), .init(x: 97, y: 41),
                   .init(x: 111, y: 57), .init(x: 83, y: 92)], .white)
            line(.init(x: 93, y: 52), .init(x: 134, y: 56), 14, light)
            line(.init(x: 131, y: 56), .init(x: 171, y: 51), 10, light)
            line(.init(x: 88, y: 51), .init(x: 100, y: 53), 22, .white)
            line(.init(x: 148, y: 51), .init(x: 149, y: 57), 6, ink)
            line(.init(x: 35, y: 42), .init(x: 45, y: 50), 3, ink)
            line(.init(x: 30, y: 55), .init(x: 42, y: 59), 3, ink)
        }
        .aspectRatio(184 / 156, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
