import SwiftUI

/// 这些图像只有二维头像。预览不持有或修改用户正在使用的三维形象。
struct CharacterPreview: Identifiable, Equatable {
    let id: Int
    let name: String
    var imageName: String { String(format: "avatar-community-%02d", id) }

    static let catalog = ["青柠", "布丁", "莓桃", "海盐", "云杉", "栗金",
                          "轻羽", "芋圆", "霜刃", "赤焰", "抹茶", "蓝莓"]
        .enumerated().map { CharacterPreview(id: $0.offset + 1, name: $0.element) }
}

struct CharacterPickerButton<Label: View>: View {
    @ViewBuilder let label: () -> Label
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { label() }
            .buttonStyle(.plain)
            .accessibilityValue("墨驰")
            .accessibilityHint("选择形象")
            .sheet(isPresented: $showing) { CharacterPicker() }
    }
}

private struct CharacterPicker: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var preview: CharacterPreview?

    var body: some View {
        NavigationStack {
            Group {
                if size.isAccessibilitySize {
                    ScrollView {
                        VStack(spacing: 18) {
                            header
                            Divider()
                            portraits
                        }
                    }
                } else if heightClass == .compact {
                    HStack(spacing: 16) {
                        header.frame(maxWidth: 210)
                        Divider()
                        ScrollView { portraits }
                    }
                } else {
                    VStack(spacing: 12) {
                        header
                        Divider()
                        ScrollView { portraits }.scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
            .padding(.horizontal, 20)
            .background(Palette.homeCanvas.ignoresSafeArea())
            .navigationTitle("选择形象")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("closeCharacters")
                }
                if preview != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("回到墨驰") { preview = nil }
                            .accessibilityIdentifier("returnMochi")
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: preview) { _, _ in session.preferences.haptics }
    }

    private var header: some View {
        let name = preview?.name ?? "墨驰"
        let status = preview == nil ? "正在使用" : "暂不可用"
        return VStack(spacing: 8) {
            ZStack {
                if let preview {
                    portrait(preview).padding(8).id(preview.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.93)))
                } else {
                    MochiStage { MochiPortrait() }
                }
            }
            .frame(height: heightClass == .compact ? 130 : 172)
            .accessibilityHidden(true)
            .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: preview)
            HStack(spacing: 10) {
                Text(name).font(.title2.bold())
                Label(status, systemImage: preview == nil ? "checkmark.circle.fill" : "lock.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.muted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name)，\(status)")
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("characterPreview")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
    }

    private var portraits: some View {
        let count = size.isAccessibilitySize ? 2 : (size >= .xxLarge ? 3 : 4)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 16) {
            ForEach(CharacterPreview.catalog) { item in
                Button {
                    preview = item
                } label: {
                    VStack(spacing: 7) {
                        portrait(item)
                            .frame(maxWidth: 80)
                            .overlay {
                                Circle().strokeBorder(Palette.sun, lineWidth: preview == item ? 3 : 0)
                                    .opacity(preview == item ? 1 : 0)
                            }
                            .scaleEffect(preview == item && !reduceMotion ? 1.04 : 1)
                        Text(item.name).font(.subheadline.weight(preview == item ? .bold : .medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
                .accessibilityValue(preview == item ? "预览中，暂不可用" : "仅可预览")
                .accessibilityHint("查看角色头像")
                .accessibilityIdentifier("previewCharacter-\(item.id)")
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: 520)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: preview)
    }

    private func portrait(_ item: CharacterPreview) -> some View {
        Circle().fill(.white)
            .overlay {
                if let photo = UIImage(named: item.imageName) {
                    Image(uiImage: photo).resizable().scaledToFit().scaleEffect(0.84)
                } else {
                    Image(systemName: "person.fill").foregroundStyle(Palette.ink)
                }
            }
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(Color.black.opacity(0.08)) }
            .aspectRatio(1, contentMode: .fit)
    }
}
