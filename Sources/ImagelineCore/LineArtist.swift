import Foundation
import CoreGraphics

// MARK: - Settings

/// The visual language used for the finished piece.
public enum ArtStyle: String, CaseIterable, Sendable {
    /// Essential single-line portrait: clean silhouette, face marks and a few
    /// defining interior strokes.
    case essential
    /// Complete contour tracing: hair, face, clothing and arm contours from
    /// the photo's real edges, cleaned and joined into one continuous line.
    case contours
    /// Black-and-white relief print: filled black masses (hair, dark clothing),
    /// carved white lines, bold contours and a sunburst behind the subject.
    case engraving
}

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
    /// Essential single line (default) or black-and-white engraving.
    public var style: ArtStyle

    public init(
        detail: Double = 0.40,
        smoothness: Double = 0.55,
        cleanup: Double = 0.65,
        lineWidthMM: Double = 1.4,
        widthMM: Double = 150.0,
        marginMM: Double = 6.0,
        focusOnSubjects: Bool = true,
        style: ArtStyle = .essential
    ) {
        self.detail = detail
        self.smoothness = smoothness
        self.cleanup = cleanup
        self.lineWidthMM = lineWidthMM
        self.widthMM = widthMM
        self.marginMM = marginMM
        self.focusOnSubjects = focusOnSubjects
        self.style = style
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

/// The part of the source photograph that makes up the finished piece,
/// normalised to 0...1. When subject focus is on, the piece is framed around
/// the detected people/animals instead of keeping empty background margins.
public struct ArtworkCrop: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public static let full = ArtworkCrop(x: 0, y: 0, width: 1, height: 1)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = min(max(x, 0), 1)
        self.y = min(max(y, 0), 1)
        self.width = min(max(width, 1e-6), 1 - self.x)
        self.height = min(max(height, 1e-6), 1 - self.y)
    }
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
    /// Normalised region of the source that the piece represents.
    public let crop: ArtworkCrop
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

    public var isEmpty: Bool {
        style == .engraving ? engravingContours.isEmpty : path.isEmpty
    }
    public var curveCount: Int {
        style == .engraving
            ? engravingContours.reduce(0) { $0 + $1.segments.count }
            : path.segments.count
    }
    /// Aspect ratio of the original photograph (width / height). The working
    /// raster can differ by a fraction of a pixel after rounding; exports and
    /// previews always use the source ratio so the picture is never stretched.
    public var aspectRatio: Double {
        let width = Double(max(sourceWidth, 1)) * crop.width
        let height = Double(max(sourceHeight, 1)) * crop.height
        return width / max(height, 1e-9)
    }

    /// Height of the finished piece in millimetres, preserving the photo's
    /// aspect ratio.
    public var pieceHeightMM: Double {
        settingsUsed.widthMM / aspectRatio
    }

    /// Visual style of this artwork.
    public var style: ArtStyle { settingsUsed.style }

    /// Closed vector contours of an engraving (filled with the even-odd rule).
    /// Empty for the essential single-line style.
    public let engravingContours: [LinePath]
    /// Fraction of the working canvas covered by ink in an engraving (0...1).
    public let engravingFillRatio: Double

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
                crop: .full,
                bridgeCount: 0,
                baseEdgeCount: 0,
                trailEdgeCount: 0,
                duplicateEdgeCount: 0,
                uniqueLength: 0,
                closedTrail: false,
                durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
                settingsUsed: clamped,
                emptyReason: .noEdgesFound,
                focusKind: .none,
                engravingContours: [],
                engravingFillRatio: 0
            )
        }

        let dimensions = workingDimensions(for: image)
        var workingWidth = dimensions.width
        var workingHeight = dimensions.height
        var workingLongSide = dimensions.longSide
        var outputCrop = ArtworkCrop.full
        var tracingImage = image

        func emptyResult(reason: EmptyArtworkReason, focusKind: SubjectFocusKind = .none) -> LineArtwork {
            LineArtwork(
                path: LinePath(start: .zero, segments: []),
                workingWidth: Double(workingWidth),
                workingHeight: Double(workingHeight),
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                crop: outputCrop,
                bridgeCount: 0,
                baseEdgeCount: 0,
                trailEdgeCount: 0,
                duplicateEdgeCount: 0,
                uniqueLength: 0,
                closedTrail: false,
                durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
                settingsUsed: clamped,
                emptyReason: reason,
                focusKind: focusKind,
                engravingContours: [],
                engravingFillRatio: 0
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
                // Frame the piece around the detected subjects. This removes
                // the empty background margins and makes the drawing fill the
                // requested width, so the thick line stays legible on faces.
                if let framed = prepareSubjectCrop(
                    analysis: analysis,
                    image: image,
                    fullWidth: workingWidth,
                    fullHeight: workingHeight,
                    paddingFraction: clamped.style == .engraving ? 0.075 : 0.035
                ) {
                    workingWidth = framed.width
                    workingHeight = framed.height
                    workingLongSide = Double(max(framed.width, framed.height))
                    activeAnalysis = framed.analysis
                    outputCrop = framed.crop
                    tracingImage = framed.image
                }
            case .notRequested:
                break
            }
        }

        guard let grayscale = ImageProcessor.grayscale(from: tracingImage, width: workingWidth, height: workingHeight) else {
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
        let rawCannyMask = skeleton.mask

        let focusKind = activeAnalysis?.focusKind ?? SubjectFocusKind.none
        var protectedMask: [Bool]?
        var interiorLimit: Int?
        var minimumInteriorLength: Double?

        if let analysis = activeAnalysis,
           analysis.width == workingWidth,
           analysis.height == workingHeight,
           clamped.style != .contours {
            let pixelCount = workingWidth * workingHeight
            let unit = workingLongSide / 640.0
            // A stronger blur of the soft foreground mask rounds pixel
            // stair-steps, hair wisps and small segmentation nicks before the
            // outer boundary is taken. The result is a calm, minimal outline
            // rather than a bumpy tracing of the raw mask.
            let softMask = ImageProcessor.gaussianBlur(
                analysis.silhouetteMask,
                width: workingWidth,
                height: workingHeight,
                sigma: 4.0 * unit
            )
            var inside = [UInt8](repeating: 0, count: pixelCount)
            for index in 0..<pixelCount where softMask[index] > 0.50 {
                inside[index] = 1
            }
            let boundary = silhouetteBoundary(from: inside, width: workingWidth, height: workingHeight)

            if boundary.contains(where: { $0 != 0 }) {
                // Essential mode: the silhouette comes from the clean Vision
                // mask. Canny edges only contribute a handful of large interior
                // "defining" strokes, well inside the silhouette.
                let coreRadius = max(3, Int((5.0 * unit).rounded()))
                let interiorCore = erodeMask(inside, width: workingWidth, height: workingHeight, radius: coreRadius)

                // Semantic defining strokes (face contour, brows, eyes, nose,
                // lips). They are rasterized separately so Canny pixels can be
                // kept away from them and never merge into their components.
                var featureMask = [UInt8](repeating: 0, count: pixelCount)
                var featureProtected = [Bool](repeating: false, count: pixelCount)
                for stroke in analysis.featureStrokes {
                    rasterizeStroke(
                        stroke,
                        into: &featureMask,
                        protected: &featureProtected,
                        width: workingWidth,
                        height: workingHeight
                    )
                }

                // Suppress Canny edges inside detected faces/snouts so lens
                // frames, eye shadows or fur texture cannot be picked as
                // defining interior strokes.
                var faceRegionMask = [UInt8](repeating: 0, count: pixelCount)
                for region in analysis.featureRegions {
                    let x0 = max(0, Int(floor(region.minX - unit)))
                    let x1 = min(workingWidth - 1, Int(ceil(region.maxX + unit)))
                    let y0 = max(0, Int(floor(region.minY - unit)))
                    let y1 = min(workingHeight - 1, Int(ceil(region.maxY + unit)))
                    guard x0 <= x1, y0 <= y1 else { continue }
                    for y in y0...y1 {
                        let row = y * workingWidth
                        for x in x0...x1 {
                            faceRegionMask[row + x] = 1
                        }
                    }
                }

                var combined = boundary
                for index in 0..<pixelCount where skeleton.mask[index] != 0 {
                    guard analysis.mask[index] > 0.5, interiorCore[index] != 0, faceRegionMask[index] == 0 else { continue }
                    // Leave a one-pixel clearance around semantic feature strokes.
                    let x = index % workingWidth
                    let y = index / workingWidth
                    var nearFeature = false
                    for dy in -1...1 where !nearFeature {
                        let yy = y + dy
                        guard yy >= 0, yy < workingHeight else { continue }
                        for dx in -1...1 {
                            let xx = x + dx
                            guard xx >= 0, xx < workingWidth else { continue }
                            if featureMask[yy * workingWidth + xx] != 0 {
                                nearFeature = true
                                break
                            }
                        }
                    }
                    if !nearFeature {
                        combined[index] = 1
                    }
                }
                for index in 0..<pixelCount where featureMask[index] != 0 {
                    combined[index] = 1
                }
                var protected = [Bool](repeating: false, count: pixelCount)
                for index in 0..<pixelCount {
                    protected[index] = boundary[index] != 0 || featureProtected[index]
                }
                skeleton.mask = combined
                protectedMask = protected
                let detail = clamped.detail
                interiorLimit = detail <= 0.02 ? 0 : max(1, Int((detail * 7.5).rounded()))
                minimumInteriorLength = 30.0 * unit
            } else {
                // Fallback: at least keep the old subject-mask filtering.
                for index in 0..<skeleton.mask.count where skeleton.mask[index] != 0 {
                    if analysis.mask[index] <= 0.5 {
                        skeleton.mask[index] = 0
                    }
                }
                if skeleton.pixelCount == 0 {
                    return emptyResult(reason: .noEdgesFound, focusKind: focusKind)
                }
            }
        } else if clamped.style == .contours,
                  let analysis = activeAnalysis,
                  analysis.width == workingWidth,
                  analysis.height == workingHeight {
            // Complete contour tracing: keep the real image edges (Canny)
            // inside the subject region, without thinning them down to the
            // essential silhouette + three interior strokes.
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
            workingLongSide: workingLongSide,
            protectedMask: protectedMask,
            interiorComponentLimit: interiorLimit,
            minimumInteriorLength: minimumInteriorLength
        ) else {
            return emptyResult(reason: .tracingFailed, focusKind: focusKind)
        }

        if clamped.style == .engraving {
            guard let engraving = EngravingArtist.make(
                grayscale: grayscale,
                width: workingWidth,
                height: workingHeight,
                workingLongSide: workingLongSide,
                analysis: activeAnalysis,
                rawCannyMask: rawCannyMask,
                linePath: traced.path,
                settings: clamped
            ) else {
                return emptyResult(reason: .noEdgesFound, focusKind: focusKind)
            }
            return LineArtwork(
                path: LinePath(start: .zero, segments: []),
                workingWidth: Double(workingWidth),
                workingHeight: Double(workingHeight),
                sourceWidth: sourceWidth,
                sourceHeight: sourceHeight,
                crop: outputCrop,
                bridgeCount: 0,
                baseEdgeCount: traced.baseEdgeCount,
                trailEdgeCount: traced.trailEdgeCount,
                duplicateEdgeCount: 0,
                uniqueLength: 0,
                closedTrail: true,
                durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
                settingsUsed: clamped,
                emptyReason: .none,
                focusKind: focusKind,
                engravingContours: engraving.contours,
                engravingFillRatio: engraving.fillRatio
            )
        }

        return LineArtwork(
            path: traced.path,
            workingWidth: Double(workingWidth),
            workingHeight: Double(workingHeight),
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            crop: outputCrop,
            bridgeCount: traced.bridgeCount,
            baseEdgeCount: traced.baseEdgeCount,
            trailEdgeCount: traced.trailEdgeCount,
            duplicateEdgeCount: traced.duplicateEdgeCount,
            uniqueLength: traced.uniqueLength,
            closedTrail: traced.closedTrail,
            durationSeconds: CFAbsoluteTimeGetCurrent() - startTime,
            settingsUsed: clamped,
            emptyReason: .none,
            focusKind: focusKind,
            engravingContours: [],
            engravingFillRatio: 0
        )
    }

    // MARK: - Subject framing

    private struct FramedSubjects {
        let width: Int
        let height: Int
        let analysis: SubjectAnalysis
        let image: CGImage
        let crop: ArtworkCrop
    }

    /// Frames the finished piece around the isolated subjects. The source is
    /// cropped to their bounding box (with a little breathing room), analysis
    /// masks are resampled onto the new working canvas and semantic strokes
    /// are moved with them. Returns nil when the subject already fills the
    /// photograph, in which case the full frame is kept.
    private static func prepareSubjectCrop(
        analysis: SubjectAnalysis,
        image: CGImage,
        fullWidth: Int,
        fullHeight: Int,
        paddingFraction: Double = 0.035
    ) -> FramedSubjects? {
        let sourceWidth = image.width
        let sourceHeight = image.height
        guard sourceWidth > 16, sourceHeight > 16, fullWidth > 16, fullHeight > 16 else { return nil }
        guard analysis.silhouetteMask.count == fullWidth * fullHeight else { return nil }

        // Bounding box of the isolated subject in full working pixels.
        var minX = fullWidth, minY = fullHeight, maxX = -1, maxY = -1
        for y in 0..<fullHeight {
            let row = y * fullWidth
            for x in 0..<fullWidth where analysis.silhouetteMask[row + x] > 0.35 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }

        // Convert to a source-pixel rectangle covering the same subject.
        var srcX0 = max(0, Int(floor(Double(minX) * Double(sourceWidth) / Double(fullWidth))))
        var srcY0 = max(0, Int(floor(Double(minY) * Double(sourceHeight) / Double(fullHeight))))
        var srcX1 = min(sourceWidth, Int(ceil(Double(maxX + 1) * Double(sourceWidth) / Double(fullWidth))))
        var srcY1 = min(sourceHeight, Int(ceil(Double(maxY + 1) * Double(sourceHeight) / Double(fullHeight))))
        guard srcX1 > srcX0, srcY1 > srcY0 else { return nil }

        let subjectWidth = srcX1 - srcX0
        let subjectHeight = srcY1 - srcY0
        // Keep the complete blurred silhouette (and a little air) inside the
        // frame. Padding is proportional to the subject, clamped to the photo.
        let pad = max(6, Int((Double(max(subjectWidth, subjectHeight)) * paddingFraction).rounded()))
        srcX0 = max(0, srcX0 - pad)
        srcY0 = max(0, srcY0 - pad)
        srcX1 = min(sourceWidth, srcX1 + pad)
        srcY1 = min(sourceHeight, srcY1 + pad)
        let cropSourceWidth = srcX1 - srcX0
        let cropSourceHeight = srcY1 - srcY0
        guard cropSourceWidth >= 24, cropSourceHeight >= 24 else { return nil }

        // If the subject already fills the photo, keep the original frame.
        if cropSourceWidth >= Int(Double(sourceWidth) * 0.98),
           cropSourceHeight >= Int(Double(sourceHeight) * 0.98) {
            return nil
        }

        let cropRect = CGRect(x: srcX0, y: srcY0, width: cropSourceWidth, height: cropSourceHeight)
        guard let croppedImage = image.cropping(to: cropRect) else { return nil }

        // Crop footprint in full working coordinates.
        let workingPerSourceX = Double(fullWidth) / Double(sourceWidth)
        let workingPerSourceY = Double(fullHeight) / Double(sourceHeight)
        let cropX0 = Double(srcX0) * workingPerSourceX
        let cropY0 = Double(srcY0) * workingPerSourceY
        let cropWidth = Double(cropSourceWidth) * workingPerSourceX
        let cropHeight = Double(cropSourceHeight) * workingPerSourceY

        // Upscale the cropped subject to the usual working resolution so the
        // trace keeps the same detail regardless of how much background was
        // removed.
        let targetLongSide = max(64.0, LineArtSettings.workingLongSide)
        let scale = targetLongSide / max(cropWidth, cropHeight)
        let newWidth = max(24, Int((cropWidth * scale).rounded()))
        let newHeight = max(24, Int((cropHeight * scale).rounded()))

        func resampleMask(_ mask: [Float]) -> [Float] {
            var output = [Float](repeating: 0, count: newWidth * newHeight)
            let stepX = cropWidth / Double(newWidth)
            let stepY = cropHeight / Double(newHeight)
            for y in 0..<newHeight {
                let fullY = min(max(cropY0 + (Double(y) + 0.5) * stepY - 0.5, 0), Double(fullHeight - 1))
                let y0 = Int(floor(fullY))
                let y1 = min(y0 + 1, fullHeight - 1)
                let fy = Float(fullY - Double(y0))
                for x in 0..<newWidth {
                    let fullX = min(max(cropX0 + (Double(x) + 0.5) * stepX - 0.5, 0), Double(fullWidth - 1))
                    let x0 = Int(floor(fullX))
                    let x1 = min(x0 + 1, fullWidth - 1)
                    let fx = Float(fullX - Double(x0))
                    let top = mask[y0 * fullWidth + x0] * (1 - fx) + mask[y0 * fullWidth + x1] * fx
                    let bottom = mask[y1 * fullWidth + x0] * (1 - fx) + mask[y1 * fullWidth + x1] * fx
                    output[y * newWidth + x] = top * (1 - fy) + bottom * fy
                }
            }
            return output
        }

        func mapPoint(_ point: Vec2) -> Vec2 {
            Vec2(
                x: (point.x - cropX0 + 0.5) * Double(newWidth) / cropWidth - 0.5,
                y: (point.y - cropY0 + 0.5) * Double(newHeight) / cropHeight - 0.5
            )
        }

        let mappedStrokes = analysis.featureStrokes.map { stroke in
            FeatureStroke(points: stroke.points.map(mapPoint), closed: stroke.closed)
        }
        let mappedRegions = analysis.featureRegions.map { region -> FeatureRegion in
            let a = mapPoint(Vec2(x: region.minX, y: region.minY))
            let b = mapPoint(Vec2(x: region.maxX, y: region.maxY))
            return FeatureRegion(
                minX: min(a.x, b.x),
                minY: min(a.y, b.y),
                maxX: max(a.x, b.x),
                maxY: max(a.y, b.y)
            )
        }
        let framedAnalysis = SubjectAnalysis(
            width: newWidth,
            height: newHeight,
            mask: resampleMask(analysis.mask),
            silhouetteMask: resampleMask(analysis.silhouetteMask),
            featureStrokes: mappedStrokes,
            featureRegions: mappedRegions,
            hasPerson: analysis.hasPerson,
            hasAnimal: analysis.hasAnimal,
            failed: false
        )
        let crop = ArtworkCrop(
            x: Double(srcX0) / Double(sourceWidth),
            y: Double(srcY0) / Double(sourceHeight),
            width: Double(cropSourceWidth) / Double(sourceWidth),
            height: Double(cropSourceHeight) / Double(sourceHeight)
        )
        return FramedSubjects(
            width: newWidth,
            height: newHeight,
            analysis: framedAnalysis,
            image: croppedImage,
            crop: crop
        )
    }

    // MARK: - Essential-contour helpers

    /// One-pixel boundary of a binary mask: inside pixels with at least one
    /// 4-neighbour outside (or touching the canvas border).
    private static func silhouetteBoundary(from inside: [UInt8], width: Int, height: Int) -> [UInt8] {
        var boundary = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let index = row + x
                guard inside[index] != 0 else { continue }
                // Canvas borders are deliberately not treated as outline:
                // when the subject is cropped by the photo edge the contour
                // stays open instead of drawing a straight frame-like line.
                let touchesOutside = (x > 0 && inside[index - 1] == 0)
                    || (x + 1 < width && inside[index + 1] == 0)
                    || (y > 0 && inside[index - width] == 0)
                    || (y + 1 < height && inside[index + width] == 0)
                if touchesOutside {
                    boundary[index] = 1
                }
            }
        }
        return boundary
    }

    /// Draws a thin (1 px) digital stroke for a semantic feature polyline.
    private static func rasterizeStroke(
        _ stroke: FeatureStroke,
        into mask: inout [UInt8],
        protected: inout [Bool],
        width: Int,
        height: Int
    ) {
        guard stroke.points.count >= 2 else { return }

        func point(_ value: Vec2) -> (Int, Int) {
            let x = min(max(Int(value.x.rounded()), 0), width - 1)
            let y = min(max(Int(value.y.rounded()), 0), height - 1)
            return (x, y)
        }

        func plot(_ point: (Int, Int)) {
            let index = point.1 * width + point.0
            mask[index] = 1
            protected[index] = true
        }

        func line(from start: (Int, Int), to end: (Int, Int)) {
            let dx = end.0 - start.0
            let dy = end.1 - start.1
            let steps = max(abs(dx), abs(dy), 1)
            for step in 0...steps {
                let t = Double(step) / Double(steps)
                let x = min(max(Int((Double(start.0) + Double(dx) * t).rounded()), 0), width - 1)
                let y = min(max(Int((Double(start.1) + Double(dy) * t).rounded()), 0), height - 1)
                plot((x, y))
            }
        }

        let converted = stroke.points.map(point)
        for index in 0..<(converted.count - 1) {
            line(from: converted[index], to: converted[index + 1])
        }
        if stroke.closed, let first = converted.first, let last = converted.last {
            line(from: last, to: first)
        }
    }

    /// Square (Chebyshev) erosion of a binary mask, separable in two passes.
    private static func erodeMask(_ mask: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        guard radius > 0 else { return mask }
        var horizontal = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                guard mask[row + x] != 0 else { continue }
                let low = max(0, x - radius)
                let high = min(width - 1, x + radius)
                var allInside = true
                for xx in low...high where mask[row + xx] == 0 {
                    allInside = false
                    break
                }
                horizontal[row + x] = allInside ? 1 : 0
            }
        }
        var output = [UInt8](repeating: 0, count: mask.count)
        for y in 0..<height {
            for x in 0..<width {
                guard horizontal[y * width + x] != 0 else { continue }
                let low = max(0, y - radius)
                let high = min(height - 1, y + radius)
                var allInside = true
                for yy in low...high where horizontal[yy * width + x] == 0 {
                    allInside = false
                    break
                }
                output[y * width + x] = allInside ? 1 : 0
            }
        }
        return output
    }
}
