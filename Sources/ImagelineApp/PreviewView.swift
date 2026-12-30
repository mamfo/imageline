import AppKit
import ImagelineCore

// MARK: - Stats row

final class StatsRowView: FlippedView {
    private let model: AppModel
    private let firstPill = InfoPillView()
    private let secondPill = InfoPillView()
    private let thirdPill = InfoPillView()
    private let focusPill = InfoPillView()
    private let updatingSpinner = NSProgressIndicator()
    private let updatingLabel = makeLabel("A atualizar…", font: uiFont(11.5, weight: .medium), color: Palette.secondaryInk)

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        addSubview(firstPill)
        addSubview(secondPill)
        addSubview(thirdPill)
        addSubview(focusPill)

        updatingSpinner.style = .spinning
        updatingSpinner.controlSize = .small
        updatingSpinner.isDisplayedWhenStopped = false
        addSubview(updatingSpinner)
        addSubview(updatingLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureFocusPill(_ kind: SubjectFocusKind) {
        switch kind {
        case .none:
            focusPill.isHidden = true
        case .people:
            focusPill.isHidden = false
            focusPill.configure(
                icon: "person.fill",
                text: "Pessoas",
                tint: Palette.accentDark,
                background: Palette.accentSoft,
                border: Palette.accent.withAlphaComponent(0.22)
            )
        case .animals:
            focusPill.isHidden = false
            focusPill.configure(
                icon: "pawprint.fill",
                text: "Animais",
                tint: Palette.accentDark,
                background: Palette.accentSoft,
                border: Palette.accent.withAlphaComponent(0.22)
            )
        case .peopleAndAnimals:
            focusPill.isHidden = false
            focusPill.configure(
                icon: "person.2.fill",
                text: "Pessoas e animais",
                tint: Palette.accentDark,
                background: Palette.accentSoft,
                border: Palette.accent.withAlphaComponent(0.22)
            )
        }
    }

    private func configureEmptyPill() {
        let reason = model.artwork?.emptyReason ?? .noEdgesFound
        switch reason {
        case .noSubjectDetected:
            firstPill.configure(
                icon: "person.crop.circle.badge.questionmark",
                text: "Sem pessoas ou animais",
                tint: Palette.amber,
                background: Palette.amberSoft,
                border: Palette.amber.withAlphaComponent(0.2)
            )
        case .subjectsNotIsolated:
            firstPill.configure(
                icon: "person.crop.circle.badge.exclamationmark",
                text: "Sujeitos não isolados",
                tint: Palette.amber,
                background: Palette.amberSoft,
                border: Palette.amber.withAlphaComponent(0.2)
            )
        case .subjectAnalysisFailed:
            firstPill.configure(
                icon: "exclamationmark.triangle.fill",
                text: "Análise indisponível",
                tint: Palette.amber,
                background: Palette.amberSoft,
                border: Palette.amber.withAlphaComponent(0.2)
            )
        default:
            firstPill.configure(
                icon: "exclamationmark.triangle.fill",
                text: "Sem linhas suficientes",
                tint: Palette.amber,
                background: Palette.amberSoft,
                border: Palette.amber.withAlphaComponent(0.2)
            )
        }
    }

    func refresh() {
        if let artwork = model.artwork, !artwork.isEmpty {
            firstPill.isHidden = false
            if artwork.style == .engraving {
                firstPill.configure(
                    icon: "circle.lefthalf.filled",
                    text: "Gravura preto e branco",
                    tint: Palette.moss,
                    background: Palette.mossSoft,
                    border: Palette.moss.withAlphaComponent(0.18)
                )
                secondPill.isHidden = false
                secondPill.configure(icon: "square.fill", text: "Formas fechadas")
                thirdPill.isHidden = false
                thirdPill.configure(
                    icon: "drop.fill",
                    text: "Tinta ≈ \(Int((artwork.engravingFillRatio * 100).rounded()))%"
                )
            } else {
                firstPill.configure(
                    icon: "checkmark.circle.fill",
                    text: "1 linha contínua",
                    tint: Palette.moss,
                    background: Palette.mossSoft,
                    border: Palette.moss.withAlphaComponent(0.18)
                )
                secondPill.isHidden = false
                secondPill.configure(icon: "link", text: "0 linhas soltas")
                thirdPill.isHidden = false
                thirdPill.configure(
                    icon: "ruler",
                    text: "≈ \(Fmt.lineLength(metres: artwork.lineLengthMetres)) de traço"
                )
            }
            configureFocusPill(artwork.focusKind)
        } else if model.isGenerating || model.artwork == nil {
            firstPill.isHidden = false
            firstPill.configure(
                icon: "pencil.tip",
                text: model.settings.focusOnSubjects ? "A analisar pessoas e animais…" : "A desenhar…"
            )
            secondPill.isHidden = true
            thirdPill.isHidden = true
            focusPill.isHidden = true
        } else {
            firstPill.isHidden = false
            configureEmptyPill()
            secondPill.isHidden = true
            thirdPill.isHidden = true
            focusPill.isHidden = true
        }

        let hasVisibleDrawing: Bool = {
            guard let artwork = model.artwork else { return false }
            return !artwork.isEmpty
        }()
        let showUpdating = (model.isGenerating || model.isExporting) && hasVisibleDrawing
        updatingSpinner.isHidden = !showUpdating
        updatingLabel.isHidden = !showUpdating
        updatingLabel.stringValue = model.isExporting ? "A preparar SVG…" : "A atualizar…"
        if showUpdating {
            updatingSpinner.startAnimation(nil)
        } else {
            updatingSpinner.stopAnimation(nil)
        }

        needsLayout = true
    }

    override func layout() {
        super.layout()
        let pillHeight = InfoPillView.height
        let y = floor((bounds.height - pillHeight) / 2)

        var x: CGFloat = 0
        for pill in [firstPill, secondPill, thirdPill, focusPill] where !pill.isHidden {
            let width = pill.fittingWidth()
            pill.frame = NSRect(x: x, y: y, width: width, height: pillHeight)
            x += width + 8
        }

        if !updatingLabel.isHidden {
            let labelWidth = textWidth(updatingLabel.stringValue, font: uiFont(11.5, weight: .medium)) + 2
            let labelHeight = singleLineHeight(uiFont(11.5, weight: .medium)) + 2
            let spinnerSize: CGFloat = 16
            let total = spinnerSize + 5 + labelWidth
            let startX = bounds.width - total
            updatingSpinner.frame = NSRect(x: startX, y: (bounds.height - spinnerSize) / 2, width: spinnerSize, height: spinnerSize)
            updatingLabel.frame = NSRect(x: startX + spinnerSize + 5, y: (bounds.height - labelHeight) / 2, width: labelWidth, height: labelHeight)
        }
    }
}

// MARK: - Paper sheet

final class PaperSheetView: FlippedView {
    static let shadowHorizontal: CGFloat = 18
    static let shadowVertical: CGFloat = 14

