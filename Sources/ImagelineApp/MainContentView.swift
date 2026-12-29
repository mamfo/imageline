import AppKit

// MARK: - Main content container

final class MainContentView: FlippedView {
    private let model: AppModel
    private let headerView: MainHeaderView
    private let emptyStateView: EmptyStateView
    private let previewView: PreviewView
    private static let headerHeight: CGFloat = 108

    init(model: AppModel) {
        self.model = model
        self.headerView = MainHeaderView(model: model)
        self.emptyStateView = EmptyStateView(model: model)
        self.previewView = PreviewView(model: model)
        super.init(frame: .zero)

        addSubview(headerView)
        addSubview(emptyStateView)
        addSubview(previewView)
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        headerView.refresh()
        if model.hasPhoto {
            emptyStateView.isHidden = true
            previewView.isHidden = false
            previewView.refresh()
        } else {
            emptyStateView.isHidden = false
            previewView.isHidden = true
            emptyStateView.refresh()
        }
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.paper.setFill()
        bounds.fill()
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height
        headerView.frame = NSRect(x: 0, y: 0, width: width, height: Self.headerHeight)
        let contentRect = NSRect(x: 0, y: Self.headerHeight, width: width, height: max(0, height - Self.headerHeight))
        emptyStateView.frame = contentRect
        previewView.frame = contentRect
        headerView.needsLayout = true
        previewView.needsLayout = true
        emptyStateView.needsLayout = true
    }
}

// MARK: - Header

private final class MainHeaderView: FlippedView {
    private let model: AppModel
    private let titleLabel = makeLabel(
        "A sua fotografia, numa só linha.",
        font: serifFont(27, weight: .semibold),
        color: Palette.ink
    )
    private let subtitleLabel = makeLabel("", font: uiFont(12.5, weight: .medium), color: Palette.secondaryInk)
    private let toggle = ViewToggleView()

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(toggle)
        toggle.onChange = { [weak model] showOriginal in
            model?.setShowOriginal(showOriginal)
        }
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        if let photo = model.photo {
            subtitleLabel.stringValue = "\(photo.displayName)  ·  \(photo.sourceWidth) × \(photo.sourceHeight) px"
        } else {
            subtitleLabel.stringValue = "Importe uma fotografia para começar."
        }
        toggle.isHidden = !model.hasPhoto
        toggle.showOriginal = model.showOriginal
        needsLayout = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        // Let the view toggle receive its own clicks; everything else in the
        // header is a drag handle for moving the window.
        if !toggle.isHidden {
            let togglePoint = toggle.convert(point, from: superview)
            if toggle.bounds.contains(togglePoint) {
                return toggle
            }
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let toggleVisible = !toggle.isHidden
        let toggleSpace: CGFloat = toggleVisible ? ViewToggleView.width + 16 : 0
        titleLabel.frame = NSRect(x: 30, y: 43, width: max(120, width - 60 - toggleSpace), height: 38)
        subtitleLabel.frame = NSRect(x: 30, y: 82, width: max(120, width - 60 - toggleSpace), height: 18)
        toggle.frame = NSRect(x: width - 30 - ViewToggleView.width, y: 46, width: ViewToggleView.width, height: ViewToggleView.height)
    }
}

// MARK: - Empty state

final class EmptyStateView: FlippedView {
    private let model: AppModel
    private let hero = HeroIllustrationView()
    private let titleLabel = makeLabel(
        "Comece com uma fotografia.",
        font: serifFont(31, weight: .semibold),
        color: Palette.ink,
        alignment: .center
    )
    private let bodyLabel = makeWrappedLabel(
        "Transformamos a sua fotografia num único traço contínuo, sem linhas soltas — pronto a exportar e a imprimir em 3D.",
        font: uiFont(14),
        color: Palette.secondaryInk,
        alignment: .center,
        lineSpacing: 3.5
    )
    private let chooseButton: DesignButton
    private let hintLabel = makeLabel(
        "ou arraste um ficheiro para aqui",
        font: uiFont(12.5, weight: .medium),
        color: Palette.secondaryInk
    )
    private let pills: [InfoPillView] = {
        let configurations: [(String, String)] = [
            ("photo", "JPG · PNG · HEIC"),
            ("scribble", "Um só traço"),
            ("link", "Zero linhas soltas"),
            ("cube", "Pronto para 3D")
        ]
        return configurations.map { icon, text in
            let pill = InfoPillView()
            pill.configure(icon: icon, text: text)
            return pill
        }
    }()

