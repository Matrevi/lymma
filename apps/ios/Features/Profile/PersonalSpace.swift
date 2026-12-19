import SwiftUI

enum ProfileImageKind: String, Identifiable {
    case avatar, cover
    var id: String { rawValue }
    var aspect: CGFloat { self == .avatar ? 1 : 1.5 }
    var name: String { self == .avatar ? "头像" : "封面" }
}

/// 个人资料与训练日记、社区帖子分开。没有传入目录时只在当前会话中使用。
@MainActor @Observable
final class PersonalSpace {
    static let signatureLimit = 60
    private let directory: URL?
    private(set) var signature = "清晨跑步，周末去山里。"
    private(set) var avatar: UIImage?
    private(set) var cover: UIImage?

    init(directory: URL? = nil) {
        self.directory = directory
        guard let directory else { return }
        if let text = try? String(contentsOf: directory.appending(path: "signature.txt"), encoding: .utf8) {
            signature = String(text.prefix(Self.signatureLimit))
        }
        avatar = UIImage(contentsOfFile: directory.appending(path: "avatar.jpg").path)
        cover = UIImage(contentsOfFile: directory.appending(path: "cover.jpg").path)
    }

    func setSignature(_ text: String) throws {
        let value = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.signatureLimit))
        try store(Data(value.utf8), name: "signature.txt")
        signature = value
    }

    func replace(_ kind: ProfileImageKind, with data: Data?) throws {
        let image = data.flatMap { UIImage(data: $0) }
        guard data == nil || image != nil else { throw CocoaError(.fileReadCorruptFile) }
        try store(data, name: kind.rawValue + ".jpg")
        switch kind {
        case .avatar: avatar = image
        case .cover: cover = image
        }
    }

    private func store(_ data: Data?, name: String) throws {
        guard var directory else { return }
        let url = directory.appending(path: name)
        guard let data else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

/// 预览与导出共用图像坐标。偏移按可移动距离归一化，旋转屏幕后也不会露底。
struct ProfileCrop {
    let kind: ProfileImageKind
    let size: CGSize
    var zoom: CGFloat = 1
    var offset: CGSize = .zero

    var rect: CGRect {
        let width = min(size.width, size.height * kind.aspect) / zoom
        let height = width / kind.aspect
        return CGRect(x: (size.width - width) * (1 - offset.width) / 2,
                      y: (size.height - height) * (1 - offset.height) / 2,
                      width: width, height: height)
    }

    func panned(by delta: CGSize, viewportWidth: CGFloat) -> Self {
        guard viewportWidth > 0 else { return self }
        let source = rect
        let scale = source.width / viewportWidth
        func moved(_ current: CGFloat, _ delta: CGFloat, room: CGFloat) -> CGFloat {
            guard room > 0 else { return 0 }
            return min(1, max(-1, current + delta * scale * 2 / room))
        }
        var result = self
        result.offset.width = moved(offset.width, delta.width, room: size.width - source.width)
        result.offset.height = moved(offset.height, delta.height, room: size.height - source.height)
        return result
    }

    @MainActor func jpeg(from image: UIImage) -> Data {
        let source = rect
        let scale = min(1, (kind == .avatar ? 720 : 1440) / source.width)
        let bounds = CGSize(width: source.width * scale, height: source.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: bounds, format: format).jpegData(withCompressionQuality: 0.88) { _ in
            image.draw(in: CGRect(x: -source.minX * scale, y: -source.minY * scale,
                                  width: size.width * scale, height: size.height * scale))
        }
    }
}
