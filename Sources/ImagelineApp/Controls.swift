import AppKit
import ImagelineCore

// MARK: - Design button

/// Fully custom-drawn button used throughout the app. Two layouts are
/// supported: a compact icon + centred label, and the taller export card with
/// icon tile, title, subtitle and trailing arrow.
final class DesignButton: NSButton {
    enum Style {
        case accent
        case secondary
        case dark
        case quiet
        case ghost
    }

    var onClick: (() -> Void)?

    private let style: Style
    private var titleText: String
    private var subtitleText: String?
    private let leadingSymbol: String?
    private let trailingSymbol: String?
    private let exportLayout: Bool
    private let fontSize: CGFloat

    private var hovering = false
    private var pressed = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override var isEnabled: Bool {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    init(
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        trailingIcon: String? = nil,
        style: Style,
        fontSize: CGFloat = 13,
        exportLayout: Bool = false,
        onClick: @escaping () -> Void
    ) {
        self.style = style
        self.titleText = title
        self.subtitleText = subtitle
        self.leadingSymbol = icon
        self.trailingSymbol = trailingIcon
        self.exportLayout = exportLayout
        self.fontSize = fontSize
        self.onClick = onClick
        super.init(frame: .zero)

        self.title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(handleClick)
        focusRingType = .none
        setAccessibilityRole(.button)
        setAccessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleClick() {
        guard isEnabled else { return }
        onClick?()
    }

    func updateTexts(title: String, subtitle: String?) {
        guard title != titleText || subtitle != subtitleText else { return }
        titleText = title
        subtitleText = subtitle
        setAccessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
        needsDisplay = true
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        if pressed != flag {
            pressed = flag
            needsDisplay = true
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        pressed = false
        needsDisplay = true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: isEnabled ? .pointingHand : .arrow)
    }

    private struct Appearance {
        let background: NSColor
        let border: NSColor
        let title: NSColor
        let subtitle: NSColor
        let icon: NSColor
        let iconBackground: NSColor
    }

    private func appearance() -> Appearance {
        let background: NSColor
        let border: NSColor
        let title: NSColor
        let subtitle: NSColor
        let icon: NSColor
        let iconBackground: NSColor

        switch style {
        case .accent:
            background = (hovering || pressed) ? Palette.accentDark : Palette.accent
            border = .clear
            title = .white
            subtitle = NSColor.white.withAlphaComponent(0.82)
            icon = .white
            iconBackground = NSColor.white.withAlphaComponent(0.17)
        case .secondary:
            background = pressed ? NSColor(hex: 0xEFE9DF) : (hovering ? .white : Palette.sheet)
            border = (hovering || pressed) ? Palette.ink.withAlphaComponent(0.28) : Palette.hairline
            title = Palette.ink
            subtitle = Palette.secondaryInk
            icon = Palette.ink
            iconBackground = Palette.ink.withAlphaComponent(0.055)
        case .dark:
            background = pressed ? .black : (hovering ? Palette.inkHover : Palette.ink)
            border = .clear
            title = .white
            subtitle = NSColor.white.withAlphaComponent(0.8)
            icon = .white
            iconBackground = NSColor.white.withAlphaComponent(0.16)
        case .quiet:
            let base: CGFloat = pressed ? 0.14 : (hovering ? 0.10 : 0.055)
            background = Palette.ink.withAlphaComponent(base)
            border = .clear
            title = Palette.ink
            subtitle = Palette.secondaryInk
            icon = Palette.ink
            iconBackground = .clear
        case .ghost:
            let base: CGFloat = pressed ? 0.09 : (hovering ? 0.055 : 0.0)
            background = Palette.ink.withAlphaComponent(base)
            border = .clear
            title = Palette.secondaryInk
            subtitle = Palette.secondaryInk
            icon = Palette.secondaryInk
            iconBackground = .clear
        }

        guard isEnabled else {
            let dim: CGFloat = 0.42
            return Appearance(
                background: background.withAlphaComponent(background.alphaComponent * dim),
                border: border.withAlphaComponent(border.alphaComponent * dim),
                title: title.withAlphaComponent(dim),
                subtitle: subtitle.withAlphaComponent(dim),
                icon: icon.withAlphaComponent(dim),
                iconBackground: iconBackground.withAlphaComponent(iconBackground.alphaComponent * dim)
            )
        }
        return Appearance(
            background: background,
            border: border,
            title: title,
            subtitle: subtitle,
            icon: icon,
            iconBackground: iconBackground
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        let colors = appearance()
        let radius: CGFloat = exportLayout ? 14 : min(13, bounds.height / 2)
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: radius,
            yRadius: radius
        )
        colors.background.setFill()
        path.fill()
        if colors.border.alphaComponent > 0.001 {
            colors.border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        if exportLayout {
            drawExportContent(colors)
        } else {
            drawSimpleContent(colors)
        }
    }

    private func drawSimpleContent(_ colors: Appearance) {
        let font = uiFont(fontSize, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colors.title]
        let measured = (titleText as NSString).size(withAttributes: attributes)
        let iconBox: CGFloat = leadingSymbol == nil ? 0 : 16
        let gap: CGFloat = leadingSymbol == nil ? 0 : 7
        let total = iconBox + gap + measured.width
        let startX = floor((bounds.width - total) / 2)

        if let leadingSymbol {
            let iconRect = NSRect(x: startX, y: (bounds.height - 16) / 2, width: 16, height: 16)
            drawSymbol(leadingSymbol, in: iconRect, pointSize: fontSize + 0.5, weight: .semibold, color: colors.icon)
        }
        let textRect = NSRect(
            x: startX + iconBox + gap,
            y: (bounds.height - measured.height) / 2,
            width: measured.width + 2,
            height: measured.height
        )
        (titleText as NSString).draw(in: textRect, withAttributes: attributes)
    }

    private func drawExportContent(_ colors: Appearance) {
        let height = bounds.height
        let tile = NSRect(x: 11, y: (height - 32) / 2, width: 32, height: 32)
        if colors.iconBackground.alphaComponent > 0.001 {
            colors.iconBackground.setFill()
            NSBezierPath(roundedRect: tile, xRadius: 9, yRadius: 9).fill()
        }
        if let leadingSymbol {
            drawSymbol(leadingSymbol, in: tile, pointSize: 14, weight: .semibold, color: colors.icon)
        }

        let textX: CGFloat = 54
        let titleFont = uiFont(13, weight: .semibold)
        let subtitleFont = uiFont(10.5, weight: .medium)
        let titleHeight = singleLineHeight(titleFont)
        let subtitleHeight = singleLineHeight(subtitleFont)
        let textWidth = max(10, bounds.width - textX - 36)

        if let subtitleText {
            let spacing: CGFloat = 1.5
            let total = titleHeight + spacing + subtitleHeight
            let top = (height - total) / 2
            drawText(titleText, in: NSRect(x: textX, y: top, width: textWidth, height: titleHeight), font: titleFont, color: colors.title)
            drawText(
                subtitleText,
                in: NSRect(x: textX, y: top + titleHeight + spacing, width: textWidth, height: subtitleHeight),
                font: subtitleFont,
                color: colors.subtitle
            )
        } else {
            let top = (height - titleHeight) / 2
            drawText(titleText, in: NSRect(x: textX, y: top, width: textWidth, height: titleHeight), font: titleFont, color: colors.title)
        }

        if let trailingSymbol {
            let arrowRect = NSRect(x: bounds.width - 28, y: (height - 16) / 2, width: 17, height: 16)
            drawSymbol(trailingSymbol, in: arrowRect, pointSize: 11.5, weight: .bold, color: colors.icon)
        }
    }
}

// MARK: - Slider row

final class LabeledSliderView: FlippedView {
    static let height: CGFloat = 40

    private let titleLabel: NSTextField
    private let valueLabel: NSTextField
    private let slider = NSSlider()
    private let range: ClosedRange<Double>
    private let step: Double
    private let onChange: (Double) -> Void

    init(title: String, range: ClosedRange<Double>, step: Double, onChange: @escaping (Double) -> Void) {
        self.range = range
        self.step = step
        self.onChange = onChange
        self.titleLabel = makeLabel(title, font: uiFont(12.5, weight: .medium), color: Palette.ink)
        self.valueLabel = makeLabel("", font: digitFont(11.5, weight: .semibold), color: Palette.secondaryInk, alignment: .right)
        super.init(frame: .zero)

        addSubview(titleLabel)
        addSubview(valueLabel)
        addSubview(slider)

        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.isContinuous = true
        slider.controlSize = .small
        slider.sliderType = .linear
        slider.trackFillColor = Palette.accent
        slider.target = self
        slider.action = #selector(sliderChanged)
        slider.isEnabled = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(value: Double, text: String) {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        if abs(slider.doubleValue - clamped) > 1e-9 {
            slider.doubleValue = clamped
        }
        valueLabel.stringValue = text
    }

    override func layout() {
        super.layout()
        let labelHeight = singleLineHeight(uiFont(12.5, weight: .medium)) + 1
        titleLabel.frame = NSRect(x: 0, y: 0, width: max(10, bounds.width - 96), height: labelHeight)
        valueLabel.frame = NSRect(x: max(0, bounds.width - 96), y: -1, width: 96, height: labelHeight + 1)
        slider.frame = NSRect(x: 0, y: labelHeight + 3, width: bounds.width, height: 18)
    }

    @objc private func sliderChanged() {
        let raw = slider.doubleValue
        let snapped = (raw / step).rounded() * step
        let clamped = min(max(snapped, range.lowerBound), range.upperBound)
        if abs(slider.doubleValue - clamped) > 1e-9 {
            slider.doubleValue = clamped
        }
        onChange(clamped)
    }
}

// MARK: - Info pill

final class InfoPillView: FlippedView {
    static let height: CGFloat = 27

    private var iconName: String = "checkmark"
    private var text: String = ""
    private var tint: NSColor = Palette.secondaryInk
    private var pillBackground: NSColor = Palette.sheet.withAlphaComponent(0.72)
    private var pillBorder: NSColor = Palette.hairline

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        icon: String,
        text: String,
        tint: NSColor = Palette.secondaryInk,
        background: NSColor = Palette.sheet.withAlphaComponent(0.72),
        border: NSColor = Palette.hairline
    ) {
        self.iconName = icon
        self.text = text
        self.tint = tint
        self.pillBackground = background
        self.pillBorder = border
        setAccessibilityLabel(text)
        needsDisplay = true
    }

    func fittingWidth() -> CGFloat {
        let width = textWidth(text, font: pillFont)
        return ceil(10 + 14 + 4 + width + 11)
    }

    private var pillFont: NSFont { digitFont(11.5, weight: .semibold) }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: bounds.height / 2,
            yRadius: bounds.height / 2
        )
        pillBackground.setFill()
        path.fill()
        pillBorder.setStroke()
        path.lineWidth = 1
        path.stroke()

        let iconRect = NSRect(x: 9, y: (bounds.height - 14) / 2, width: 14, height: 14)
        drawSymbol(iconName, in: iconRect, pointSize: 11, weight: .semibold, color: tint)

        let font = pillFont
        let height = singleLineHeight(font)
        let rect = NSRect(x: 27, y: (bounds.height - height) / 2, width: bounds.width - 36, height: height)
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: tint])
    }
}

