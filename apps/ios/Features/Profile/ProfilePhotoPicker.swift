import AVFoundation
import PhotosUI
import SwiftUI

private struct ProfilePhotoDraft: Identifiable {
    let kind: ProfileImageKind
    let image: UIImage
    var id: ProfileImageKind { kind }
}

struct ProfilePhotoButton<Label: View>: View {
    let kind: ProfileImageKind
    @ViewBuilder let label: () -> Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var sourceScheme
    @Namespace private var transition
    @State private var showing = false

    var body: some View {
        if kind == .avatar {
            Button { showing = true } label: { label() }
                .matchedTransitionSource(id: kind, in: transition)
                .fullScreenCover(isPresented: $showing) {
                    let viewer = ProfilePhotoActions(kind: kind, label: label, sourceScheme: sourceScheme)
                        .presentationBackground(.black)
                        .preferredColorScheme(.dark)
                    if reduceMotion {
                        viewer
                    } else {
                        viewer.navigationTransition(.zoom(sourceID: kind, in: transition))
                    }
                }
        } else {
            ProfilePhotoActions(kind: kind, label: label, sourceScheme: sourceScheme)
        }
    }
}

private struct ProfilePhotoActions<Label: View>: View {
    let kind: ProfileImageKind
    let label: () -> Label
    let sourceScheme: ColorScheme
    @Environment(PersonalSpace.self) private var space
    @State private var choosing = false
    @State private var showLibrary = false
    @State private var item: PhotosPickerItem?
    @State private var capturing = false
    @State private var shot: UIImage?
    @State private var cameraUnavailable = false
    @State private var loading = false
    @State private var draft: ProfilePhotoDraft?
    @State private var failed = false

    @ViewBuilder private var controls: some View {
        if kind == .avatar {
            AvatarViewer(camera: openCamera, library: { showLibrary = true }, reset: restore,
                         pickerScheme: sourceScheme)
        } else {
            Button { choosing = true } label: { label() }
                .confirmationDialog("更改封面", isPresented: $choosing, titleVisibility: .visible) {
                    Button("从相册选择", systemImage: "photo") { showLibrary = true }
                    if space.cover != nil {
                        Button("恢复默认封面", role: .destructive, action: restore)
                    }
                    Button("取消", role: .cancel) {}
                }
        }
    }

    private func restore() {
        do { try space.replace(kind, with: nil) } catch { failed = true }
    }

    var body: some View {
        controls
            .disabled(loading)
            .overlay { if loading { ProgressView().accessibilityLabel("正在读取照片") } }
            .photosPicker(isPresented: $showLibrary, selection: $item, matching: .images)
            .task(id: item) {
                guard let picked = item else { return }
                loading = true
                defer {
                    loading = false
                    if item == picked { item = nil }
                }
                guard let data = try? await picked.loadTransferable(type: Data.self),
                      let thumbnail = await LocalPhotoData.thumbnail(data, maxPixels: 2160),
                      let image = UIImage(data: thumbnail) else {
                    if !Task.isCancelled { failed = true }
                    return
                }
                guard !Task.isCancelled else { return }
                draft = ProfilePhotoDraft(kind: kind, image: image)
            }
            .fullScreenCover(isPresented: $capturing, onDismiss: {
                if let shot { draft = ProfilePhotoDraft(kind: .avatar, image: shot) }
                shot = nil
            }) {
                PhotoCapture(preferFront: true) { shot = $0 }.ignoresSafeArea()
            }
            .fullScreenCover(item: $draft) { photo in
                ProfilePhotoEditor(photo: photo)
                    .presentationBackground(Color(uiColor: .systemBackground))
            }
            .alert("无法使用相机", isPresented: $cameraUnavailable) {
                Button("从相册选择") { showLibrary = true }
                Button("取消", role: .cancel) {}
            } message: {
                Text("请检查相机权限，或从相册选择头像。")
            }
            .alert("无法更新图片", isPresented: $failed) {
                Button("好", role: .cancel) {}
            } message: {
                Text("原图已保留，请稍后重试。")
            }
    }

    private func openCamera() {
        #if targetEnvironment(simulator)
        cameraUnavailable = true
        #else
        Task {
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                  await AVCaptureDevice.requestAccess(for: .video) else { cameraUnavailable = true; return }
            capturing = true
        }
        #endif
    }
}

private struct ProfilePhotoEditor: View {
    let photo: ProfilePhotoDraft
    @Environment(\.colorScheme) private var scheme
    @Environment(PersonalSpace.self) private var space
    @Environment(\.dismiss) private var dismiss
    @State private var crop: ProfileCrop
    @State private var failed = false
    @GestureState private var drag: CGSize = .zero
    @GestureState private var magnification: CGFloat = 1

    init(photo: ProfilePhotoDraft) {
        self.photo = photo
        _crop = State(initialValue: ProfileCrop(kind: photo.kind, size: photo.image.size))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                GeometryReader { proxy in
                    let width = min(proxy.size.width, proxy.size.height * photo.kind.aspect)
                    let height = width / photo.kind.aspect
                    let source = zoomed(magnification).panned(by: drag, viewportWidth: width).rect
                    let scale = width / source.width
                    Image(uiImage: photo.image).resizable()
                        .frame(width: crop.size.width * scale, height: crop.size.height * scale)
                        .offset(x: -source.minX * scale, y: -source.minY * scale)
                        .frame(width: width, height: height, alignment: .topLeading)
                        .clipShape(RoundedRectangle(cornerRadius: photo.kind == .avatar ? width / 2 : 0))
                        .contentShape(Rectangle())
                        .gesture(DragGesture(coordinateSpace: .global)
                            .updating($drag) { value, delta, _ in delta = value.translation }
                            .onEnded { crop = crop.panned(by: $0.translation, viewportWidth: width) })
                        .simultaneousGesture(MagnifyGesture()
                            .updating($magnification) { value, factor, _ in factor = value.magnification }
                            .onEnded { crop = zoomed($0.magnification) })
                        .accessibilityLabel("调整取景")
                        .accessibilityAction(named: "向左移动") { move(-1, 0, width) }
                        .accessibilityAction(named: "向右移动") { move(1, 0, width) }
                        .accessibilityAction(named: "向上移动") { move(0, -1, width) }
                        .accessibilityAction(named: "向下移动") { move(0, 1, width) }
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                }
                .frame(maxWidth: 560)
                Slider(value: $crop.zoom, in: 1...4) {
                    Text("缩放")
                } minimumValueLabel: {
                    Image(systemName: "minus.magnifyingglass")
                } maximumValueLabel: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .frame(maxWidth: 460)
                Button("重置取景") { crop = ProfileCrop(kind: photo.kind, size: photo.image.size) }
                    .frame(minHeight: 44)
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .navigationTitle("调整\(photo.kind.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("cancelCrop")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") {
                        do {
                            try space.replace(photo.kind, with: crop.jpeg(from: photo.image))
                            dismiss()
                        } catch { failed = true }
                    }
                    .accessibilityIdentifier("applyCrop")
                }
            }
            .alert("无法保存图片", isPresented: $failed) {
                Button("好", role: .cancel) {}
            } message: { Text("请检查可用空间后重试。") }
        }
        .tint(scheme == .dark ? Palette.sun : Palette.amber)
    }

    private func zoomed(_ factor: CGFloat) -> ProfileCrop {
        var result = crop
        result.zoom = min(4, max(1, crop.zoom * factor))
        return result
    }

    private func move(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
        crop = crop.panned(by: CGSize(width: 24 * x, height: 24 * y), viewportWidth: width)
    }
}
