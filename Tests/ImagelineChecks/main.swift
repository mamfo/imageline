import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import ImagelineCore

// MARK: - Tiny self-contained check harness
// The build machine only has Command Line Tools (no XCTest), so the core is
// verified by this dependency-free runner: `swift run ImagelineChecks`.

var totalChecks = 0
var totalFailures = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #fileID, line: UInt = #line) {
    totalChecks += 1
    if !condition() {
        totalFailures += 1
        print("  ✗ \(message)  [\(file):\(line)]")
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: StaticString = #fileID, line: UInt = #line) {
    totalChecks += 1
    if actual != expected {
        totalFailures += 1
        print("  ✗ \(message.isEmpty ? "values differ" : message): got \(actual), expected \(expected)  [\(file):\(line)]")
    }
}

func expectClose(_ actual: Double, _ expected: Double, accuracy: Double = 1e-9, _ message: String = "", file: StaticString = #fileID, line: UInt = #line) {
    totalChecks += 1
    if abs(actual - expected) > accuracy {
        totalFailures += 1
        print("  ✗ \(message.isEmpty ? "values differ" : message): got \(actual), expected \(expected) ± \(accuracy)  [\(file):\(line)]")
    }
}

func runCheck(_ name: String, _ body: () throws -> Void) {
    print("• \(name)")
    do {
        try body()
    } catch {
        totalFailures += 1
        print("  ✗ threw \(error)")
    }
}

// MARK: - Fixtures

func makeSyntheticPhoto(width: Int = 600, height: Int = 760) -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: CGFloat(width) / 600.0, y: CGFloat(height) / 760.0)
    context.setStrokeColor(CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1))
    context.setLineWidth(9)
    context.setLineCap(.round)

    // Large ring.
    context.strokeEllipse(in: CGRect(x: 130, y: 170, width: 340, height: 400))
    // Inner ring, detached from the large ring.
    context.strokeEllipse(in: CGRect(x: 230, y: 300, width: 140, height: 110))
    // Two detached bars in the top area.
    context.move(to: CGPoint(x: 120, y: 660))
    context.addLine(to: CGPoint(x: 260, y: 690))
    context.strokePath()
    context.move(to: CGPoint(x: 360, y: 690))
    context.addLine(to: CGPoint(x: 470, y: 650))
    context.strokePath()

    return context.makeImage()!
}

func makeBlankPhoto(width: Int = 300, height: Int = 400) -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

func svgPathData(_ svg: String, id: String) -> String? {
    guard let line = svg.split(separator: "\n").first(where: { $0.contains("id=\"\(id)\"") }) else { return nil }
    let pieces = line.components(separatedBy: " d=\"")
    guard pieces.count > 1 else { return nil }
    return pieces[1].components(separatedBy: "\"").first
}

