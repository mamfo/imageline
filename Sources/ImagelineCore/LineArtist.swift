import Foundation
import CoreGraphics

// MARK: - Settings

/// User-adjustable controls. All distances that describe the final object are
/// in millimetres; the working-pixel values are internal.
public struct LineArtSettings: Equatable, Sendable {
    /// 0 = only the strongest contours, 1 = as many edges as the photo allows.
    public var detail: Double
    /// 0 = faithful and slightly angular, 1 = smoother, rounder curves.
    public var smoothness: Double
    /// 0 = keep tiny marks, 1 = remove more texture, spurs and small islands.
    public var cleanup: Double
    /// Width of the printed / extruded line.
    public var lineWidthMM: Double
    /// Width of the finished piece (without the margin).
    public var widthMM: Double
    /// Padding around the piece on the exported sheet.
    public var marginMM: Double

    public init(
        detail: Double = 0.45,
        smoothness: Double = 0.5,
        cleanup: Double = 0.5,
        lineWidthMM: Double = 1.4,
        widthMM: Double = 150.0,
        marginMM: Double = 6.0
    ) {
        self.detail = detail
        self.smoothness = smoothness
        self.cleanup = cleanup
        self.lineWidthMM = lineWidthMM
        self.widthMM = widthMM
        self.marginMM = marginMM
    }

    public static let detailRange: ClosedRange<Double> = 0...1
    public static let smoothnessRange: ClosedRange<Double> = 0...1
    public static let cleanupRange: ClosedRange<Double> = 0...1
    public static let lineWidthRange: ClosedRange<Double> = 0.4...3.0
    public static let widthRange: ClosedRange<Double> = 80...300
    public static let workingLongSide: Double = 640

    public func clamped() -> LineArtSettings {
        var copy = self
        copy.detail = min(max(detail, Self.detailRange.lowerBound), Self.detailRange.upperBound)
        copy.smoothness = min(max(smoothness, Self.smoothnessRange.lowerBound), Self.smoothnessRange.upperBound)
        copy.cleanup = min(max(cleanup, Self.cleanupRange.lowerBound), Self.cleanupRange.upperBound)
        copy.lineWidthMM = min(max(lineWidthMM, Self.lineWidthRange.lowerBound), Self.lineWidthRange.upperBound)
        copy.widthMM = min(max(widthMM, Self.widthRange.lowerBound), Self.widthRange.upperBound)
        copy.marginMM = max(4.0, marginMM)
        return copy
    }
}

// MARK: - Artwork

/// The complete result: one continuous path plus everything the interface
/// needs to describe and export it.
public struct LineArtwork: Sendable {
    public let path: LinePath
    /// Working canvas size in pixels. Path coordinates live in this space.
    public let workingWidth: Double
    public let workingHeight: Double
    public let sourceWidth: Int
    public let sourceHeight: Int
    public let bridgeCount: Int
    public let baseEdgeCount: Int
    public let trailEdgeCount: Int
    public let duplicateEdgeCount: Int
    /// Length of the visible stroke in working pixels (duplicated traversal
    /// edges are not counted twice).
    public let uniqueLength: Double
    public let closedTrail: Bool
    public let durationSeconds: Double
    public let settingsUsed: LineArtSettings

    public var isEmpty: Bool { path.isEmpty }
    public var curveCount: Int { path.segments.count }
    /// Aspect ratio of the original photograph (width / height). The working
    /// raster can differ by a fraction of a pixel after rounding; exports and
    /// previews always use the source ratio so the picture is never stretched.
    public var aspectRatio: Double {
        Double(max(sourceWidth, 1)) / Double(max(sourceHeight, 1))
    }

    /// Height of the finished piece in millimetres, preserving the photo's
    /// aspect ratio.
    public var pieceHeightMM: Double {
        settingsUsed.widthMM / aspectRatio
    }

    public var sheetWidthMM: Double {
        settingsUsed.widthMM + 2 * settingsUsed.marginMM
    }

    public var sheetHeightMM: Double {
        pieceHeightMM + 2 * settingsUsed.marginMM
    }

