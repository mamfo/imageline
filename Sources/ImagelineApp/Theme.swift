import AppKit

// MARK: - Palette

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

enum Palette {
    static let paper = NSColor(hex: 0xEFE9DF)
    static let panel = NSColor(hex: 0xF7F3EC)
    static let sheet = NSColor(hex: 0xFFFDF9)
    static let ink = NSColor(hex: 0x1D1B18)
    static let inkHover = NSColor(hex: 0x2E2B27)
    static let secondaryInk = NSColor(hex: 0x6E665B)
    static let faintInk = NSColor(hex: 0x9B9284)
    static let hairline = NSColor(hex: 0xE0D8CB)
    static let accent = NSColor(hex: 0xD0512F)
    static let accentDark = NSColor(hex: 0xB54325)
    static let accentSoft = NSColor(hex: 0xF6E2D8)
    static let moss = NSColor(hex: 0x357455)
    static let mossSoft = NSColor(hex: 0xE2EFE6)
    static let amber = NSColor(hex: 0xA96A17)
    static let amberSoft = NSColor(hex: 0xF7EBD8)
    static let markAccent = NSColor(hex: 0xF2A37E)
    static let toastCheck = NSColor(hex: 0x8FD0A8)
}

// MARK: - Fonts

func uiFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    NSFont.systemFont(ofSize: size, weight: weight)
}

func digitFont(_ size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
    NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
}

func serifFont(_ size: CGFloat, weight: NSFont.Weight = .semibold) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let descriptor = base.fontDescriptor.withDesign(.serif),
       let font = NSFont(descriptor: descriptor, size: size) {
        return font
    }
    return base
}

// MARK: - Formatting

enum Fmt {
    static let ptPT = Locale(identifier: "pt_PT")

    private static func formatter(decimals: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = ptPT
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = max(0, decimals)
        formatter.usesGroupingSeparator = false
        return formatter
    }

