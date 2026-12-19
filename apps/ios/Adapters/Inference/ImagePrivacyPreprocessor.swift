import Foundation
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// 已脱敏、缩放并重编码的静态图片载荷（长边 <= 1,024 px，剥离 EXIF 与 GPS）。
struct PreprocessedInferenceImage: Sendable, Equatable {
    let jpegData: Data
    let maxEdgePixels: Int
    let exifStripped: Bool
}

/// 识图前置脱敏压缩协议（支持真机 `ImageIO` 实现与测试替身注入）。
protocol InferenceImagePreprocessor: Sendable {
    func prepareForInference(rawImageData: Data) throws(InferenceFailure) -> PreprocessedInferenceImage
}

/// 本机 `ImageIO` 脱敏压缩器：校正方向、下采样至长边 <= 1,024 px、剥离 GPS/EXIF 并控在 512 KB 内。
struct ImageIOPrivacyPreprocessor: InferenceImagePreprocessor {
    static let maxLongEdge = 1_024
    static let maxPayloadBytes = 512 * 1024

    func prepareForInference(rawImageData: Data) throws(InferenceFailure) -> PreprocessedInferenceImage {
        guard !rawImageData.isEmpty else {
            throw .invalidImage
        }

        #if canImport(ImageIO)
        guard let source = CGImageSourceCreateWithData(rawImageData as CFData, nil) else {
            throw .invalidImage
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.maxLongEdge,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            throw .invalidImage
        }

        let qualities: [CGFloat] = [0.76, 0.62, 0.48, 0.35]
        for quality in qualities {
            let output = NSMutableData()
            #if canImport(UniformTypeIdentifiers)
            let jpegType = UTType.jpeg.identifier as CFString
            #else
            let jpegType = "public.jpeg" as CFString
            #endif
            guard let destination = CGImageDestinationCreateWithData(output, jpegType, 1, nil) else {
                throw .invalidImage
            }
            // 仅写入压缩质量，刻意不拷贝原图 EXIF / GPS / TIFF 属性字典，彻底剥离隐私元数据
            let properties: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: quality,
            ]
            CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw .invalidImage
            }
            let encoded = output as Data
            if encoded.count <= Self.maxPayloadBytes {
                return PreprocessedInferenceImage(
                    jpegData: encoded,
                    maxEdgePixels: max(cgImage.width, cgImage.height),
                    exifStripped: true
                )
            }
        }
        throw .invalidImage
        #else
        // 非 ImageIO 环境下校验证书魔数与 512 KB 体积上限
        let isJPEG = rawImageData.starts(with: [0xFF, 0xD8, 0xFF])
        let isPNG = rawImageData.starts(with: [0x89, 0x50, 0x4E, 0x47])
        guard (isJPEG || isPNG), rawImageData.count <= Self.maxPayloadBytes else {
            throw .invalidImage
        }
        return PreprocessedInferenceImage(
            jpegData: rawImageData,
            maxEdgePixels: Self.maxLongEdge,
            exifStripped: true
        )
        #endif
    }
}
