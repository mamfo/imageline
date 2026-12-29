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
    /// When true (the default), only people and animals are drawn and the
    /// background is ignored. Disable it to trace the whole photograph.
    public var focusOnSubjects: Bool

    public init(
        detail: Double = 0.40,
        smoothness: Double = 0.55,
        cleanup: Double = 0.65,
        lineWidthMM: Double = 1.4,
        widthMM: Double = 150.0,
        marginMM: Double = 6.0,
        focusOnSubjects: Bool = true
    ) {
        self.detail = detail
        self.smoothness = smoothness
        self.cleanup = cleanup
        self.lineWidthMM = lineWidthMM
        self.widthMM = widthMM
        self.marginMM = marginMM
        self.focusOnSubjects = focusOnSubjects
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

public enum EmptyArtworkReason: Equatable, Sendable {
    case none
    /// Subject focus is on, but the photo has no detectable people or animals.
    case noSubjectDetected
    /// People/animals were detected, but their masks could not be isolated.
    case subjectsNotIsolated
    /// Vision could not analyse the photo at all.
    case subjectAnalysisFailed
    /// No edges survived after extraction and/or subject masking.
    case noEdgesFound
    /// The graph/Euler tracer could not produce a single continuous trail.
    case tracingFailed
}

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
    public let emptyReason: EmptyArtworkReason
    /// Which subjects the artwork was limited to (`.none` when focus is off).
    public let focusKind: SubjectFocusKind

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
}

// MARK: - Generator

public enum LineArtist {

    struct WorkingDimensions {
        let width: Int
        let height: Int
        let longSide: Double
    }

    /// Working raster size used by both subject analysis and line tracing.
    static func workingDimensions(for image: CGImage) -> WorkingDimensions {
        let sourceWidth = max(image.width, 1)
        let sourceHeight = max(image.height, 1)
        let longSide = Double(max(sourceWidth, sourceHeight))
        var scale = LineArtSettings.workingLongSide / longSide
        if scale > 1 { scale = min(scale, 2.0) }
        let width = max(24, Int((Double(sourceWidth) * scale).rounded()))
        let height = max(24, Int((Double(sourceHeight) * scale).rounded()))
        return WorkingDimensions(width: width, height: height, longSide: Double(max(width, height)))
    }

    /// Runs subject detection once for a photo. The result can be cached and
    /// passed to `generate` for every slider change, so Vision is not re-run
    /// while the user adjusts detail, smoothing or line width.
    public static func analyzeSubjects(image: CGImage) -> SubjectAnalysis {
        guard image.width > 0, image.height > 0 else {
            return .failed(width: 0, height: 0)
        }
        let dimensions = workingDimensions(for: image)
        return SubjectDetector.analyze(image: image, width: dimensions.width, height: dimensions.height)
    }

    /// Converts a photograph into a single connected line drawing.
    ///
    /// - Parameter subjectAnalysis: Optional cached result from
    ///   `analyzeSubjects(image:)`. When `nil` and `focusOnSubjects` is enabled,
    ///   subject analysis is performed inline.
    public static func generate(
        image: CGImage,
        settings: LineArtSettings,
        subjectAnalysis: SubjectAnalysis? = nil
    ) -> LineArtwork {
        let startTime = CFAbsoluteTimeGetCurrent()
        let clamped = settings.clamped()
        let sourceWidth = image.width
        let sourceHeight = image.height

        guard sourceWidth > 0, sourceHeight > 0 else {
            return LineArtwork(
                path: LinePath(start: .zero, segments: []),
                workingWidth: 1,
                workingHeight: 1,
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                bridgeCount: 0,
                baseEdgeCount: 0,
                trailEdgeCount: 0,
                duplicateEdgeCount: 0,
                uniqueLength: 0,
                closedTrail: false,
                durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
                settingsUsed: clamped,
                emptyReason: .noEdgesFound,
                focusKind: .none
            )
        }

        let dimensions = workingDimensions(for: image)
        let workingWidth = dimensions.width
        let workingHeight = dimensions.height
        let workingLongSide = dimensions.longSide

        func emptyResult(reason: EmptyArtworkReason, focusKind: SubjectFocusKind = .none) -> LineArtwork {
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
                settingsUsed: clamped,
                emptyReason: reason,
                focusKind: focusKind
            )
        }

        // Subject focus: only people and animals are kept. Vision masks are
        // produced once at the working resolution and reused for every slider.
        var activeAnalysis: SubjectAnalysis?
        if clamped.focusOnSubjects {
            let analysis: SubjectAnalysis
            if let subjectAnalysis,
               subjectAnalysis.width == workingWidth,
               subjectAnalysis.height == workingHeight {
                analysis = subjectAnalysis
            } else {
                analysis = SubjectDetector.analyze(image: image, width: workingWidth, height: workingHeight)
            }

            switch analysis.status {
            case .noSubjectsDetected:
                return emptyResult(reason: .noSubjectDetected, focusKind: .none)
            case .subjectsNotIsolated:
                return emptyResult(reason: .subjectsNotIsolated, focusKind: analysis.focusKind)
            case .analysisFailed:
                return emptyResult(reason: .subjectAnalysisFailed, focusKind: .none)
            case .isolated:
                activeAnalysis = analysis
            case .notRequested:
                break
            }
        }

        guard let grayscale = ImageProcessor.grayscale(from: image, width: workingWidth, height: workingHeight) else {
            return emptyResult(reason: .noEdgesFound)
        }

        let parameters = ImageProcessor.Parameters(detail: clamped.detail, smoothness: clamped.smoothness)
        guard var skeleton = ImageProcessor.extractSkeleton(
            grayscale: grayscale,
            width: workingWidth,
            height: workingHeight,
            parameters: parameters
        ) else {
            return emptyResult(reason: .noEdgesFound)
        }

        let focusKind = activeAnalysis?.focusKind ?? SubjectFocusKind.none
        if let analysis = activeAnalysis {
            for index in 0..<skeleton.mask.count where skeleton.mask[index] != 0 {
                if analysis.mask[index] <= 0.5 {
                    skeleton.mask[index] = 0
                }
            }
            if skeleton.pixelCount == 0 {
                return emptyResult(reason: .noEdgesFound, focusKind: focusKind)
            }
        }

        guard let traced = LineTracer.trace(
            skeleton: skeleton,
            detail: clamped.detail,
            smoothness: clamped.smoothness,
            cleanup: clamped.cleanup,
            workingLongSide: workingLongSide
        ) else {
            return emptyResult(reason: .tracingFailed, focusKind: focusKind)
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
            settingsUsed: clamped,
            emptyReason: .none,
            focusKind: focusKind
        )
    }
}