    /// Approximate length of the visible stroke on the printed piece.
    public var lineLengthMM: Double {
        uniqueLength * settingsUsed.widthMM / workingWidth
    }

    public var lineLengthMetres: Double { lineLengthMM / 1000 }

    public static func empty(sourceWidth: Int, sourceHeight: Int, settings: LineArtSettings) -> LineArtwork {
        LineArtwork(
            path: LinePath(start: .zero, segments: []),
            workingWidth: Double(max(sourceWidth, 1)),
            workingHeight: Double(max(sourceHeight, 1)),
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            bridgeCount: 0,
            baseEdgeCount: 0,
            trailEdgeCount: 0,
            duplicateEdgeCount: 0,
            uniqueLength: 0,
            closedTrail: false,
            durationSeconds: 0,
            settingsUsed: settings.clamped()
        )
    }
}

// MARK: - Generator

public enum LineArtist {

    /// Converts a photograph into a single connected line drawing.
    public static func generate(image: CGImage, settings: LineArtSettings) -> LineArtwork {
        let startTime = CFAbsoluteTimeGetCurrent()
        let clamped = settings.clamped()
        let sourceWidth = image.width
        let sourceHeight = image.height
        guard sourceWidth > 0, sourceHeight > 0 else {
            return .empty(sourceWidth: sourceWidth, sourceHeight: sourceHeight, settings: clamped)
        }

        // Work at a consistent long side of 640 px. Very small images are
        // gently upscaled (up to 2x) so short pixel chains can still be traced.
        let longSide = Double(max(sourceWidth, sourceHeight))
        var scale = LineArtSettings.workingLongSide / longSide
        if scale > 1 { scale = min(scale, 2.0) }
        let workingWidth = max(24, Int((Double(sourceWidth) * scale).rounded()))
        let workingHeight = max(24, Int((Double(sourceHeight) * scale).rounded()))
        let workingLongSide = Double(max(workingWidth, workingHeight))

        func emptyResult() -> LineArtwork {
            LineArtwork(
                path: LinePath(start: .zero, segments: []),
                workingWidth: Double(workingWidth),
                workingHeight: Double(workingHeight),
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                bridgeCount: 0,
                baseEdgeCount: 0,
                trailEdgeCount: 0,
                duplicateEdgeCount: 0,
                uniqueLength: 0,
                closedTrail: false,
                durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
                settingsUsed: clamped
            )
        }

        guard let grayscale = ImageProcessor.grayscale(from: image, width: workingWidth, height: workingHeight) else {
            return emptyResult()
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["IMAGELINE_DEBUG"] != nil { FileHandle.standardError.write(Data("[artist] working \(workingWidth)x\(workingHeight)\n".utf8)) }
        #endif
        let parameters = ImageProcessor.Parameters(detail: clamped.detail, smoothness: clamped.smoothness)
        guard let skeleton = ImageProcessor.extractSkeleton(
            grayscale: grayscale,
            width: workingWidth,
            height: workingHeight,
            parameters: parameters
        ) else {
            return emptyResult()
        }

        #if DEBUG
        if ProcessInfo.processInfo.environment["IMAGELINE_DEBUG"] != nil { FileHandle.standardError.write(Data("[artist] skeleton pixels \(skeleton.pixelCount)\n".utf8)) }
        #endif

        guard let traced = LineTracer.trace(
            skeleton: skeleton,
            detail: clamped.detail,
            smoothness: clamped.smoothness,
            cleanup: clamped.cleanup,
            workingLongSide: workingLongSide
        ) else {
            return emptyResult()
        }

        return LineArtwork(
            path: traced.path,
            workingWidth: Double(workingWidth),
            workingHeight: Double(workingHeight),
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            bridgeCount: traced.bridgeCount,
            baseEdgeCount: traced.baseEdgeCount,
            trailEdgeCount: traced.trailEdgeCount,
            duplicateEdgeCount: traced.duplicateEdgeCount,
            uniqueLength: traced.uniqueLength,
            closedTrail: traced.closedTrail,
            durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
            settingsUsed: clamped
        )
    }
}
