import SwiftUI

/// 起手锁定方向。回拖只能收回本页，不能越过原点再翻到另一页。
struct TabSwipe: Equatable {
    let target: PhonePage
    let travel: CGFloat

    static func allows(_ start: CGPoint, in bounds: CGRect, excluding controls: [CGRect]) -> Bool {
        bounds.insetBy(dx: 28, dy: 0).contains(start) && !controls.contains { $0.contains(start) }
    }

    init?(from page: PhonePage, translation: CGPoint, width: CGFloat) {
        let pages = PhonePage.allCases
        guard width > 0, abs(translation.x) > abs(translation.y) * 1.6,
              let index = pages.firstIndex(of: page) else { return nil }
        let step = translation.x < 0 ? 1 : -1
        guard pages.indices.contains(index + step) else { return nil }
        target = pages[index + step]
        travel = -CGFloat(step) * width
    }

    func offset(for translation: CGFloat) -> CGFloat {
        travel * max(0, min(1, translation / travel))
    }

    func commits(translation: CGFloat, velocity: CGFloat) -> Bool {
        let distance = translation * (travel < 0 ? -1 : 1)
        let speed = velocity * (travel < 0 ? -1 : 1)
        guard distance >= 32, speed > -450 else { return false }
        return distance >= abs(travel) * 0.25 || speed >= 680
    }
}

private enum LocalSwipeAreas: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value += nextValue()
    }
}

extension View {
    /// 使用实际布局，字体、滚动、分屏变化后不依赖固定屏幕坐标。
    func reservesHorizontalDrag(when active: Bool = true) -> some View {
        background {
            if active {
                GeometryReader { geometry in
                    Color.clear.preference(key: LocalSwipeAreas.self, value: [geometry.frame(in: .global)])
                }
            }
        }
    }
}

/// 在 UIKit 判定方向时就放弃纵向拖动，保留 SwiftUI 滚动和系统返回。
private struct TabPan: UIGestureRecognizerRepresentable {
    let page: PhonePage
    let enabled: Bool
    let bounds: CGRect
    let controls: [CGRect]
    let move: (TabSwipe, CGFloat) -> Void
    let finish: (Bool) -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var owner: TabPan
        var swipe: TabSwipe?
        private var origin: CGPoint = .zero

        init(_ owner: TabPan) { self.owner = owner }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            origin = touch.location(in: nil)
            return owner.enabled && TabSwipe.allows(origin, in: owner.bounds, excluding: owner.controls)
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, owner.enabled else { return false }
            // 起步时 recognizer 的 translation 可能仍为零，按手指实际落点锁定方向。
            let point = pan.location(in: nil)
            let delta = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
            swipe = TabSwipe(from: owner.page, translation: delta == .zero ? pan.velocity(in: nil) : delta,
                             width: owner.bounds.width)
            return swipe != nil
        }

        // 同一段横移只交给一个接收者。否则按钮会跟着页移动到指尖下，在松手时误触。
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // 小屋的 DragGesture 覆盖整张布景，角色范围已在触摸开始时排除。
            owner.page == .home && !(other.view is UIScrollView)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(self) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.owner = self
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        guard let swipe = context.coordinator.swipe else { return }
        let x = pan.translation(in: nil).x
        switch pan.state {
        case .began, .changed:
            if enabled { move(swipe, swipe.offset(for: x)) }
        case .ended, .cancelled, .failed:
            context.coordinator.swipe = nil
            finish(enabled && pan.state == .ended && swipe.commits(translation: x, velocity: pan.velocity(in: nil).x))
        default: break
        }
    }
}

/// 仅属于当前身份的阅读状态。预览复用同一分区和展开状态，实际导航仍由系统标签持有。
@MainActor @Observable final class TabReading {
    var scope: CommunityScope?
    var joinedOnly = false
    var expanded = false
    @ObservationIgnored var offsets: [PhonePage: CGFloat] = [:]
}

extension EnvironmentValues {
    @Entry var tabPreviewY: CGFloat? = nil
}

struct TabSwipeSurface<Preview: View>: ViewModifier {
    let source: PhonePage
    let available: Bool
    let atRoot: (PhonePage) -> Bool
    let reading: TabReading
    @Binding var selection: PhonePage
    @ViewBuilder let preview: (PhonePage) -> Preview

    @Environment(FrontendSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @State private var bounds: CGRect = .zero
    @State private var controls: [CGRect] = []
    @State private var drag: TabSwipe?
    @State private var offset: CGFloat = 0
    @State private var settling = false

    private var enabled: Bool {
        available && selection == source && atRoot(source) && phase == .active && !voiceOver
    }

    private func canPreview(_ swipe: TabSwipe) -> Bool {
        !reduced && atRoot(swipe.target)
    }

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(drag == nil)
            .onPreferenceChange(LocalSwipeAreas.self) { controls = $0 }
            .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.visibleRect.minY) } action: { _, y in
                if enabled { reading.offsets[source] = y }
            }
            .offset(x: offset)
            .overlay {
                if let drag, canPreview(drag) {
                    // 只在拖动期间绘制相邻页。沿用小屋静帧，避免启动第二份时钟、音频或传感器。
                    let y = reading.offsets[drag.target] ?? 0
                    preview(drag.target)
                        .environment(\.scenePhase, .inactive)
                        .environment(\.tabPreviewY, y)
                        .scrollPosition(.constant(ScrollPosition(y: y)))
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                        .offset(x: offset - drag.travel)
                        .transition(.identity)
                }
            }
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                if bounds.size != frame.size { reset() }
                bounds = frame
            }
            .gesture(TabPan(page: source, enabled: enabled && !settling, bounds: bounds, controls: controls,
                            move: move, finish: finish))
            .onChange(of: enabled) { if !enabled { reset() } }
            .onChange(of: reduced) { reset() }
            .onDisappear { reset() }
    }

    private func move(_ swipe: TabSwipe, _ distance: CGFloat) {
        if drag == nil { drag = swipe }
        if canPreview(swipe) { offset = distance }
    }

    private func finish(_ commit: Bool) {
        guard let drag, !settling else { return }
        settling = true
        let animate = canPreview(drag)
        withAnimation(animate ? .snappy(duration: 0.24) : nil, completionCriteria: .logicallyComplete) {
            offset = commit && animate ? drag.travel : 0
        } completion: {
            guard settling, self.drag == drag else { return }
            reset()
            guard enabled, commit else { return }
            selection = drag.target
            if session.preferences.haptics { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    private func reset() {
        settling = false
        drag = nil
        offset = 0
    }
}