    init(model: AppModel) {
        self.model = model
        self.chooseButton = DesignButton(
            title: "Escolher fotografia",
            icon: "photo.on.rectangle",
            style: .dark,
            fontSize: 14,
            onClick: {}
        )
        super.init(frame: .zero)
        chooseButton.onClick = { [weak model] in model?.choosePhoto() }
        chooseButton.toolTip = "Abrir uma fotografia (⌘O)"

        addSubview(hero)
        addSubview(titleLabel)
        addSubview(bodyLabel)
        addSubview(chooseButton)
        addSubview(hintLabel)
        for pill in pills {
            addSubview(pill)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        needsLayout = true
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.paper.setFill()
        bounds.fill()
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height
        let centerX = bounds.midX
        let compact = height < 650

        let bodyWidth = min(480, max(240, width - 80))
        let bodyHeight = textHeight(
            bodyLabel.stringValue,
            font: uiFont(14),
            width: bodyWidth,
            lineSpacing: 3.5
        )
        let titleHeight = singleLineHeight(serifFont(31, weight: .semibold)) + 4
        let heroHeight = min(300, max(196, height * (compact ? 0.33 : 0.38)))
        let heroWidth = heroHeight * (360.0 / 300.0)
        let gapHero: CGFloat = compact ? 14 : 24
        let gapBody: CGFloat = compact ? 7 : 10
        let gapCTA: CGFloat = compact ? 16 : 24
        let gapPills: CGFloat = compact ? 14 : 24
        let buttonHeight: CGFloat = compact ? 44 : 46
        let pillHeight = InfoPillView.height

        let totalHeight = heroHeight + gapHero + titleHeight + gapBody + bodyHeight + 3
            + gapCTA + buttonHeight + gapPills + pillHeight
        var y = max(6, floor((height - totalHeight) / 2) - 2)

        hero.frame = NSRect(x: floor(centerX - heroWidth / 2), y: floor(y), width: floor(heroWidth), height: floor(heroHeight))
        y += heroHeight + gapHero

        let titleWidth = min(width - 40, textWidth(titleLabel.stringValue, font: serifFont(31, weight: .semibold)) + 8)
        titleLabel.frame = NSRect(x: floor(centerX - titleWidth / 2), y: y, width: titleWidth, height: titleHeight)
        y += titleHeight + gapBody

        bodyLabel.frame = NSRect(x: floor(centerX - bodyWidth / 2), y: y, width: bodyWidth, height: bodyHeight + 3)
        y += bodyHeight + 3 + gapCTA

        let buttonFont = uiFont(14, weight: .semibold)
        let buttonWidth = textWidth("Escolher fotografia", font: buttonFont) + 16 + 7 + 40
        let hintFont = uiFont(12.5, weight: .medium)
        let hintWidth = textWidth(hintLabel.stringValue, font: hintFont) + 2
        let rowWidth = buttonWidth + 14 + hintWidth
        let rowX = max(16, floor(centerX - rowWidth / 2))
        chooseButton.frame = NSRect(x: rowX, y: y, width: buttonWidth, height: buttonHeight)
        let hintHeight = singleLineHeight(hintFont) + 1
        hintLabel.frame = NSRect(
            x: rowX + buttonWidth + 14,
            y: y + (buttonHeight - hintHeight) / 2,
            width: hintWidth + 2,
            height: hintHeight
        )
        y += buttonHeight + gapPills

        let pillWidths = pills.map { $0.fittingWidth() }
        let pillsTotal = pillWidths.reduce(0, +) + CGFloat(max(0, pills.count - 1)) * 8
        var pillX = floor(centerX - pillsTotal / 2)
        for (index, pill) in pills.enumerated() {
            pill.frame = NSRect(x: pillX, y: y, width: pillWidths[index], height: pillHeight)
            pillX += pillWidths[index] + 8
        }
    }
}

// MARK: - Hero illustration

final class HeroIllustrationView: FlippedView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 10, bounds.height > 10, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: bounds.width / 360.0, y: bounds.height / 300.0)

        // Decorative dashed ring.
        let ring = NSBezierPath(ovalIn: NSRect(x: -147, y: -147, width: 294, height: 294))
        ring.lineWidth = 1
        ring.setLineDash([3, 6], count: 2, phase: 0)
        Palette.secondaryInk.withAlphaComponent(0.18).setStroke()
        ring.stroke()

        // Back card: the original photograph.
        drawRotatedCard(center: CGPoint(x: 68, y: 4), size: CGSize(width: 184, height: 226), angle: 8, radius: 15) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: 15, yRadius: 15)
            let gradient = NSGradient(colors: [NSColor(hex: 0xEBD9C6), NSColor(hex: 0xD7BFA7)])
            gradient?.draw(in: path, angle: 50)

            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            // Simple photo pictogram: sun and mountains.
            NSColor.white.withAlphaComponent(0.5).setFill()
            NSBezierPath(ovalIn: NSRect(x: 34, y: 34, width: 36, height: 36)).fill()
            let mountains = NSBezierPath()
            mountains.move(to: NSPoint(x: 10, y: 214))
            mountains.line(to: NSPoint(x: 70, y: 118))
            mountains.line(to: NSPoint(x: 108, y: 164))
            mountains.line(to: NSPoint(x: 142, y: 126))
            mountains.line(to: NSPoint(x: 184, y: 198))
            mountains.line(to: NSPoint(x: 184, y: 232))
            mountains.line(to: NSPoint(x: 10, y: 232))
            mountains.close()
            NSColor.white.withAlphaComponent(0.3).setFill()
            mountains.fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // Middle sheet, turned the other way.
        drawRotatedCard(center: CGPoint(x: -48, y: 6), size: CGSize(width: 198, height: 238), angle: -7, radius: 15) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: 15, yRadius: 15)
            Palette.sheet.withAlphaComponent(0.97).setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.05).setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        // Front sheet: one continuous line.
        let frontRect = NSRect(x: -112, y: -132, width: 224, height: 264)
        let frontPath = NSBezierPath(roundedRect: frontRect, xRadius: 17, yRadius: 17)

        NSGraphicsContext.saveGraphicsState()
        let sheetShadow = NSShadow()
        sheetShadow.shadowColor = NSColor.black.withAlphaComponent(0.17)
        sheetShadow.shadowBlurRadius = 22
        sheetShadow.shadowOffset = NSSize(width: 0, height: -12)
        sheetShadow.set()
        Palette.sheet.setFill()
        frontPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.black.withAlphaComponent(0.06).setStroke()
        frontPath.lineWidth = 1
        frontPath.stroke()

        let mark = singleLineMarkPath(in: NSRect(x: -72, y: -88, width: 144, height: 144))
        mark.lineWidth = 2.3
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        Palette.ink.setStroke()
        mark.stroke()

        // Footer inside the front sheet.
        Palette.moss.setFill()
        NSBezierPath(ovalIn: NSRect(x: -94, y: 104, width: 6, height: 6)).fill()
        let footerFont = uiFont(10.5, weight: .semibold)
        ("1 linha · 0 soltas" as NSString).draw(
            at: NSPoint(x: -83, y: 101),
            withAttributes: [.font: footerFont, .foregroundColor: Palette.secondaryInk]
        )

        // Floating physical-size tag.
        let tagRect = NSRect(x: 44, y: 97, width: 122, height: 28)
        let tagPath = NSBezierPath(roundedRect: tagRect, xRadius: 14, yRadius: 14)
        NSGraphicsContext.saveGraphicsState()
        let tagShadow = NSShadow()
        tagShadow.shadowColor = NSColor.black.withAlphaComponent(0.10)
        tagShadow.shadowBlurRadius = 9
        tagShadow.shadowOffset = NSSize(width: 0, height: -4)
        tagShadow.set()
        Palette.sheet.setFill()
        tagPath.fill()
        NSGraphicsContext.restoreGraphicsState()
        Palette.hairline.setStroke()
        tagPath.lineWidth = 1
        tagPath.stroke()

        drawSymbol("cube", in: NSRect(x: 55, y: 104, width: 14, height: 14), pointSize: 10.5, weight: .semibold, color: Palette.ink)
        ("150 × 190 mm" as NSString).draw(
            at: NSPoint(x: 74, y: 104),
            withAttributes: [.font: digitFont(11, weight: .semibold), .foregroundColor: Palette.ink]
        )

        // Small accent dots.
        Palette.accent.setFill()
        NSBezierPath(ovalIn: NSRect(x: -133, y: -113, width: 10, height: 10)).fill()

        let badgeRect = NSRect(x: 124, y: -101, width: 17, height: 17)
        Palette.sheet.setFill()
        NSBezierPath(ovalIn: badgeRect).fill()
        Palette.accent.setStroke()
        let badge = NSBezierPath(ovalIn: badgeRect.insetBy(dx: 1.1, dy: 1.1))
        badge.lineWidth = 2.2
        badge.stroke()

        context.restoreGState()
    }

    private func drawRotatedCard(
        center: CGPoint,
        size: CGSize,
        angle: CGFloat,
        radius: CGFloat,
        draw: (NSRect) -> Void
    ) {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: center.x, yBy: center.y)
        transform.rotate(byDegrees: angle)
        transform.translateX(by: -size.width / 2, yBy: -size.height / 2)
        transform.concat()

        let rect = NSRect(origin: .zero, size: size)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.08)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.set()
        draw(rect)
        NSGraphicsContext.restoreGraphicsState()
    }
}