    /// 187.5 -> "187,5"
    static func number(_ value: Double, decimals: Int = 1) -> String {
        formatter(decimals: decimals).string(from: NSNumber(value: value))
            ?? String(format: "%.\(decimals)f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// "1,2 mm"
    static func mm(_ value: Double, decimals: Int = 1) -> String {
        "\(number(value, decimals: decimals)) mm"
    }

    static func dimensions(width: Double, height: Double) -> String {
        let widthDecimals = abs(width.rounded() - width) < 0.01 ? 0 : 1
        return "\(number(width, decimals: widthDecimals)) × \(number(height, decimals: 1)) mm"
    }

    /// "0,92 m" or "47 cm".
    static func lineLength(metres: Double) -> String {
        if metres >= 1 || metres <= 0 {
            return "\(number(metres, decimals: 2)) m"
        }
        return "\(number(metres * 100, decimals: 0)) cm"
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
}

// MARK: - Text and symbol helpers

func makeLabel(
    _ text: String = "",
    font: NSFont,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    lineBreak: NSLineBreakMode = .byTruncatingTail,
    lines: Int = 1
) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = font
    field.textColor = color
    field.alignment = alignment
    field.maximumNumberOfLines = lines
    field.lineBreakMode = lineBreak
    field.cell?.wraps = (lines != 1)
    field.cell?.isScrollable = false
    field.cell?.truncatesLastVisibleLine = (lines == 1)
    field.isSelectable = false
    field.isEditable = false
    field.drawsBackground = false
    field.isBordered = false
    return field
}

/// Label with paragraph line spacing and word wrapping. `lines == 0` means
/// unlimited lines. Caller sets a frame wide enough for the text.
func makeWrappedLabel(
    _ text: String,
    font: NSFont,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    lineSpacing: CGFloat = 2.0
) -> NSTextField {
    let field = makeLabel(text, font: font, color: color, alignment: alignment, lineBreak: .byWordWrapping, lines: 0)
    field.attributedStringValue = wrappedAttributedString(text, font: font, color: color, alignment: alignment, lineSpacing: lineSpacing)
    field.cell?.wraps = true
    field.cell?.isScrollable = false
    field.cell?.truncatesLastVisibleLine = false
    return field
}

func wrappedAttributedString(
    _ text: String,
    font: NSFont,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    lineSpacing: CGFloat = 2.0
) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.lineSpacing = lineSpacing
    paragraph.lineBreakMode = .byWordWrapping
    return NSAttributedString(
        string: text,
        attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
    )
}

func textWidth(_ text: String, font: NSFont) -> CGFloat {
    ceil((text as NSString).size(withAttributes: [.font: font]).width)
}

func singleLineHeight(_ font: NSFont) -> CGFloat {
    ceil(font.ascender - font.descender + font.leading)
}

func textHeight(_ text: String, font: NSFont, width: CGFloat, lineSpacing: CGFloat = 2.0) -> CGFloat {
    let attributed = wrappedAttributedString(text, font: font, color: .black, lineSpacing: lineSpacing)
    let rect = attributed.boundingRect(
        with: NSSize(width: width, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
    return ceil(rect.height)
}

func tintedSymbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight = .semibold, color: NSColor) -> NSImage? {
    let size = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    let tint = NSImage.SymbolConfiguration(paletteColors: [color])
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(size.applying(tint))
}

func drawSymbol(
    _ name: String,
    in rect: NSRect,
    pointSize: CGFloat,
    weight: NSFont.Weight = .semibold,
    color: NSColor,
    fraction: CGFloat = 1.0
) {
    guard let image = tintedSymbol(name, pointSize: pointSize, weight: weight, color: color) else { return }
    let size = image.size
    let target = NSRect(
        x: rect.midX - size.width / 2.0,
        y: rect.midY - size.height / 2.0,
        width: size.width,
        height: size.height
    )
    image.draw(in: target, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: nil)
}

func drawText(
    _ text: String,
    in rect: NSRect,
    font: NSFont,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    lineBreak: NSLineBreakMode = .byTruncatingTail,
    lineSpacing: CGFloat = 0
) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.lineBreakMode = lineBreak
    paragraph.lineSpacing = lineSpacing
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: paragraph
    ]
    if lineBreak == .byWordWrapping {
        // -[NSString drawInRect:withAttributes:] can collapse paragraph text to
        // a single line in flipped views. The attributed-string API with
        // line-fragment options reliably wraps and keeps the requested spacing.
        NSAttributedString(string: text, attributes: attributes).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    } else {
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}

// MARK: - Geometry helpers

/// Brand mark: one looping line in normalised 32 × 32 coordinates, mapped
/// into `rect`. The shape is drawn in flipped coordinates.
func singleLineMarkPath(in rect: NSRect) -> NSBezierPath {
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: rect.minX + x / 32.0 * rect.width, y: rect.minY + y / 32.0 * rect.height)
    }
    let path = NSBezierPath()
    path.move(to: point(5.0, 17.5))
    path.curve(to: point(14.5, 6.5), controlPoint1: point(4.2, 10.2), controlPoint2: point(8.6, 5.4))
    path.curve(to: point(25.6, 13.2), controlPoint1: point(21.8, 7.6), controlPoint2: point(26.4, 9.6))
    path.curve(to: point(14.4, 25.8), controlPoint1: point(24.8, 18.4), controlPoint2: point(21.8, 26.6))
    path.curve(to: point(8.0, 14.4), controlPoint1: point(8.2, 25.1), controlPoint2: point(5.6, 19.4))
    path.curve(to: point(23.0, 20.4), controlPoint1: point(10.8, 8.2), controlPoint2: point(18.2, 11.0))
    path.curve(to: point(18.4, 26.6), controlPoint1: point(25.6, 23.6), controlPoint2: point(22.4, 27.4))
    return path
}

// MARK: - Base views

class FlippedView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
}

class PanelView: FlippedView {
    var fillColor: NSColor = Palette.sheet { didSet { needsDisplay = true } }
    var borderColor: NSColor? = Palette.hairline { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 16 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        if let fill = fillColor as NSColor? {
            fill.setFill()
            path.fill()
        }
        if let borderColor, borderColor.alphaComponent > 0.001 {
            borderColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }
}

// MARK: - Brand

final class BrandMarkView: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds
        let background = NSBezierPath(
            roundedRect: rect,
            xRadius: rect.width * 0.29,
            yRadius: rect.width * 0.29
        )
        Palette.ink.setFill()
        background.fill()

        let inset = rect.width * 0.17
        let mark = singleLineMarkPath(in: rect.insetBy(dx: inset, dy: inset))
        mark.lineWidth = max(1.8, rect.width * 0.075)
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        Palette.markAccent.setStroke()
        mark.stroke()
    }
}
