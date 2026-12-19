import SwiftUI
import ImageIO

enum LocalPhotoData {
    nonisolated static func thumbnail(_ data: Data, maxPixels: Int = 1200) async -> Data? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let result = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(result, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(encoder, thumbnail, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(encoder) ? result as Data : nil
    }
}

struct PhotoCapture: UIViewControllerRepresentable {
    var preferFront = false
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        if preferFront, UIImagePickerController.isCameraDeviceAvailable(.front) {
            camera.cameraDevice = .front
        }
        camera.showsCameraControls = true
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let capture: PhotoCapture
        init(_ capture: PhotoCapture) { self.capture = capture }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { capture.dismiss() }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { capture.onPhoto(image) }
            capture.dismiss()
        }
    }
}
