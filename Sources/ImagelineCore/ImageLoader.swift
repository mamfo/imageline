import Foundation
import CoreGraphics
import ImageIO

public enum PhotoLoadError: LocalizedError {
    case unreadable
    case unsupported

    public var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Não foi possível abrir a fotografia. O ficheiro pode estar danificado."
        case .unsupported:
            return "Este formato não é suportado. Experimente JPG, PNG, HEIC ou TIFF."
        }
    }
}

public struct LoadedPhoto {
    public let image: CGImage
    public let url: URL?
    public let sourceWidth: Int
    public let sourceHeight: Int

    public var displayName: String {
        url?.lastPathComponent ?? "Fotografia"
    }

    public var baseName: String {
        url?.deletingPathExtension().lastPathComponent ?? "imageline"
    }
}

public enum ImageLoader {

    /// Decodes any ImageIO-supported photo (JPEG, PNG, HEIC, TIFF, GIF, BMP,
    /// WebP on recent macOS), applies its EXIF orientation, and limits the
    /// preview copy to 2400 px on the long side. The full-resolution file is
    /// never needed for tracing.
    public static func load(from url: URL) throws -> LoadedPhoto {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw PhotoLoadError.unreadable
        }
        guard CGImageSourceGetCount(source) > 0, CGImageSourceGetType(source) != nil else {
            throw PhotoLoadError.unsupported
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2400,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw PhotoLoadError.unreadable
        }

        var sourceWidth = image.width
        var sourceHeight = image.height
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let width = properties[kCGImagePropertyPixelWidth] as? Int,
               let height = properties[kCGImagePropertyPixelHeight] as? Int {
                let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
                if orientation >= 5 {
                    sourceWidth = height
                    sourceHeight = width
                } else {
                    sourceWidth = width
                    sourceHeight = height
                }
            }
        }

        return LoadedPhoto(
            image: image,
            url: url,
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight
        )
    }
}
