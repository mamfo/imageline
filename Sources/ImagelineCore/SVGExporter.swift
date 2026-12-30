import Foundation
import CoreGraphics

public enum SVGExportMode: Sendable {
    /// Open centreline: a single path with one `M` command. Useful for
    /// pen plotters, further editing, or CAD tools that expand strokes.
    case stroke
    /// The same centreline expanded into a filled outline in one compound
    /// path. This is the file to use for extrusion / 3D printing.
    case printOutline
}

public enum SVGExportError: LocalizedError {
    case emptyArtwork
    case outlineUnavailable

    public var errorDescription: String? {
        switch self {
        case .emptyArtwork:
            return "Ainda não há linhas para exportar."
        case .outlineUnavailable:
            return "Não foi possível gerar o contorno preenchido."
        }
    }
}

public enum SVGExporter {

    public static let inkHex = "#1D1B18"

    /// Builds an SVG whose user unit is one millimetre.
    public static func makeSVG(artwork: LineArtwork, mode: SVGExportMode) throws -> String {
        guard !artwork.isEmpty else { throw SVGExportError.emptyArtwork }
        let settings = artwork.settingsUsed
        let scaleX = settings.widthMM / artwork.workingWidth
        let scaleY = artwork.pieceHeightMM / artwork.workingHeight
        let totalWidth = artwork.sheetWidthMM
        let totalHeight = artwork.sheetHeightMM

        func toMillimetres(_ point: Vec2) -> Vec2 {
            Vec2(x: settings.marginMM + point.x * scaleX, y: settings.marginMM + point.y * scaleY)
        }

        let widthString = format(totalWidth)
        let heightString = format(totalHeight)
        let header = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(widthString)mm" height="\(heightString)mm" viewBox="0 0 \(widthString) \(heightString)" shape-rendering="geometricPrecision">
        """

        var lines: [String] = [header]
        if artwork.style == .engraving {
            let loops = artwork.engravingContours.map { $0.mapped(toMillimetres) }
            let data = closedLoopsPathData(loops)
            guard !data.isEmpty else { throw SVGExportError.outlineUnavailable }
            switch mode {
            case .stroke:
                lines.append("  <title>Imageline — contornos da gravura</title>")
                lines.append("  <desc>Contornos vetoriais da gravura preto e branco, sem preenchimento. \(widthString) × \(heightString) mm.</desc>")
                lines.append("  <path id=\"contornos-gravura\" d=\"\(data)\" fill=\"none\" stroke=\"\(inkHex)\" stroke-width=\"0.25\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
            case .printOutline:
                lines.append("  <title>Imageline — gravura para impressão 3D</title>")
                lines.append("  <desc>Gravura preto e branco em formas fechadas, pronta a extrudar. \(widthString) × \(heightString) mm, linha de \(format(settings.lineWidthMM)) mm.</desc>")
                lines.append("  <path id=\"gravura-para-3d\" d=\"\(data)\" fill=\"\(inkHex)\" fill-rule=\"evenodd\"/>")
            }
            lines.append("</svg>")
            return lines.joined(separator: "\n") + "\n"
        }
        switch mode {
        case .stroke:
            let mmPath = artwork.path.mapped(toMillimetres)
            let data = strokePathData(mmPath)
            lines.append("  <title>Imageline — uma linha contínua</title>")
            lines.append("  <desc>Um único caminho contínuo, sem linhas soltas. \(format(artwork.lineLengthMM / 10)) cm de traço, \(widthString) × \(heightString) mm.</desc>")
            lines.append("  <path id=\"linha-continua\" d=\"\(data)\" fill=\"none\" stroke=\"\(inkHex)\" stroke-width=\"\(format(settings.lineWidthMM))\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>")
        case .printOutline:
            let mmPath = artwork.path.mapped(toMillimetres)
            let cgPath = makeCGPath(mmPath)
            let stroked = cgPath.copy(
                strokingWithWidth: CGFloat(settings.lineWidthMM),
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 10
            )
            // A continuous line can touch and cross itself. Stroking returns
            // one self-overlapping outline, so resolve it with CoreGraphics'
            // path booleans into a clean, non-overlapping filled region.
            let outline = stroked.normalized(using: .winding)
            guard !outline.isEmpty else { throw SVGExportError.outlineUnavailable }
            let data = outlinePathData(outline)
            guard !data.isEmpty else { throw SVGExportError.outlineUnavailable }
            lines.append("  <title>Imageline — contorno para impressão 3D</title>")
            lines.append("  <desc>Contorno preenchido de um único traço contínuo, sem linhas soltas. Pronto a extrudar. \(widthString) × \(heightString) mm, linha de \(format(settings.lineWidthMM)) mm.</desc>")
            lines.append("  <path id=\"contorno-para-3d\" d=\"\(data)\" fill=\"\(inkHex)\" fill-rule=\"nonzero\"/>")
        }
        lines.append("</svg>")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Writes the SVG atomically to disk.
    public static func write(artwork: LineArtwork, mode: SVGExportMode, to url: URL) throws {
        let svg = try makeSVG(artwork: artwork, mode: mode)
        try svg.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Path data

    static func strokePathData(_ path: LinePath) -> String {
        var parts: [String] = []
        parts.reserveCapacity(path.segments.count * 4 + 1)
        parts.append("M \(xy(path.start))")
        for segment in path.segments {
            switch segment {
            case .line(let to):
                parts.append("L \(xy(to))")
            case .cubic(let to, let c1, let c2):
                parts.append("C \(xy(c1)) \(xy(c2)) \(xy(to))")
            }
        }
        return parts.joined(separator: " ")
    }

    static func closedLoopsPathData(_ loops: [LinePath]) -> String {
        var parts: [String] = []
        for loop in loops {
            guard !loop.segments.isEmpty else { continue }
            parts.append("M \(xy(loop.start))")
            for segment in loop.segments {
                switch segment {
                case .line(let to):
                    parts.append("L \(xy(to))")
                case .cubic(let to, let c1, let c2):
                    parts.append("C \(xy(c1)) \(xy(c2)) \(xy(to))")
                }
            }
            parts.append("Z")
        }
        return parts.joined(separator: " ")
    }

    private static func makeCGPath(_ path: LinePath) -> CGPath {
        let result = CGMutablePath()
        result.move(to: path.start.cgPoint)
        for segment in path.segments {
            switch segment {
            case .line(let to):
                result.addLine(to: to.cgPoint)
            case .cubic(let to, let c1, let c2):
                result.addCurve(to: to.cgPoint, control1: c1.cgPoint, control2: c2.cgPoint)
            }
        }
        return result
    }

    static func outlinePathData(_ path: CGPath) -> String {
        var parts: [String] = []
        path.applyWithBlock { elementPointer in
            let element = elementPointer.pointee
            let points = element.points
            switch element.type {
            case .moveToPoint:
                parts.append("M \(xy(points[0]))")
            case .addLineToPoint:
                parts.append("L \(xy(points[0]))")
            case .addQuadCurveToPoint:
                parts.append("Q \(xy(points[0])) \(xy(points[1]))")
            case .addCurveToPoint:
                parts.append("C \(xy(points[0])) \(xy(points[1])) \(xy(points[2]))")
            case .closeSubpath:
                parts.append("Z")
            @unknown default:
                break
            }
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Number formatting

    private static func xy(_ point: Vec2) -> String {
        "\(format(point.x)) \(format(point.y))"
    }

    private static func xy(_ point: CGPoint) -> String {
        "\(format(Double(point.x))) \(format(Double(point.y)))"
    }

    /// Fixed three-decimal precision in millimetres, with trailing zeros
    /// removed. Always uses a dot so SVG parsers and CAD tools agree.
    static func format(_ value: Double) -> String {
        let rounded = (value * 1000.0).rounded() / 1000.0
        if abs(rounded) < 0.0005 { return "0" }
        var text = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
