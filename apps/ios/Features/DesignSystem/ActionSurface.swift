import SwiftUI

/// 系统导航栏和表单由系统选材质。这里只承载内容区的操作。
private struct ActionSurface<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let overPhoto: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *), enabled, !reduceTransparency, contrast == .standard {
            // 给照片上的文字控制透光量，避免浅色地面透过深色控制面。
            let color = overPhoto ? Color(uiColor: .systemBackground).opacity(0.38)
                                  : tint?.opacity(scheme == .dark ? 1 : 0.88)
            content.glassEffect(.regular.tint(color).interactive(interactive && !reduceMotion), in: shape)
        } else {
            solid(content)
        }
        #else
        solid(content)
        #endif
    }

    private func solid(_ content: Content) -> some View {
        content
            .background(enabled ? (tint ?? Color(uiColor: .secondarySystemBackground))
                        : Color(uiColor: .tertiarySystemBackground), in: shape)
            .overlay {
                shape.stroke(tint == nil ? Color.secondary : Palette.amber,
                             lineWidth: contrast == .increased ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// 同一面上的多个控件分别响应点击，只有独立操作使用整面形变。
    func actionSurface(in shape: some Shape = Capsule(), tint: Color? = nil,
                       interactive: Bool = false, overPhoto: Bool = false) -> some View {
        modifier(ActionSurface(shape: shape, tint: tint, interactive: interactive, overPhoto: overPhoto))
    }
}

/// 独立的悬浮入口使用原生按压与焦点行为。旧系统沿用相同的标签与目标。
struct FloatingAction: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *), !reduceTransparency, contrast == .standard {
            content.buttonStyle(.glass).controlSize(.large)
        } else {
            solid(content)
        }
        #else
        solid(content)
        #endif
    }

    private func solid(_ content: Content) -> some View {
        content.buttonStyle(.plain)
            .padding(.horizontal, 16).frame(minHeight: 48)
            .background(Palette.group, in: Capsule())
            .overlay { Capsule().stroke(.primary, lineWidth: 1).allowsHitTesting(false) }
    }
}
