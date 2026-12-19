import SwiftUI

/// 复用已打包的角色小图。头像只是一张图片，不改变 3D 形象的可用性。
enum PresetAvatar {
    static let choices = CharacterPreview.catalog

    static func imageName(_ item: CharacterPreview) -> String {
        item == .mochi ? "avatar-mochi" : item.imageName
    }

    @MainActor static func apply(_ item: CharacterPreview, to space: PersonalSpace) throws {
        if item == .mochi {
            try space.replace(.avatar, with: nil)
            return
        }
        guard let data = image(item)?.pngData() else { throw CocoaError(.fileReadCorruptFile) }
        try space.replace(.avatar, with: data)
    }

    @MainActor private static func image(_ item: CharacterPreview) -> UIImage? {
        guard let source = UIImage(named: imageName(item)) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bounds = CGRect(x: 0, y: 0, width: 256, height: 256)
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            source.draw(in: bounds.insetBy(dx: 20, dy: 20))
        }
    }

    /// 照片裁剪为 720 像素。只在打开选择器时比对 256 像素的内置头像，避免额外写入一份偏好。
    @MainActor static func current(_ avatar: UIImage?) -> CharacterPreview? {
        guard let avatar else { return .mochi }
        guard avatar.size == CGSize(width: 256, height: 256),
              let data = avatar.pngData() else { return nil }
        return choices.dropFirst().first { image($0)?.pngData() == data }
    }
}

struct AvatarPortrait: View {
    let item: CharacterPreview

    var body: some View {
        Color.white.aspectRatio(1, contentMode: .fit)
            .overlay { Image(PresetAvatar.imageName(item)).resizable().scaledToFit().scaleEffect(0.84) }
            .accessibilityHidden(true)
    }
}

struct PresetAvatarPicker: View {
    @Environment(PersonalSpace.self) private var space
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var colors
    @State private var selected: CharacterPreview?
    @State private var failed = false
    @Namespace private var highlight

    init(current: UIImage?) {
        _selected = State(initialValue: PresetAvatar.current(current))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Group {
                        if let selected { portrait(selected).id(selected.id) }
                        else { ProfileAvatar(size: 220) }
                    }
                    .frame(width: 220, height: 220)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
                    Text(selected?.name ?? "当前头像").font(.title.bold())
                        .accessibilityIdentifier("avatarPreviewName")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 44), spacing: 10),
                                             count: size.isAccessibilitySize ? 3 : 5), spacing: 16) {
                        ForEach(PresetAvatar.choices) { item in
                            choice(item)
                        }
                    }
                    .padding(.top, 8)
                }
                .frame(maxWidth: 460).padding(22).frame(maxWidth: .infinity)
            }
            .background(Palette.homeCanvas.ignoresSafeArea())
            .navigationTitle("内置头像").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("cancelAvatarPreset")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: apply)
                        .disabled(selected == nil).accessibilityIdentifier("applyAvatarPreset")
                }
            }
            .tint(colors == .dark ? Palette.sun : Palette.amber)
            .alert("未能更换头像", isPresented: $failed) { Button("好", role: .cancel) {} }
            message: { Text("原头像已保留，请稍后重试。") }
        }
    }

    private func portrait(_ item: CharacterPreview) -> some View {
        AvatarPortrait(item: item).clipShape(Circle())
    }

    private func choice(_ item: CharacterPreview) -> some View {
        let active = selected == item
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3, extraBounce: 0.09)) {
                selected = item
            }
        } label: {
            portrait(item)
                .overlay(alignment: .bottomTrailing) {
                    if active {
                        Circle().stroke(Palette.honey, lineWidth: 2)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Palette.ink).frame(width: 23, height: 23)
                                    .background(Palette.sun, in: Circle())
                            }
                            .matchedGeometryEffect(id: "selected", in: highlight)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("presetAvatar.\(item.id)")
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(active ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: active) { _, now in now && session.preferences.haptics }
    }

    private func apply() {
        guard let selected else { return }
        do {
            try PresetAvatar.apply(selected, to: space)
            dismiss()
        } catch { failed = true }
    }
}
