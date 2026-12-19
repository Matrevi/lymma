import SwiftUI

// MARK: - 居中并贴合屏幕高度

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// 把内容放在可用区域的**正中间**；内容比可用高度高时整体等比缩小到刚好放得下，保证底部的按钮不会被屏幕边缘或页面小圆点挤掉。
/// 缩到 `minScale` 还放不下时（例如系统字号调得很大）改为可滚动，不再继续缩小。
///
/// `top`、`bottom` 是**相对整个屏幕**要让出的高度：顶部是右上角的系统时间，底部是页面小圆点与圆角屏幕。
struct FitCenter<Content: View>: View {
    var top: CGFloat = 38
    var bottom: CGFloat = 26
    var minScale: CGFloat = 0.72
    @ViewBuilder var content: Content
    @State private var contentHeight: CGFloat = 0

    /// 缩放判断：内容放得下就不缩（1）；放不下就等比缩小到刚好；缩到 `minScale` 还放不下则改为滚动。
    static func plan(contentHeight: CGFloat, available: CGFloat, minScale: CGFloat) -> (scale: CGFloat, scrolls: Bool) {
        guard contentHeight > 0, available > 0 else { return (1, false) }
        let scale = min(1, available / contentHeight)
        return (scale, scale < minScale)
    }

    var body: some View {
        GeometryReader { geo in
            let available = max(1, geo.size.height - top - bottom)
            let plan = Self.plan(contentHeight: contentHeight, available: available, minScale: minScale)
            let scale = plan.scale
            Group {
                if !plan.scrolls {
                    measured
                        .scaleEffect(scale, anchor: .center)
                        // 缩放比例随内容高度变化时直接到位，不做动画（否则倒计时刷新、按钮出现消失时会忽大忽小）
                        .transaction(value: scale) { $0.animation = nil }
                        .frame(width: geo.size.width, height: available, alignment: .center)
                        .padding(.top, top)
                        .padding(.bottom, bottom)
                } else {
                    ScrollView { measured.padding(.top, top).padding(.bottom, bottom) }
                        .scrollBounceBehavior(.basedOnSize)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        // 忽略所有安全区、按整个屏幕来算：开始页（导航栏里）和训练页（分页里）的安全区大小不同，
        // 统一按整屏计算，再用 top / bottom 给系统时间和页面小圆点留位置，几何才一致、可预期
        .ignoresSafeArea()
    }

    private var measured: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
            .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
    }
}
