import AppKit
import ImagelineCore

// MARK: - Sidebar container

final class SidebarView: FlippedView {
    static let width: CGFloat = 344
    private static let headerHeight: CGFloat = 102
    private static let footerHeight: CGFloat = 176
    private static let contentWidth: CGFloat = 304
    private static let contentX: CGFloat = 20

    private let model: AppModel
    private let headerView = SidebarHeaderView()
    private let scrollView = NSScrollView()
    private let documentView = FlippedView()
    private let photoCard = PhotoCardView()
    private let guideCard = GuideCardView()
    private let drawingControls: DrawingControlsView
    private let printControls: PrintControlsView
    private let footerView: ExportFooterView
    private let scrollIndicator = ScrollIndicatorView()
    private var scrollObserver: NSObjectProtocol?

    init(model: AppModel) {
        self.model = model
        self.drawingControls = DrawingControlsView(model: model)
        self.printControls = PrintControlsView(model: model)
        self.footerView = ExportFooterView(model: model)
        super.init(frame: .zero)

        addSubview(headerView)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScrollElasticity = .allowed
        scrollView.horizontalScrollElasticity = .none
        scrollView.documentView = documentView
        addSubview(scrollView)
        addSubview(scrollIndicator)

        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            self?.updateScrollIndicator()
        }

        documentView.addSubview(photoCard)
        documentView.addSubview(guideCard)
        documentView.addSubview(drawingControls)
        documentView.addSubview(printControls)
        addSubview(footerView)

        photoCard.onChoosePhoto = { [weak self] in self?.model.choosePhoto() }
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.panel.setFill()
        bounds.fill()
        Palette.hairline.setFill()
        NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()
    }

    func refresh() {
        photoCard.isHidden = !model.hasPhoto
        drawingControls.isHidden = !model.hasPhoto
        printControls.isHidden = !model.hasPhoto
        guideCard.isHidden = model.hasPhoto

        if let photo = model.photo {
            photoCard.update(photo: photo)
        }
        drawingControls.refresh()
        printControls.refresh()
        footerView.refresh()

        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height
        let contentWidth = Self.contentWidth
        let x = Self.contentX

        headerView.frame = NSRect(x: 0, y: 0, width: width, height: Self.headerHeight)
        footerView.frame = NSRect(x: 0, y: height - Self.footerHeight, width: width, height: Self.footerHeight)
        scrollView.frame = NSRect(
            x: 0,
            y: Self.headerHeight,
            width: width,
            height: max(0, height - Self.headerHeight - Self.footerHeight)
        )

        let guideHeight = GuideCardView.requiredHeight(width: contentWidth)
        var documentHeight: CGFloat

        if model.hasPhoto {
            let photoY: CGFloat = 4
            let photoHeight: CGFloat = 108
            let drawingY = photoY + photoHeight + 18
            let printY = drawingY + DrawingControlsView.height + 18
            photoCard.frame = NSRect(x: x, y: photoY, width: contentWidth, height: photoHeight)
            drawingControls.frame = NSRect(x: x, y: drawingY, width: contentWidth, height: DrawingControlsView.height)
            printControls.frame = NSRect(x: x, y: printY, width: contentWidth, height: PrintControlsView.height)
            documentHeight = printY + PrintControlsView.height + 16
        } else {
            guideCard.frame = NSRect(x: x, y: 4, width: contentWidth, height: guideHeight)
            documentHeight = 4 + guideHeight + 24
        }

        // The document view must be at least as tall as the visible area so
        // the guide card sits at the top instead of sticking to the bottom.
        documentHeight = max(documentHeight, scrollView.contentSize.height)
        documentView.frame = NSRect(x: 0, y: 0, width: width, height: documentHeight)

        headerView.needsLayout = true
        footerView.needsLayout = true
        drawingControls.needsLayout = true
        printControls.needsLayout = true
        photoCard.needsLayout = true
        updateScrollIndicator()
    }

    /// A slim, always-visible thumb whenever the sidebar content is taller
    /// than the available space. macOS hides overlay scrollers by default,
    /// which made a clipped "Espessura da linha" row look like a bug in short
    /// windows.
    private func updateScrollIndicator() {
        let visible = scrollView.frame.height
        let content = documentView.frame.height
        guard visible > 30, content > visible + 1 else {
            scrollIndicator.isHidden = true
            return
        }
        let topInset: CGFloat = 7
        let bottomInset: CGFloat = 7
        let track = visible - topInset - bottomInset
        let thumbHeight = max(34, track * visible / content)
        let maxOffset = max(1, content - visible)
        let offset = min(max(scrollView.contentView.bounds.origin.y, 0), maxOffset)
        let progress = offset / maxOffset
        let y = scrollView.frame.minY + topInset + (track - thumbHeight) * progress
        scrollIndicator.isHidden = false
        scrollIndicator.frame = NSRect(x: bounds.width - 9, y: y, width: 3.5, height: thumbHeight)
    }
}