    private let model: AppModel
    private let spinner = NSProgressIndicator()

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false
        addSubview(spinner)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var paperRect: NSRect {
        bounds.insetBy(dx: Self.shadowHorizontal, dy: Self.shadowVertical)
    }

    private var linesVisible: Bool {
        guard let artwork = model.artwork else { return false }
        return !artwork.isEmpty
    }

    private var shouldSpinInsideSheet: Bool {
        !model.showOriginal && !linesVisible && model.isGenerating
    }

    private var shouldShowEmptyMessage: Bool {
        !model.showOriginal && !linesVisible && !model.isGenerating && model.artwork != nil
    }

    func refresh() {
        let spin = shouldSpinInsideSheet
        spinner.isHidden = !spin
        if spin {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let paper = paperRect
        let size: CGFloat = 16
        spinner.frame = NSRect(
            x: floor(paper.midX - size / 2),
            y: floor(paper.midY - 38),
            width: size,
            height: size
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let paper = paperRect
        guard paper.width > 2, paper.height > 2 else { return }
        let radius: CGFloat = 6
        let paperPath = NSBezierPath(roundedRect: paper, xRadius: radius, yRadius: radius)

        // Soft drop shadow. The sheet itself is filled with its own subtle
        // paper white after the shadow pass.
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
        shadow.shadowBlurRadius = 24
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        shadow.set()
        Palette.sheet.setFill()
        paperPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        // Content clipped to the sheet bounds.
        NSGraphicsContext.saveGraphicsState()
        paperPath.addClip()

        if model.showOriginal, let photo = model.photo {
            drawOriginal(photo: photo, in: paper)
        } else if let artwork = model.artwork, !artwork.isEmpty {
            drawArtwork(artwork: artwork, in: paper, context: context)
        } else if shouldShowEmptyMessage {
            drawNoLines(in: paper)
        } else {
            drawGeneratingText(in: paper)
        }

        NSGraphicsContext.restoreGraphicsState()

        // Crisp hairline border.
        NSColor.black.withAlphaComponent(0.07).setStroke()
        paperPath.lineWidth = 1
        paperPath.stroke()

        if model.showOriginal {
            drawOriginalChip(in: paper)
        }
    }

    // MARK: Artwork

    private func drawArtwork(artwork: LineArtwork, in paper: NSRect, context: CGContext) {
        let settings = artwork.settingsUsed
        guard artwork.workingWidth > 0, artwork.workingHeight > 0 else { return }
        let scaleX = settings.widthMM / artwork.workingWidth
        let scaleY = artwork.pieceHeightMM / artwork.workingHeight
        let pointsPerMM = paper.width / artwork.sheetWidthMM

        func map(_ point: Vec2) -> CGPoint {
            CGPoint(
                x: paper.minX + (settings.marginMM + point.x * scaleX) * pointsPerMM,
                y: paper.minY + (settings.marginMM + point.y * scaleY) * pointsPerMM
            )
        }

        if artwork.style == .engraving {
            let fillPath = CGMutablePath()
            for loop in artwork.engravingContours {
                let mapped = loop.mapped { point in
                    let cg = map(point)
                    return Vec2(x: Double(cg.x), y: Double(cg.y))
                }
                fillPath.addPath(mapped.cgPath())
            }
            context.saveGState()
            context.addPath(fillPath)
            context.setFillColor(Palette.ink.cgColor)
            context.drawPath(using: .eoFill)
            context.restoreGState()
            return
        }

        let cgPath = CGMutablePath()
        cgPath.move(to: map(artwork.path.start))
        for segment in artwork.path.segments {
            switch segment {
            case .line(let to):
                cgPath.addLine(to: map(to))
            case .cubic(let to, let c1, let c2):
                cgPath.addCurve(to: map(to), control1: map(c1), control2: map(c2))
            }
        }

        context.saveGState()
        context.addPath(cgPath)
        context.setStrokeColor(Palette.ink.cgColor)
        context.setLineWidth(max(0.9, settings.lineWidthMM * pointsPerMM))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }

    // MARK: Original photo

    private func drawOriginal(photo: LoadedPhoto, in paper: NSRect) {
        let settings = model.artwork?.settingsUsed ?? model.settings.clamped()
        let pieceHeight = model.artwork?.pieceHeightMM
            ?? (settings.widthMM * Double(photo.sourceHeight) / Double(max(photo.sourceWidth, 1)))
        let totalWidth = settings.widthMM + 2 * settings.marginMM
        let scale = paper.width / totalWidth
        let interior = NSRect(
            x: paper.minX + settings.marginMM * scale,
            y: paper.minY + settings.marginMM * scale,
            width: settings.widthMM * scale,
            height: pieceHeight * scale
        )
        guard interior.width > 2, interior.height > 2 else { return }

        let drawnImage: CGImage
        if let artwork = model.artwork, !artwork.isEmpty {
            // Match the piece framing used for the line drawing so toggling
            // between Original and Linhas compares the same region.
            let iw = Double(photo.image.width)
            let ih = Double(photo.image.height)
            let crop = artwork.crop
            let rect = CGRect(
                x: (crop.x * iw).rounded(.down),
                y: (crop.y * ih).rounded(.down),
                width: max(1, (crop.width * iw).rounded()),
                height: max(1, (crop.height * ih).rounded())
            ).intersection(CGRect(x: 0, y: 0, width: photo.image.width, height: photo.image.height))
            drawnImage = photo.image.cropping(to: rect) ?? photo.image
        } else {
            drawnImage = photo.image
        }
        let nsImage = NSImage(
            cgImage: drawnImage,
            size: NSSize(width: drawnImage.width, height: drawnImage.height)
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: interior, xRadius: 2, yRadius: 2).addClip()
        nsImage.draw(
            in: interior,
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawOriginalChip(in paper: NSRect) {
        let font = uiFont(10, weight: .semibold)
        let text = "Original"
        let width = textWidth(text, font: font) + 20
        let height: CGFloat = 23
        let rect = NSRect(x: paper.maxX - 12 - width, y: paper.minY + 12, width: width, height: height)
        Palette.ink.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2).fill()
        let lineHeight = singleLineHeight(font)
        drawText(
            text,
            in: NSRect(x: rect.minX + 10, y: rect.midY - lineHeight / 2, width: width - 20, height: lineHeight + 1),
            font: font,
            color: .white
        )
    }

    // MARK: Sheet states

    private func drawGeneratingText(in paper: NSRect) {
        let titleFont = uiFont(13, weight: .semibold)
        let detailFont = uiFont(11.5, weight: .regular)
        let centerX = paper.midX
        let baseY = paper.midY - 10
        let focusing = model.settings.focusOnSubjects

        let title = focusing ? "A analisar pessoas e animais…" : "A desenhar a sua linha…"
        let titleWidth = textWidth(title, font: titleFont) + 4
        drawText(
            title,
            in: NSRect(x: centerX - titleWidth / 2, y: baseY, width: titleWidth, height: singleLineHeight(titleFont) + 2),
            font: titleFont,
            color: Palette.ink,
            alignment: .center
        )

        let detail = focusing
            ? "A isolar o assunto e a desenhar um único traço."
            : "A extrair contornos e a ligar tudo num só traço."
        let detailFontSmall = uiFont(11.5)
        let detailWidth = textWidth(detail, font: detailFontSmall) + 4
        if detailWidth < paper.width - 30 {
            drawText(
                detail,
                in: NSRect(x: centerX - detailWidth / 2, y: baseY + 21, width: detailWidth, height: singleLineHeight(detailFontSmall) + 2),
                font: detailFontSmall,
                color: Palette.secondaryInk,
                alignment: .center
            )
        } else {
            let wrappedWidth = paper.width - 44
            let height = textHeight(detail, font: detailFont, width: wrappedWidth)
            drawText(
                detail,
                in: NSRect(x: centerX - wrappedWidth / 2, y: baseY + 21, width: wrappedWidth, height: height + 2),
                font: detailFont,
                color: Palette.secondaryInk,
                alignment: .center,
                lineBreak: .byWordWrapping
            )
        }
    }

    private func drawNoLines(in paper: NSRect) {
        let reason = model.artwork?.emptyReason ?? .noEdgesFound
        let icon: String
        let title: String
        let body: String

        switch reason {
        case .noSubjectDetected:
            icon = "person.crop.circle.badge.questionmark"
            title = "Sem pessoas ou animais nesta fotografia"
            body = "O modo «Apenas pessoas e animais» está ativo, por isso o fundo e os objetos são ignorados. Escolha uma fotografia com pessoas ou animais, ou desative esta opção para desenhar a fotografia inteira."
        case .subjectsNotIsolated:
            icon = "person.crop.circle.badge.exclamationmark"
            title = "Não foi possível isolar as pessoas ou animais"
            body = "Experimente uma fotografia com os sujeitos maiores ou mais próximos, ou desative «Apenas pessoas e animais» para desenhar a fotografia inteira."
        case .subjectAnalysisFailed:
            icon = "exclamationmark.triangle"
            title = "Não foi possível analisar a fotografia"
            body = "Tente novamente ou desative «Apenas pessoas e animais» para desenhar a fotografia inteira."
        default:
            icon = "exclamationmark.triangle"
            title = "Não foram encontradas linhas suficientes"
            body = "Experimente aumentar o Detalhe ou escolher uma fotografia com mais contraste e um assunto bem definido."
        }

        let titleFont = serifFont(16, weight: .semibold)
        let bodyFont = uiFont(12)
        let titleWidth = min(paper.width - 40, 340)
        let bodyWidth = min(paper.width - 44, 320)
        let titleHeight = textHeight(title, font: titleFont, width: titleWidth)
        let bodyHeight = textHeight(body, font: bodyFont, width: bodyWidth, lineSpacing: 2)

        let iconSize: CGFloat = 44
        let gapIconTitle: CGFloat = 10
        let gapTitleBody: CGFloat = 8
        let total = iconSize + gapIconTitle + titleHeight + gapTitleBody + bodyHeight
        let startY = paper.midY - total / 2

        let iconRect = NSRect(x: floor(paper.midX - iconSize / 2), y: floor(startY), width: iconSize, height: iconSize)
        drawSymbol(icon, in: iconRect, pointSize: 32, weight: .regular, color: Palette.amber)

        let titleY = startY + iconSize + gapIconTitle
        drawText(
            title,
            in: NSRect(x: floor(paper.midX - titleWidth / 2), y: floor(titleY), width: titleWidth, height: titleHeight + 2),
            font: titleFont,
            color: Palette.ink,
            alignment: .center,
            lineBreak: .byWordWrapping
        )

        let bodyY = titleY + titleHeight + gapTitleBody
        drawText(
            body,
            in: NSRect(x: floor(paper.midX - bodyWidth / 2), y: floor(bodyY), width: bodyWidth, height: bodyHeight + 2),
            font: bodyFont,
            color: Palette.secondaryInk,
            alignment: .center,
            lineBreak: .byWordWrapping,
            lineSpacing: 2
        )
    }
}

// MARK: - Caption row

final class CaptionRowView: FlippedView {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dimsFont = digitFont(11.5, weight: .semibold)
        let bodyFont = uiFont(11.5, weight: .medium)
        let lineHeight = singleLineHeight(bodyFont)
        let y = (bounds.height - lineHeight) / 2

        let iconRect = NSRect(x: 1, y: (bounds.height - 14) / 2, width: 13, height: 14)
        drawSymbol("ruler", in: iconRect, pointSize: 10.5, weight: .semibold, color: Palette.secondaryInk)

        let dimsText = model.dimensionsText
        let dimsWidth = textWidth(dimsText, font: dimsFont) + 2
        let dimsX: CGFloat = 20
        drawText(dimsText, in: NSRect(x: dimsX, y: y - 0.5, width: dimsWidth, height: lineHeight + 2), font: dimsFont, color: Palette.secondaryInk)

        let dotX = dimsX + dimsWidth + 5
        drawText("·", in: NSRect(x: dotX, y: y, width: 8, height: lineHeight + 1), font: bodyFont, color: Palette.faintInk)

        let marginText = "margem de 6 mm incluída no SVG"
        let marginWidth = textWidth(marginText, font: bodyFont) + 2
        drawText(
            marginText,
            in: NSRect(x: dotX + 12, y: y, width: marginWidth, height: lineHeight + 1),
            font: bodyFont,
            color: Palette.secondaryInk
        )

        if model.hasArtwork {
            let rightFont = uiFont(11.5, weight: .semibold)
            let rightText = "Pronto para extrudar"
            let textW = textWidth(rightText, font: rightFont) + 2
            let iconW: CGFloat = 16
            let total = iconW + 5 + textW
            let startX = bounds.width - total
            drawSymbol(
                "cube",
                in: NSRect(x: startX, y: (bounds.height - 14) / 2, width: iconW, height: 14),
                pointSize: 10.5,
                weight: .semibold,
                color: Palette.ink
            )
            drawText(
                rightText,
                in: NSRect(x: startX + iconW + 5, y: (bounds.height - singleLineHeight(rightFont)) / 2, width: textW, height: singleLineHeight(rightFont) + 1),
                font: rightFont,
                color: Palette.ink
            )
        } else if model.photo != nil, !model.isGenerating {
            let rightFont = uiFont(11.5, weight: .medium)
            let rightText: String
            switch model.artwork?.emptyReason ?? .noEdgesFound {
            case .noSubjectDetected:
                rightText = "Desative o foco para desenhar o fundo"
            case .subjectsNotIsolated, .subjectAnalysisFailed:
                rightText = "Experimente outra fotografia ou desative o foco"
            default:
                rightText = "Ajuste o Detalhe para obter mais linhas"
            }
            let textW = textWidth(rightText, font: rightFont) + 2
            drawText(
                rightText,
                in: NSRect(x: bounds.width - textW, y: (bounds.height - singleLineHeight(rightFont)) / 2, width: textW, height: singleLineHeight(rightFont) + 1),
                font: rightFont,
                color: Palette.amber
            )
        }
    }
}

// MARK: - Preview composition

final class PreviewView: FlippedView {
    private let model: AppModel
    private let statsRow: StatsRowView
    private let sheetView: PaperSheetView
    private let captionRow: CaptionRowView

    init(model: AppModel) {
        self.model = model
        self.statsRow = StatsRowView(model: model)
        self.sheetView = PaperSheetView(model: model)
        self.captionRow = CaptionRowView(model: model)
        super.init(frame: .zero)

        addSubview(statsRow)
        addSubview(sheetView)
        addSubview(captionRow)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        statsRow.refresh()
        sheetView.refresh()
        captionRow.refresh()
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
        let horizontal: CGFloat = 30
        let bottomInset: CGFloat = 18
        let captionHeight: CGFloat = 16

        statsRow.frame = NSRect(x: horizontal, y: 2, width: max(0, width - 2 * horizontal), height: 28)
        captionRow.frame = NSRect(
            x: horizontal,
            y: height - bottomInset - captionHeight,
            width: max(0, width - 2 * horizontal),
            height: captionHeight
        )

        let areaTop = statsRow.frame.maxY + 12
        let areaBottom = captionRow.frame.minY - 10
        let area = NSRect(
            x: horizontal,
            y: areaTop,
            width: max(40, width - 2 * horizontal),
            height: max(40, areaBottom - areaTop)
        )

        let aspect = max(0.2, min(5.0, model.sheetAspectRatio))
        let maxPaperWidth = max(60, area.width - 44)
        let maxPaperHeight = max(60, area.height - 26)
        let paperWidth = min(maxPaperWidth, maxPaperHeight * aspect)
        let paperHeight = paperWidth / aspect
        let fullWidth = paperWidth + 2 * PaperSheetView.shadowHorizontal
        let fullHeight = paperHeight + 2 * PaperSheetView.shadowVertical

        sheetView.frame = NSRect(
            x: floor(area.midX - fullWidth / 2),
            y: floor(area.midY - fullHeight / 2),
            width: fullWidth,
            height: fullHeight
        )
        sheetView.needsLayout = true
    }
}