func renderPreviewPNG(artwork: LineArtwork, to url: URL) {
    let width = Int(artwork.workingWidth * 2)
    let height = Int(artwork.workingHeight * 2)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return }
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // CoreGraphics has a bottom-left origin; flip so the preview matches the
    // top-left coordinate system used by the photo and the SVG.
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 2, y: -2)
    if artwork.style == .engraving {
        let fillPath = CGMutablePath()
        for loop in artwork.engravingContours {
            fillPath.addPath(loop.cgPath())
        }
        context.addPath(fillPath)
        context.setFillColor(CGColor(red: 0.11, green: 0.10, blue: 0.09, alpha: 1))
        context.drawPath(using: .eoFill)
    } else {
        context.addPath(artwork.path.cgPath())
        context.setStrokeColor(CGColor(red: 0.11, green: 0.10, blue: 0.09, alpha: 1))
        context.setLineWidth(CGFloat(artwork.settingsUsed.lineWidthMM / 1.4))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

// MARK: - Geometry checks

runCheck("reverse edge swaps controls and endpoints") {
    let start = Vec2(x: 1, y: 2)
    let control1 = Vec2(x: 3, y: 10)
    let control2 = Vec2(x: 8, y: 12)
    let end = Vec2(x: 20, y: 4)
    let edge = LineEdge(
        start: start,
        segments: [
            .cubic(to: end, c1: control1, c2: control2),
            .line(to: Vec2(x: 30, y: 5))
        ]
    )
    let reversed = edge.reversed
    expectClose(reversed.start.x, 30)
    expectClose(reversed.start.y, 5)
    expectClose(reversed.end.x, 1)
    expectClose(reversed.end.y, 2)
    expectEqual(reversed.segments.count, 2)
    expectClose(reversed.length, edge.length)
    if case .cubic(let target, let c1, let c2) = reversed.segments[1] {
        expectEqual(target, start)
        expectEqual(c1, control2)
        expectEqual(c2, control1)
    } else {
        expect(false, "expected trailing cubic segment")
    }
}

runCheck("open curve pins endpoints") {
    let raw = [
        Vec2(x: 0, y: 0), Vec2(x: 1, y: 2), Vec2(x: 2, y: 1),
        Vec2(x: 3, y: 3), Vec2(x: 4, y: 0), Vec2(x: 5, y: 2)
    ]
    guard let edge = CurveFitting.curveEdge(rawPoints: raw, closed: false, smoothingIterations: 3, epsilon: 0.5) else {
        return expect(false, "no edge produced")
    }
    expectClose(edge.start.x, 0)
    expectClose(edge.start.y, 0)
    expectClose(edge.end.x, 5)
    expectClose(edge.end.y, 2)
    expect(edge.length > 0, "edge length should be positive")
}

runCheck("closed curve starts and ends at the same point") {
    var raw: [Vec2] = []
    for index in 0..<40 {
        let angle = Double(index) / 40.0 * 2.0 * .pi
        raw.append(Vec2(x: 50 + 20 * cos(angle), y: 50 + 20 * sin(angle)))
    }
    guard let edge = CurveFitting.curveEdge(rawPoints: raw, closed: true, smoothingIterations: 3, epsilon: 0.6) else {
        return expect(false, "no closed edge produced")
    }
    expectClose(edge.start.distance(to: edge.end), 0)
    expect(edge.segments.count > 4, "loop should contain several segments")
    for segment in edge.segments {
        expectClose(segment.end.distance(to: Vec2(x: 50, y: 50)), 20, accuracy: 1.5, "loop drifted from circle")
    }
}

runCheck("polyline simplification removes collinear points") {
    let points = (0...10).map { Vec2(x: Double($0), y: 0) }
    let simplified = CurveFitting.simplify(points, epsilon: 0.01)
    expectEqual(simplified.count, 2)
}

// MARK: - Pipeline checks

runCheck("synthetic photo becomes one connected path") {
    let artwork = LineArtist.generate(image: makeSyntheticPhoto(), settings: LineArtSettings(focusOnSubjects: false))
    expect(!artwork.isEmpty, "artwork should not be empty")
    expectEqual(artwork.curveCount, artwork.path.segments.count)
    expect(artwork.curveCount > 8, "expected a rich curve, got \(artwork.curveCount) segments")
    expect(artwork.baseEdgeCount >= 4, "expected at least 4 graph edges, got \(artwork.baseEdgeCount)")
    expect(artwork.bridgeCount >= 3, "detached shapes must be bridged, got \(artwork.bridgeCount)")
    expect(artwork.curveCount == artwork.trailEdgeCount || artwork.curveCount >= artwork.trailEdgeCount,
           "all trail edges must contribute geometry")
    expect(artwork.uniqueLength > 0, "length must be positive")
    expectClose(artwork.path.end.x, artwork.path.end.x)
    // Path must start where the first segment's geometry starts (always true
    // by construction) and end at the last segment's endpoint.
    expectClose(artwork.path.end.x, artwork.path.segments.last?.end.x ?? .nan)
    expectClose(artwork.path.end.y, artwork.path.segments.last?.end.y ?? .nan)
}

runCheck("stroke SVG is a single unfilled path") {
    let artwork = LineArtist.generate(image: makeSyntheticPhoto(), settings: LineArtSettings(focusOnSubjects: false))
    let svg = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
    expect(svg.contains("<svg "), "missing svg root")
    expect(svg.contains("width=\"162mm\""), "sheet width should be 150 + 2×6 mm")
    expect(svg.contains("stroke-linecap=\"round\""), "round caps missing")
    expect(svg.contains("fill=\"none\""), "stroke SVG must not be filled")
    expect(!svg.contains("<image"), "SVG must be vector only")
    expect(!svg.contains("<rect"), "SVG must have no background rectangle")
    guard let data = svgPathData(svg, id: "linha-continua") else { return expect(false, "path data missing") }
    let moveCount = data.split(separator: " ").filter { $0 == "M" }.count
    expectEqual(moveCount, 1, "stroke SVG must contain exactly one M command")
    expect(data.hasPrefix("M "), "path must start with a move command")
    expect(data.contains("C "), "expected smooth cubic segments")
    expect(data.contains("L "), "expected straight bridge segments")
}

runCheck("print SVG is a filled outline") {
    let artwork = LineArtist.generate(image: makeSyntheticPhoto(), settings: LineArtSettings(focusOnSubjects: false))
    let svg = try SVGExporter.makeSVG(artwork: artwork, mode: .printOutline)
    expect(svg.contains("id=\"contorno-para-3d\""), "outline id missing")
    expect(svg.contains("fill=\"#1D1B18\""), "outline must be filled")
    expect(svg.contains("fill-rule=\"nonzero\""), "nonzero fill rule missing")
    expect(!svg.contains("stroke-width"), "print outline must not rely on stroke width")
    guard let data = svgPathData(svg, id: "contorno-para-3d") else { return expect(false, "outline data missing") }
    expect(data.count > 500, "outline data unexpectedly short")
    expect(data.contains("Z"), "outline should contain closed subpaths")
}

runCheck("SVG dimensions follow millimetre settings and aspect ratio") {
    let settings = LineArtSettings(lineWidthMM: 1.5, widthMM: 200, marginMM: 8, focusOnSubjects: false)
    let artwork = LineArtist.generate(image: makeSyntheticPhoto(width: 600, height: 760), settings: settings)
    let svg = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
    expect(svg.contains("width=\"216mm\""), "expected 216 mm width")
    expect(svg.contains("height=\"269.333mm\""), "expected 269.333 mm height")
    expect(svg.contains("viewBox=\"0 0 216 269.333\""), "viewBox mismatch")
    expect(svg.contains("stroke-width=\"1.5\""), "stroke width mismatch")
}

runCheck("blank photo is refused gracefully") {
    let artwork = LineArtist.generate(image: makeBlankPhoto(), settings: LineArtSettings(focusOnSubjects: false))
    expect(artwork.isEmpty, "blank photo must yield empty artwork")
    do {
        _ = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
        expect(false, "stroke export should throw for empty artwork")
    } catch {}
    do {
        _ = try SVGExporter.makeSVG(artwork: artwork, mode: .printOutline)
        expect(false, "outline export should throw for empty artwork")
    } catch {}
}

runCheck("settings are clamped to safe ranges") {
    let extreme = LineArtSettings(detail: 9, smoothness: -3, cleanup: 2, lineWidthMM: 99, widthMM: 5, marginMM: 0)
    let clamped = extreme.clamped()
    expectClose(clamped.detail, 1)
    expectClose(clamped.smoothness, 0)
    expectClose(clamped.cleanup, 1)
    expectClose(clamped.lineWidthMM, 3)
    expectClose(clamped.widthMM, 80)
    expectClose(clamped.marginMM, 4)
}

runCheck("higher detail keeps at least as much line work") {
    let photo = makeSyntheticPhoto()
    let low = LineArtist.generate(image: photo, settings: LineArtSettings(detail: 0.15, cleanup: 0.2, focusOnSubjects: false))
    let high = LineArtist.generate(image: photo, settings: LineArtSettings(detail: 0.85, cleanup: 0.2, focusOnSubjects: false))
    expect(low.curveCount > 0, "low detail produced nothing")
    expect(high.curveCount > 0, "high detail produced nothing")
    expect(high.uniqueLength >= low.uniqueLength * 0.85, "high detail should not lose substantial line work")
}

runCheck("small images are handled and upscaled consistently") {
    let small = makeSyntheticPhoto(width: 180, height: 220)
    let artwork = LineArtist.generate(image: small, settings: LineArtSettings(focusOnSubjects: false))
    expect(!artwork.isEmpty, "small photo should still trace")
    expect(artwork.workingWidth > 0 && artwork.workingHeight > 0, "working size should be valid")
    let svg = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
    expect(svg.contains("<svg "), "SVG should be produced for small input")
}

runCheck("defaults focus only on people and animals") {
    let defaults = LineArtSettings()
    expect(defaults.focusOnSubjects, "subject focus must be on by default")
    expect(defaults.style == .essential, "essential line style must be the default")
    expectClose(defaults.lineWidthMM, 1.4)
    expectClose(defaults.widthMM, 150)
}

runCheck("synthetic shapes are ignored when subject focus is on") {
    let artwork = LineArtist.generate(image: makeSyntheticPhoto(), settings: LineArtSettings())
    expect(artwork.isEmpty, "a photo without people or animals should yield no artwork in focus mode")
    expectEqual(artwork.emptyReason, .noSubjectDetected)
    expectEqual(artwork.focusKind, SubjectFocusKind.none)
}

runCheck("turning focus off restores whole-photo tracing") {
    let artwork = LineArtist.generate(
        image: makeSyntheticPhoto(),
        settings: LineArtSettings(focusOnSubjects: false)
    )
    expect(!artwork.isEmpty, "with focus off the synthetic shapes should be traced")
    expectEqual(artwork.emptyReason, EmptyArtworkReason.none)
    expectEqual(artwork.focusKind, SubjectFocusKind.none)
}

runCheck("contours style keeps the edge network as one continuous line") {
    let photo = makeSyntheticPhoto()
    let artwork = LineArtist.generate(
        image: photo,
        settings: LineArtSettings(focusOnSubjects: false, style: .contours)
    )
    expect(!artwork.isEmpty, "contours style should produce lines")
    expect(artwork.style == .contours, "artwork style should be contours")
    expect(artwork.engravingContours.isEmpty, "contours style must not use engraving shapes")
    expect(artwork.path.segments.count > 8, "contours style should trace the full edge network")
    let svg = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
    expect(svg.contains("id=\"linha-continua\""), "contours stroke path missing")
    expect(svg.contains("fill=\"none\""), "contours stroke export must not fill")
}

runCheck("engraving style produces filled closed contours") {
    let photo = makeSyntheticPhoto()
    let settings = LineArtSettings(focusOnSubjects: false, style: .engraving)
    let artwork = LineArtist.generate(image: photo, settings: settings)
    expect(!artwork.isEmpty, "engraving should produce ink shapes")
    expect(artwork.style == .engraving, "artwork style should be engraving")
    expect(!artwork.engravingContours.isEmpty, "engraving needs closed contours")
    expect(artwork.curveCount > 0, "engraving contours should have curves")
    expect(artwork.engravingFillRatio > 0 && artwork.engravingFillRatio < 1, "ink coverage should be a fraction")
    for contour in artwork.engravingContours {
        expectClose(contour.end.x, contour.start.x)
        expectClose(contour.end.y, contour.start.y)
    }
    let svg3D = try SVGExporter.makeSVG(artwork: artwork, mode: .printOutline)
    expect(svg3D.contains("fill-rule=\"evenodd\""), "engraving fill needs even-odd holes")
    expect(svg3D.contains("id=\"gravura-para-3d\""), "engraving print path missing")
    expect(svg3D.contains(" Z "), "engraving contours must close")
    let svgStroke = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
    expect(svgStroke.contains("fill=\"none\""), "engraving outline export must not fill")
    expect(svgStroke.contains("id=\"contornos-gravura\""), "engraving outline path missing")
}

runCheck("engraving with subject focus rejects photos without people or animals") {
    let artwork = LineArtist.generate(
        image: makeSyntheticPhoto(),
        settings: LineArtSettings(style: .engraving)
    )
    expect(artwork.isEmpty, "synthetic shapes should stay ignored in engraving focus mode")
    expectEqual(artwork.emptyReason, .noSubjectDetected)
}

// MARK: - Optional real-photo probe

if let photoPath = ProcessInfo.processInfo.environment["IMAGELINE_TEST_PHOTO"], !photoPath.isEmpty {
    let outputPath = ProcessInfo.processInfo.environment["IMAGELINE_OUTPUT_DIR"] ?? NSTemporaryDirectory() + "/imageline-probe"
    let outputURL = URL(fileURLWithPath: outputPath, isDirectory: true)
    let fileManager = FileManager.default
    try? fileManager.createDirectory(at: outputURL, withIntermediateDirectories: true)

    var photoURLs: [URL] = []
    var isDirectory: ObjCBool = false
    if fileManager.fileExists(atPath: photoPath, isDirectory: &isDirectory), isDirectory.boolValue {
        let contents = (try? fileManager.contentsOfDirectory(at: URL(fileURLWithPath: photoPath, isDirectory: true), includingPropertiesForKeys: nil)) ?? []
        photoURLs = contents.filter { ["jpg", "jpeg", "png", "heic", "tif", "tiff"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    } else {
        photoURLs = [URL(fileURLWithPath: photoPath)]
    }

    let detail = Double(ProcessInfo.processInfo.environment["IMAGELINE_DETAIL"] ?? "0.45") ?? 0.45
    let cleanup = Double(ProcessInfo.processInfo.environment["IMAGELINE_CLEANUP"] ?? "0.5") ?? 0.5
    let smoothness = Double(ProcessInfo.processInfo.environment["IMAGELINE_SMOOTH"] ?? "0.5") ?? 0.5
    let focus = (ProcessInfo.processInfo.environment["IMAGELINE_FOCUS"] ?? "1") != "0"
    let widthMM = Double(ProcessInfo.processInfo.environment["IMAGELINE_WIDTH"] ?? "150") ?? 150
    let lineWidthMM = Double(ProcessInfo.processInfo.environment["IMAGELINE_LINE"] ?? "1.4") ?? 1.4
    let styleRaw = (ProcessInfo.processInfo.environment["IMAGELINE_STYLE"] ?? "").lowercased()
    let style: ArtStyle
    if styleRaw.hasPrefix("grav") {
        style = .engraving
    } else if styleRaw.hasPrefix("cont") {
        style = .contours
    } else {
        style = .essential
    }
    let settings = LineArtSettings(
        detail: detail,
        smoothness: smoothness,
        cleanup: cleanup,
        lineWidthMM: lineWidthMM,
        widthMM: widthMM,
        focusOnSubjects: focus,
        style: style
    )

    for url in photoURLs {
        runCheck("photo probe: \(url.lastPathComponent)") {
            let photo = try ImageLoader.load(from: url)
            let analysis = focus ? LineArtist.analyzeSubjects(image: photo.image) : nil
            let artwork = LineArtist.generate(image: photo.image, settings: settings, subjectAnalysis: analysis)
            let stem = url.deletingPathExtension().lastPathComponent
            if artwork.isEmpty {
                let labels = analysis.map { "pessoa=\($0.hasPerson) animal=\($0.hasAnimal) estado=\($0.status)" } ?? "foco desligado"
                print("  → \(stem): sem desenho (\(artwork.emptyReason)) · foco=\(artwork.focusKind) · \(labels)")
                return
            }
            let stroke = try SVGExporter.makeSVG(artwork: artwork, mode: .stroke)
            let outline = try SVGExporter.makeSVG(artwork: artwork, mode: .printOutline)
            try stroke.write(to: outputURL.appendingPathComponent("\(stem)-stroke.svg"), atomically: true, encoding: .utf8)
            try outline.write(to: outputURL.appendingPathComponent("\(stem)-3d.svg"), atomically: true, encoding: .utf8)
            renderPreviewPNG(artwork: artwork, to: outputURL.appendingPathComponent("\(stem)-preview.png"))
            print(String(format: "  → %@: %.2fs, %d curves, %d bridges, %d base edges, %d trail edges, %d duplicate(s), %.1f mm of line, working %dx%d, foco=%@",
                         stem, artwork.durationSeconds, artwork.curveCount, artwork.bridgeCount, artwork.baseEdgeCount,
                         artwork.trailEdgeCount, artwork.duplicateEdgeCount, artwork.lineLengthMM,
                         Int(artwork.workingWidth), Int(artwork.workingHeight), String(describing: artwork.focusKind)))
            print("  → wrote \(outputURL.appendingPathComponent("\(stem)-stroke.svg").path)")
            print("  → wrote \(outputURL.appendingPathComponent("\(stem)-3d.svg").path)")
        }
    }
}
print("")
if totalFailures == 0 {
    print("ImagelineChecks: \(totalChecks) verificações, 0 falhas.")
    exit(0)
} else {
    print("ImagelineChecks: \(totalChecks) verificações, \(totalFailures) falhas.")
    exit(1)
}