private final class ScrollIndicatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Palette.ink.withAlphaComponent(0.22).cgColor
        layer?.cornerRadius = 1.75
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

// MARK: - Sidebar header

private final class SidebarHeaderView: FlippedView {
    private let mark = BrandMarkView()
    private let titleLabel = makeLabel("imageline", font: serifFont(25, weight: .semibold), color: Palette.ink)
    private let subtitleLabel = makeLabel("fotografia numa só linha", font: uiFont(10.5, weight: .medium), color: Palette.secondaryInk)
    private let versionLabel = makeLabel(
        "v\(AppVersion.current)",
        font: digitFont(10.5, weight: .medium),
        color: Palette.faintInk,
        alignment: .right
    )

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(mark)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(versionLabel)
        versionLabel.toolTip = "Versão \(AppVersion.current) (build \(AppVersion.build))"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The whole brand header is a drag handle for the borderless window.
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func layout() {
        super.layout()
        mark.frame = NSRect(x: 22, y: 46, width: 38, height: 38)
        titleLabel.frame = NSRect(x: 71, y: 43, width: 190, height: 31)
        subtitleLabel.frame = NSRect(x: 71, y: 76, width: 220, height: 14)
        versionLabel.frame = NSRect(x: bounds.width - 84, y: 51, width: 62, height: 16)
    }
}

// MARK: - Photo card

private final class PhotoCardView: FlippedView {
    var onChoosePhoto: (() -> Void)?

    private let thumbnail = NSView()
    private let nameLabel = makeLabel("", font: uiFont(13.5, weight: .semibold), color: Palette.ink)
    private let dimensionsLabel = makeLabel("", font: digitFont(11.5, weight: .medium), color: Palette.secondaryInk)
    private lazy var changeButton = DesignButton(
        title: "Trocar fotografia",
        icon: "arrow.triangle.2.circlepath",
        style: .quiet,
        fontSize: 11.5,
        onClick: { [weak self] in self?.onChoosePhoto?() }
    )

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        thumbnail.wantsLayer = true
        thumbnail.layer?.cornerRadius = 9
        thumbnail.layer?.masksToBounds = true
        thumbnail.layer?.contentsGravity = .resizeAspectFill
        thumbnail.layer?.backgroundColor = Palette.ink.withAlphaComponent(0.06).cgColor
        addSubview(thumbnail)
        addSubview(nameLabel)
        addSubview(dimensionsLabel)
        addSubview(changeButton)
        changeButton.toolTip = "Escolher outra fotografia (⌘O)"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(photo: LoadedPhoto) {
        thumbnail.layer?.contents = photo.image
        nameLabel.stringValue = photo.displayName
        nameLabel.toolTip = photo.displayName
        dimensionsLabel.stringValue = "\(photo.sourceWidth) × \(photo.sourceHeight) px"
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        Palette.sheet.setFill()
        path.fill()
        Palette.hairline.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func layout() {
        super.layout()
        thumbnail.frame = NSRect(x: 11, y: 13, width: 66, height: 82)
        let textX: CGFloat = 89
        let availableWidth = max(40, bounds.width - textX - 11)
        nameLabel.frame = NSRect(x: textX, y: 14, width: availableWidth, height: 18)
        dimensionsLabel.frame = NSRect(x: textX, y: 35, width: availableWidth, height: 16)
        let buttonWidth = min(availableWidth - 4, textWidth("Trocar fotografia", font: uiFont(11.5, weight: .semibold)) + 16 + 7 + 20)
        changeButton.frame = NSRect(x: textX - 6, y: 62, width: buttonWidth, height: 28)
    }
}

// MARK: - Guide card

private final class GuideCardView: FlippedView {
    private struct Step {
        let title: String
        let detail: String
    }

