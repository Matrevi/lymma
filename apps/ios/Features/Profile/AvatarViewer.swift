import Photos
import SwiftUI

struct AvatarViewer: View {
    let camera: () -> Void
    let library: () -> Void
    let reset: () -> Void
    let pickerScheme: ColorScheme
    @Environment(PersonalSpace.self) private var space
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var saved = false
    @State private var failed = false
    @State private var denied = false
    @State private var choosingPreset = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 28)
                        ProfileAvatar(size: max(1, min(proxy.size.width - 48, proxy.size.height * 0.53, 500)))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("当前头像")
                        Spacer(minLength: 32)
                        VStack(spacing: 0) {
                            option("内置头像", symbol: "person.crop.circle") { choosingPreset = true }
                                .accessibilityIdentifier("choosePresetAvatar")
                            Divider()
                            option("从相册选择", symbol: "photo", action: library)
                            Divider()
                            option("拍照", symbol: "camera", action: camera)
                            Divider()
                            option(saved ? "已保存到相册" : "保存头像", symbol: saved ? "checkmark" : "square.and.arrow.down") {
                                Task { await save() }
                            }
                            .disabled(saving || saved)
                            .accessibilityIdentifier("saveAvatar")
                        }
                        .padding(.horizontal, 20)
                        .background(Palette.group, in: .rect(cornerRadius: 24))
                        .frame(maxWidth: 496)
                        .padding(.horizontal, 24).padding(.bottom, 24)
                    }
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("closeAvatar")
                }
                if space.avatar != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("更多", systemImage: "ellipsis") {
                            Button("恢复默认头像", role: .destructive, action: reset)
                        }
                        .accessibilityIdentifier("avatarMore")
                    }
                }
            }
            .tint(.white)
            .sheet(isPresented: $choosingPreset) {
                PresetAvatarPicker(current: space.avatar)
                    .preferredColorScheme(pickerScheme)
            }
            .onChange(of: space.avatar) { saved = false }
            .alert("未能保存头像", isPresented: $failed) {
                Button("好", role: .cancel) {}
            } message: {
                Text(denied ? "请在系统设置中允许 Lymma 向照片添加图片。" : "请检查可用空间后重试。")
            }
        }
    }

    private func option(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: symbol).font(.title3).accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 8).frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @MainActor static func exportImage(_ avatar: UIImage?) -> Data? {
        if let avatar { return avatar.jpegData(compressionQuality: 0.95) }
        let portrait = AvatarPortrait(item: .mochi).frame(width: 720, height: 720)
        return ImageRenderer(content: portrait).uiImage?.jpegData(compressionQuality: 0.95)
    }

    private func save() async {
        guard !saving && !saved else { return }
        saving = true
        defer { saving = false }
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        denied = access != .authorized && access != .limited
        guard !denied, let data = Self.exportImage(space.avatar) else { failed = true; return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            saved = true
            UIAccessibility.post(notification: .announcement, argument: "头像已保存到相册")
            try? await Task.sleep(for: .seconds(2))
            saved = false
        } catch { failed = true }
    }
}
