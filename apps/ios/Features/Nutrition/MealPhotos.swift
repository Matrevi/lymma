import SwiftUI
import PhotosUI
import ImageIO
import AVFoundation

struct MealPhotos: View {
    @Binding var photos: [MealAttachment]
    @Binding var loading: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var selected: [PhotosPickerItem] = []
    @State private var preview: MealAttachment?
    @State private var takingPhoto = false
    @State private var cameraUnavailable = false
    @State private var failed = false

    private var remaining: Int { MealAttachment.limit - photos.count }
    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.32, extraBounce: 0.08) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(photos) { photo in
                            if let image = UIImage(data: photo.data) {
                                thumbnail(photo, image: image)
                                    .transition(reduceMotion ? .identity : .scale(scale: 0.82).combined(with: .opacity))
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if failed {
                Text("部分照片未能打开，可重新选取。").font(.subheadline).foregroundStyle(Palette.muted)
            }
            if loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            } else if remaining > 0 {
                Divider()
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    PhotosPicker(selection: $selected, maxSelectionCount: remaining, selectionBehavior: .ordered,
                                 matching: .images) {
                        Label("照片", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("selectMealPhotos")
                    if !type.isAccessibilitySize { Divider().frame(height: 18) }
                    Button(action: capture) {
                        Label("拍照", systemImage: "camera")
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("takeMealPhoto")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                .font(.body.weight(.medium))
            }
        }
        .task(id: selected) {
            guard !selected.isEmpty else { return }
            loading = true
            failed = false
            for item in selected.prefix(remaining) {
                let source = try? await item.loadTransferable(type: Data.self)
                guard !Task.isCancelled else { return }
                if let source, let data = await MealImageData.thumbnail(source) {
                    guard !Task.isCancelled else { return }
                    withAnimation(motion) { photos.append(MealAttachment(data: data)) }
                } else { failed = true }
            }
            selected = []
            loading = false
        }
        .fullScreenCover(item: $preview) { photo in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                if let image = UIImage(data: photo.data) {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Button { preview = nil } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                        .frame(width: 44, height: 44).actionSurface(interactive: true)
                }
                .padding().accessibilityLabel("关闭预览").accessibilityIdentifier("closeMealPhoto")
            }
            .preferredColorScheme(.dark)
        }
        .fullScreenCover(isPresented: $takingPhoto) {
            MealCapture { captured in
                let size = captured.size
                guard remaining > 0, max(size.width, size.height) > 0 else { failed = true; return }
                let factor = min(1200 / max(size.width, size.height), 1)
                let frame = CGRect(x: 0, y: 0, width: size.width * factor, height: size.height * factor)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let data = UIGraphicsImageRenderer(size: frame.size, format: format).jpegData(withCompressionQuality: 0.85) {
                    _ in captured.draw(in: frame)
                }
                failed = false
                withAnimation(motion) { photos.append(MealAttachment(data: data)) }
            }
            .ignoresSafeArea()
        }
        .alert("无法使用相机", isPresented: $cameraUnavailable) {
            Button("好", role: .cancel) {}
        } message: { Text("可以从相册选取，或只保存文字。") }
    }

    private func thumbnail(_ photo: MealAttachment, image: UIImage) -> some View {
        Button { preview = photo } label: {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 108, height: 108).clipShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("预览餐食照片").accessibilityIdentifier("previewMealPhoto")
        .padding(.top, 6).padding(.trailing, 6)
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(motion) { photos.removeAll { $0.id == photo.id } }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2).symbolRenderingMode(.palette)
                    .foregroundStyle(Palette.ink, .white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("移除餐食照片").accessibilityIdentifier("removeMealPhoto")
        }
        .disabled(loading)
    }

    private func capture() {
        #if targetEnvironment(simulator)
        cameraUnavailable = true
        #else
        Task {
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                  await AVCaptureDevice.requestAccess(for: .video) else { cameraUnavailable = true; return }
            takingPhoto = true
        }
        #endif
    }
}

private enum MealImageData {
    nonisolated static func thumbnail(_ data: Data) async -> Data? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let result = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(result, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(encoder, thumbnail, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(encoder) ? result as Data : nil
    }
}

private struct MealCapture: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let capture: MealCapture
        init(_ capture: MealCapture) { self.capture = capture }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { capture.dismiss() }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { capture.onPhoto(image) }
            capture.dismiss()
        }
    }
}