    private let steps: [Step] = [
        Step(title: "Importe uma fotografia", detail: "JPG, PNG ou HEIC. Arraste o ficheiro para a janela ou use o botão."),
        Step(title: "Escolha o estilo", detail: "Linha essencial, contornos ou gravura preto e branco; ajuste o detalhe, a suavidade e a espessura."),
        Step(title: "Exporte em SVG", detail: "Em traço ou com contorno preenchido, pronto a extrudar.")
    ]

    private let horizontalPadding: CGFloat = 16
    private let topPadding: CGFloat = 16
    private let headerHeight: CGFloat = 14
    private let headerGap: CGFloat = 14
    private let stepSpacing: CGFloat = 13
    private let titleFont = uiFont(12.5, weight: .semibold)
    private let detailFont = uiFont(11, weight: .regular)

    private var detailWidth: CGFloat {
        max(60, bounds.width - horizontalPadding * 2 - 24 - 11)
    }

    private func detailHeight(_ text: String, width: CGFloat) -> CGFloat {
        textHeight(text, font: detailFont, width: width, lineSpacing: 1.5)
    }

    static func requiredHeight(width: CGFloat) -> CGFloat {
        let detailWidth = max(60, width - 32 - 24 - 11)
        let titleHeight = singleLineHeight(uiFont(12.5, weight: .semibold))
        var total: CGFloat = 16 + 14 + 14
        for step in [
            "JPG, PNG ou HEIC. Arraste o ficheiro para a janela ou use o botão.",
            "Linha essencial, contornos ou gravura preto e branco; ajuste o detalhe, a suavidade e a espessura.",
            "Em traço ou com contorno preenchido, pronto a extrudar."
        ] {
            let h = textHeight(step, font: uiFont(11, weight: .regular), width: detailWidth, lineSpacing: 1.5)
            total += titleHeight + 2 + h + 13
        }
        return ceil(total - 13 + 16)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    override func draw(_ dirtyRect: NSRect) {
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        Palette.sheet.setFill()
        panel.fill()
        Palette.hairline.setStroke()
        panel.lineWidth = 1
        panel.stroke()

        let headerAttributes: [NSAttributedString.Key: Any] = [
            .font: uiFont(10.5, weight: .bold),
            .foregroundColor: Palette.secondaryInk,
            .kern: 1.35
        ]
        ("COMO FUNCIONA" as NSString).draw(
            at: NSPoint(x: horizontalPadding, y: topPadding),
            withAttributes: headerAttributes
        )

        var y = topPadding + headerHeight + headerGap
        let titleHeight = singleLineHeight(titleFont)
        for (index, step) in steps.enumerated() {
            let numberRect = NSRect(x: horizontalPadding, y: y, width: 24, height: 24)
            Palette.accentSoft.setFill()
            NSBezierPath(ovalIn: numberRect).fill()
            let numberFont = serifFont(11, weight: .bold)
            let numberHeight = singleLineHeight(numberFont)
            let numberString = "\(index + 1)" as NSString
            let numberWidth = textWidth("\(index + 1)", font: numberFont)
            numberString.draw(
                at: NSPoint(x: numberRect.midX - numberWidth / 2, y: numberRect.midY - numberHeight / 2),
                withAttributes: [.font: numberFont, .foregroundColor: Palette.accent]
            )

            let textX = horizontalPadding + 24 + 11
            let width = detailWidth
            drawText(step.title, in: NSRect(x: textX, y: y - 1, width: width, height: titleHeight + 1), font: titleFont, color: Palette.ink)
            let h = detailHeight(step.detail, width: width)
            drawText(
                step.detail,
                in: NSRect(x: textX, y: y + titleHeight + 1, width: width, height: h + 1),
                font: detailFont,
                color: Palette.secondaryInk,
                lineBreak: .byWordWrapping,
                lineSpacing: 1.5
            )
            y += titleHeight + 2 + h + stepSpacing
        }
    }
}

// MARK: - Drawing controls

final class DrawingControlsView: FlippedView {
    static let height: CGFloat = 288