// MARK: - Focus switch

/// Small terracotta switch matching the sliders. Used for the
/// "Apenas pessoas e animais" option.
final class FocusSwitchView: NSControl {
    var isOn: Bool = true {
        didSet {
            if oldValue != isOn {
                needsDisplay = true
            }
        }
    }
    var onChange: ((Bool) -> Void)?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel("Apenas pessoas e animais")
        toolTip = "Quando ativo, o fundo é ignorado e só as pessoas e os animais são desenhados."
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2)
        (isOn ? Palette.accent : Palette.ink.withAlphaComponent(0.16)).setFill()
        path.fill()

        let knobDiameter = bounds.height - 6
        let knobX = isOn ? bounds.width - 3 - knobDiameter : 3
        let knobRect = NSRect(x: knobX, y: 3, width: knobDiameter, height: knobDiameter)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knobRect).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseDown(with event: NSEvent) {
        toggle()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 || event.keyCode == 36 {
            toggle()
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        toggle()
        return true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    private func toggle() {
        isOn.toggle()
        onChange?(isOn)
    }
}

// MARK: - Style picker (Essencial / Gravura)

final class StylePickerView: FlippedView {
    static let height: CGFloat = 34

    var onChange: ((ArtStyle) -> Void)?
    var style: ArtStyle = .essential {
        didSet {
            if oldValue != style {
                needsDisplay = true
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("Estilo do desenho")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let container = NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11)
        Palette.ink.withAlphaComponent(0.065).setFill()
        container.fill()

        let inset: CGFloat = 3
        let segmentWidth = (bounds.width - inset * 2) / 3
        let selectedIndex: Int
        switch style {
        case .essential: selectedIndex = 0
        case .contours: selectedIndex = 1
        case .engraving: selectedIndex = 2
        }
        let selectedRect = NSRect(
            x: inset + segmentWidth * CGFloat(selectedIndex),
            y: inset,
            width: segmentWidth,
            height: bounds.height - inset * 2
        )
        Palette.ink.setFill()
        NSBezierPath(roundedRect: selectedRect, xRadius: 8, yRadius: 8).fill()

        let font = uiFont(11.5, weight: .semibold)
        let lineHeight = singleLineHeight(font)

        func drawSegment(title: String, icon: String, index: Int, selected: Bool) {
            let color = selected ? NSColor.white : Palette.secondaryInk
            let textW = textWidth(title, font: font)
            let total = 12 + 4 + textW
            let originX = inset + segmentWidth * CGFloat(index) + (segmentWidth - total) / 2
            let iconRect = NSRect(x: originX, y: (bounds.height - 13) / 2, width: 12, height: 13)
            drawSymbol(icon, in: iconRect, pointSize: 9.5, weight: .semibold, color: color)
            let textRect = NSRect(x: originX + 16, y: (bounds.height - lineHeight) / 2, width: textW + 2, height: lineHeight)
            (title as NSString).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: color])
        }

        drawSegment(title: "Essencial", icon: "scribble", index: 0, selected: selectedIndex == 0)
        drawSegment(title: "Contornos", icon: "pencil.tip", index: 1, selected: selectedIndex == 1)
        drawSegment(title: "Gravura", icon: "circle.lefthalf.filled", index: 2, selected: selectedIndex == 2)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        let third = bounds.width / 3
        let newStyle: ArtStyle
        if point.x < third {
            newStyle = .essential
        } else if point.x < third * 2 {
            newStyle = .contours
        } else {
            newStyle = .engraving
        }
        if newStyle != style {
            style = newStyle
            onChange?(newStyle)
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

// MARK: - Lines / Original toggle

final class ViewToggleView: FlippedView {
    static let width: CGFloat = 186
    static let height: CGFloat = 34

    var onChange: ((Bool) -> Void)?
    var showOriginal = false {
        didSet {
            if oldValue != showOriginal {
                needsDisplay = true
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.tabGroup)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let container = NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11)
        Palette.ink.withAlphaComponent(0.065).setFill()
        container.fill()

        let inset: CGFloat = 3
        let segmentWidth = (bounds.width - inset * 2) / 2
        let selectedRect = NSRect(
            x: inset + (showOriginal ? segmentWidth : 0),
            y: inset,
            width: segmentWidth,
            height: bounds.height - inset * 2
        )
        Palette.ink.setFill()
        NSBezierPath(roundedRect: selectedRect, xRadius: 8, yRadius: 8).fill()

        let font = uiFont(12, weight: .semibold)
        let lineHeight = singleLineHeight(font)

        func drawSegment(title: String, icon: String, index: Int, selected: Bool) {
            let color = selected ? NSColor.white : Palette.secondaryInk
            let textW = textWidth(title, font: font)
            let total = 13 + 5 + textW
            let originX = inset + segmentWidth * CGFloat(index) + (segmentWidth - total) / 2
            let iconRect = NSRect(x: originX, y: (bounds.height - 14) / 2, width: 13, height: 14)
            drawSymbol(icon, in: iconRect, pointSize: 10.5, weight: .semibold, color: color)
            let textRect = NSRect(x: originX + 18, y: (bounds.height - lineHeight) / 2, width: textW + 2, height: lineHeight)
            (title as NSString).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: color])
        }

        drawSegment(title: "Linhas", icon: "scribble", index: 0, selected: !showOriginal)
        drawSegment(title: "Original", icon: "photo", index: 1, selected: showOriginal)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        let newValue = point.x > bounds.midX
        if newValue != showOriginal {
            showOriginal = newValue
            onChange?(newValue)
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
