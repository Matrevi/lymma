import SwiftUI

/// 墨驰是唯一可用的形象。浏览其他头像只改变面板预览。
struct CharacterPreview: Identifiable, Equatable {
    let id: Int
    let name: String
    let imageName: String

    static let mochi = CharacterPreview(id: 0, name: "墨驰", imageName: "lymma-mochi-portrait")
    static let catalog = [mochi] + [
        "青柠", "布丁", "莓桃", "海盐", "云杉", "栗金",
        "轻羽", "芋圆", "霜刃", "赤焰", "抹茶", "蓝莓"
    ].enumerated().map { index, name in
        CharacterPreview(id: index + 1, name: name, imageName: String(format: "avatar-community-%02d", index + 1))
    }
}

struct CharacterPickerButton<Label: View>: View {
    @ViewBuilder let label: () -> Label
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { label() }
            .buttonStyle(.plain)
            .accessibilityValue(CharacterPreview.mochi.name)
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
    @State private var preview = CharacterPreview.mochi
    @State private var previewYaw: Float = 0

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
                if preview != .mochi {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("回到墨驰") { preview = .mochi }
                            .accessibilityIdentifier("returnMochi")
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: preview) { _, _ in session.preferences.haptics }
    }

    private var header: some View {
        let isCurrent = preview == .mochi
        let status = isCurrent ? "正在使用" : "暂不可用"
        return VStack(spacing: 8) {
            ZStack {
                if isCurrent {
                    MochiTurntable(yaw: $previewYaw)
                } else {
                    portrait(preview).padding(8).id(preview.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.93)))
                }
            }
            .frame(height: heightClass == .compact ? 130 : 264)
            .accessibilityHidden(!isCurrent)
            .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: preview)
            HStack(spacing: 10) {
                Text(preview.name).font(.title2.bold())
                Label(status, systemImage: isCurrent ? "checkmark.circle.fill" : "lock.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isCurrent ? Palette.success : Palette.muted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(preview.name)，\(status)")
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("characterPreview")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
    }

    private var portraits: some View {
        let count = size.isAccessibilitySize ? 2 : (size >= .xxLarge ? 3 : 5)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 16) {
            ForEach(CharacterPreview.catalog) { item in
                portraitButton(item)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: 520)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: preview)
    }

    private func portraitButton(_ item: CharacterPreview) -> some View {
        let selected = item == .mochi
        let previewing = !selected && preview == item
        return Button {
            previewYaw = 0
            preview = item
        } label: {
            VStack(spacing: 7) {
                portrait(item)
                    .frame(maxWidth: 80)
                    .overlay {
                        if selected || previewing {
                            Circle().strokeBorder(selected ? Palette.success : Palette.sun, lineWidth: 2.5)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(Palette.homeCanvas)
                                .frame(width: 19, height: 19)
                                .background(Palette.success, in: Circle())
                                .padding(2)
                                .background(Palette.homeCanvas, in: Circle())
                        }
                    }
                    .scaleEffect(previewing && !reduceMotion ? 1.04 : 1)
                Text(item.name)
                    .font(.subheadline.weight(selected || previewing ? .bold : .medium))
                    .foregroundStyle(selected ? Palette.success : Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? "正在使用" : (previewing ? "预览中，暂不可用" : "仅可预览"))
        .accessibilityHint(selected ? "查看当前形象" : "查看角色头像")
        .accessibilityIdentifier("previewCharacter-\(item.id)")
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