    private let model: AppModel
    private let sectionLabel = makeLabel("DESENHO", font: uiFont(10.5, weight: .bold), color: Palette.secondaryInk)
    private let resetButton = DesignButton(title: "Repor", style: .ghost, fontSize: 11, onClick: {})
    private let stylePicker = StylePickerView()
    private let focusTitle = makeLabel("Apenas pessoas e animais", font: uiFont(12.5, weight: .medium), color: Palette.ink)
    private let focusSubtitle = makeLabel("Ignora o fundo e enquadra o sujeito", font: uiFont(10.5, weight: .regular), color: Palette.faintInk)
    private let focusSwitch = FocusSwitchView()
    private let detailSlider: LabeledSliderView
    private let smoothnessSlider: LabeledSliderView
    private let cleanupSlider: LabeledSliderView
    private let footnote: NSTextField

    init(model: AppModel) {
        self.model = model
        self.detailSlider = LabeledSliderView(title: "Detalhe", range: LineArtSettings.detailRange, step: 0.01) { [weak model] value in
            model?.updateSetting(\.detail, to: value)
        }
        self.smoothnessSlider = LabeledSliderView(title: "Suavidade", range: LineArtSettings.smoothnessRange, step: 0.01) { [weak model] value in
            model?.updateSetting(\.smoothness, to: value)
        }
        self.cleanupSlider = LabeledSliderView(title: "Limpeza", range: LineArtSettings.cleanupRange, step: 0.01) { [weak model] value in
            model?.updateSetting(\.cleanup, to: value)
        }
        let footnoteText = "O detalhe acrescenta grandes traços internos; a limpeza elimina os pequenos."
        self.footnote = makeWrappedLabel(footnoteText, font: uiFont(10.5), color: Palette.faintInk, lineSpacing: 2)
        super.init(frame: .zero)

        resetButton.onClick = { [weak model] in model?.resetAdjustments() }
        resetButton.toolTip = "Repor o detalhe, a suavidade, a limpeza e o foco"
        resetButton.setAccessibilityLabel("Repor ajustes de desenho")

        stylePicker.style = model.settings.style
        stylePicker.onChange = { [weak model] style in
            model?.setStyle(style)
        }

        focusSwitch.isOn = model.settings.focusOnSubjects
        focusSwitch.onChange = { [weak model] enabled in
            model?.setFocusOnSubjects(enabled)
        }

        addSubview(sectionLabel)
        addSubview(resetButton)
        addSubview(stylePicker)
        addSubview(focusTitle)
        addSubview(focusSubtitle)
        addSubview(focusSwitch)
        addSubview(detailSlider)
        addSubview(smoothnessSlider)
        addSubview(cleanupSlider)
        addSubview(footnote)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        let settings = model.settings
        stylePicker.style = settings.style
        focusSwitch.isOn = settings.focusOnSubjects
        detailSlider.configure(value: settings.detail, text: Fmt.percent(settings.detail))
        smoothnessSlider.configure(value: settings.smoothness, text: Fmt.percent(settings.smoothness))
        cleanupSlider.configure(value: settings.cleanup, text: Fmt.percent(settings.cleanup))
        switch settings.style {
        case .engraving:
            footnote.stringValue = "A gravura preenche com manchas pretas, cortes brancos e raios; o detalhe controla os traços."
        case .contours:
            footnote.stringValue = "Os contornos seguem o traço real da fotografia; o detalhe acrescenta arestas e a limpeza remove ruído."
        case .essential:
            footnote.stringValue = "O detalhe acrescenta grandes traços internos; a limpeza elimina os pequenos."
        }
    }

    override func layout() {
        super.layout()
        sectionLabel.frame = NSRect(x: 0, y: 1, width: 120, height: 14)
        resetButton.frame = NSRect(x: bounds.width - 58, y: -5, width: 60, height: 26)

        stylePicker.frame = NSRect(x: 0, y: 22, width: bounds.width, height: StylePickerView.height)

        focusTitle.frame = NSRect(x: 0, y: 68, width: max(80, bounds.width - 48), height: 16)
        focusSubtitle.frame = NSRect(x: 0, y: 85, width: max(80, bounds.width - 48), height: 14)
        focusSwitch.frame = NSRect(x: bounds.width - 40, y: 72, width: 40, height: 22)

        let sliderWidth = bounds.width
        detailSlider.frame = NSRect(x: 0, y: 109, width: sliderWidth, height: LabeledSliderView.height)
        smoothnessSlider.frame = NSRect(x: 0, y: 158, width: sliderWidth, height: LabeledSliderView.height)
        cleanupSlider.frame = NSRect(x: 0, y: 207, width: sliderWidth, height: LabeledSliderView.height)
        footnote.frame = NSRect(x: 0, y: 251, width: sliderWidth, height: 34)
    }
}

// MARK: - Print controls

final class PrintControlsView: FlippedView {
    static let height: CGFloat = 180

    private let model: AppModel
    private let sectionLabel = makeLabel("IMPRESSÃO", font: uiFont(10.5, weight: .bold), color: Palette.secondaryInk)
    private let widthSlider: LabeledSliderView
    private let lineWidthSlider: LabeledSliderView
    private let dimensionsRow = PanelView()
    private let dimensionsCaption = makeLabel("Peça final", font: uiFont(11.5, weight: .medium), color: Palette.secondaryInk)
    private let dimensionsValue = makeLabel("", font: digitFont(11.5, weight: .semibold), color: Palette.ink, alignment: .right)
    private let footnote: NSTextField

    init(model: AppModel) {
        self.model = model
        self.widthSlider = LabeledSliderView(title: "Largura da peça", range: LineArtSettings.widthRange, step: 5) { [weak model] value in
            model?.updateSetting(\.widthMM, to: value)
        }
        self.lineWidthSlider = LabeledSliderView(title: "Espessura da linha", range: LineArtSettings.lineWidthRange, step: 0.1) { [weak model] value in
            model?.updateSetting(\.lineWidthMM, to: value)
        }
        self.footnote = makeLabel("O SVG inclui uma margem livre de 6 mm à volta da peça.", font: uiFont(10.5), color: Palette.faintInk)
        super.init(frame: .zero)

        addSubview(sectionLabel)
        addSubview(widthSlider)
        addSubview(lineWidthSlider)

        dimensionsRow.fillColor = Palette.ink.withAlphaComponent(0.04)
        dimensionsRow.borderColor = nil
        dimensionsRow.cornerRadius = 10
        dimensionsRow.addSubview(dimensionsCaption)
        dimensionsRow.addSubview(dimensionsValue)
        addSubview(dimensionsRow)
        addSubview(footnote)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        let settings = model.settings
        widthSlider.configure(value: settings.widthMM, text: Fmt.mm(settings.widthMM, decimals: 0))
        lineWidthSlider.configure(value: settings.lineWidthMM, text: Fmt.mm(settings.lineWidthMM, decimals: 1))
        dimensionsValue.stringValue = model.dimensionsText
    }

    override func layout() {
        super.layout()
        sectionLabel.frame = NSRect(x: 0, y: 1, width: 120, height: 14)
        widthSlider.frame = NSRect(x: 0, y: 22, width: bounds.width, height: LabeledSliderView.height)
        lineWidthSlider.frame = NSRect(x: 0, y: 70, width: bounds.width, height: LabeledSliderView.height)

        dimensionsRow.frame = NSRect(x: 0, y: 118, width: bounds.width, height: 34)
        dimensionsCaption.frame = NSRect(x: 12, y: 9, width: 110, height: 16)
        dimensionsValue.frame = NSRect(x: bounds.width - 190, y: 8, width: 178, height: 17)

        footnote.frame = NSRect(x: 0, y: 159, width: bounds.width, height: 15)
    }
}

// MARK: - Export footer

final class ExportFooterView: FlippedView {
    private let model: AppModel
    private let sectionLabel = makeLabel("EXPORTAR", font: uiFont(10.5, weight: .bold), color: Palette.secondaryInk)
    private let hintLabel = makeLabel("SVG vetorial · sem fundo", font: uiFont(10.5, weight: .medium), color: Palette.faintInk, alignment: .right)
    private let printButton: DesignButton
    private let strokeButton: DesignButton

    init(model: AppModel) {
        self.model = model
        self.printButton = DesignButton(
            title: "Exportar SVG para 3D",
            subtitle: "Contorno preenchido · para extrudar",
            icon: "cube",
            trailingIcon: "arrow.down",
            style: .accent,
            exportLayout: true,
            onClick: {}
        )
        self.strokeButton = DesignButton(
            title: "Exportar SVG em traço",
            subtitle: "Um só caminho · sem preenchimento",
            icon: "scribble",
            trailingIcon: "arrow.down",
            style: .secondary,
            exportLayout: true,
            onClick: {}
        )
        super.init(frame: .zero)
        printButton.onClick = { [weak model] in model?.export(.printOutline) }
        strokeButton.onClick = { [weak model] in model?.export(.stroke) }

        addSubview(sectionLabel)
        addSubview(hintLabel)
        addSubview(printButton)
        addSubview(strokeButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        let enabled = model.canExport
        printButton.isEnabled = enabled
        strokeButton.isEnabled = enabled
        if model.settings.style == .engraving {
            printButton.updateTexts(title: "Exportar gravura para 3D", subtitle: "Preto e branco · para extrudar")
            strokeButton.updateTexts(title: "Exportar contornos", subtitle: "Vetorial · sem preenchimento")
        } else {
            printButton.updateTexts(title: "Exportar SVG para 3D", subtitle: "Contorno preenchido · para extrudar")
            strokeButton.updateTexts(title: "Exportar SVG em traço", subtitle: "Um só caminho · sem preenchimento")
        }
        printButton.toolTip = tooltip(for: .printOutline)
        strokeButton.toolTip = tooltip(for: .stroke)
    }

    private func tooltip(for kind: ExportKind) -> String {
        if model.photo == nil { return "Importe primeiro uma fotografia." }
        if model.isGenerating { return "A aguardar o desenho atualizado…" }
        if !model.hasArtwork { return "Não há linhas suficientes para exportar." }
        if model.isExporting { return "A preparar o ficheiro…" }
        if model.settings.style == .engraving {
            return kind == .printOutline
                ? "⇧⌘E · formas pretas preenchidas prontas a extrudar em 3D"
                : "Contornos vetoriais da gravura, sem preenchimento"
        }
        return kind == .printOutline
            ? "⇧⌘E · contorno preenchido ideal para extrudar em 3D"
            : "Um único caminho contínuo, sem preenchimento"
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.panel.setFill()
        bounds.fill()
        Palette.hairline.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    override func layout() {
        super.layout()
        sectionLabel.frame = NSRect(x: 22, y: 14, width: 100, height: 13)
        hintLabel.frame = NSRect(x: 122, y: 13, width: bounds.width - 144, height: 14)
        printButton.frame = NSRect(x: 20, y: 36, width: bounds.width - 40, height: 56)
        strokeButton.frame = NSRect(x: 20, y: 101, width: bounds.width - 40, height: 56)
    }
}
