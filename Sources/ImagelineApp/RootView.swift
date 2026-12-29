import AppKit
import QuartzCore
import UniformTypeIdentifiers

// MARK: - Root view

final class RootView: FlippedView {
    private let model: AppModel
    private let sidebarView: SidebarView
    private let mainContentView: MainContentView
    private let dropOverlay = DropOverlayView()
    private let toastView = ToastView()

    private var hideToastWork: DispatchWorkItem?

    init(model: AppModel) {
        self.model = model
        self.sidebarView = SidebarView(model: model)
        self.mainContentView = MainContentView(model: model)
        super.init(frame: .zero)

        addSubview(sidebarView)
        addSubview(mainContentView)

        dropOverlay.isHidden = true
        dropOverlay.alphaValue = 0
        addSubview(dropOverlay)

        toastView.isHidden = true
        toastView.alphaValue = 0
        addSubview(toastView)

        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.paper.setFill()
        bounds.fill()
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height

        sidebarView.frame = NSRect(x: 0, y: 0, width: SidebarView.width, height: height)
        mainContentView.frame = NSRect(x: SidebarView.width, y: 0, width: max(0, width - SidebarView.width), height: height)
        dropOverlay.frame = bounds

        if !toastView.isHidden {
            let size = toastView.preferredSize
            toastView.frame = NSRect(
                x: floor((width - size.width) / 2),
                y: floor(height - 28 - size.height),
                width: size.width,
                height: size.height
            )
        }
    }

    // MARK: Refresh

    func refreshAll() {
        sidebarView.refresh()
        mainContentView.refresh()
        needsLayout = true
        layoutSubtreeIfNeeded()
        needsDisplay = true
    }

    // MARK: Toast

    func showToast(title: String, detail: String) {
        hideToastWork?.cancel()
        toastView.configure(title: title, detail: detail)
        toastView.isHidden = false
        toastView.alphaValue = 0
        needsLayout = true
        layoutSubtreeIfNeeded()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            toastView.animator().alphaValue = 1
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                self.toastView.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                self?.toastView.isHidden = true
            })
        }
        hideToastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6, execute: work)
    }

    // MARK: Error

    func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Não foi possível concluir"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    // MARK: Drag and drop

    private func acceptedURL(from sender: NSDraggingInfo) -> URL? {
        let pasteboard = sender.draggingPasteboard
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] else {
            return nil
        }
        return urls.first
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptedURL(from: sender) != nil else { return [] }
        showDropOverlay()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptedURL(from: sender) != nil else { return [] }
        if dropOverlay.isHidden {
            showDropOverlay()
        }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hideDropOverlay()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptedURL(from: sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hideDropOverlay()
        guard let url = acceptedURL(from: sender) else { return false }
        model.importPhoto(from: url)
        return true
    }

    private func showDropOverlay() {
        guard dropOverlay.isHidden else { return }
        dropOverlay.isHidden = false
        dropOverlay.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            dropOverlay.animator().alphaValue = 1
        }
    }

    private func hideDropOverlay() {
        guard !dropOverlay.isHidden else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            dropOverlay.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.dropOverlay.isHidden = true
        })
    }
}

// MARK: - Drop overlay

private final class DropOverlayView: FlippedView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        Palette.paper.withAlphaComponent(0.9).setFill()
        bounds.fill()

        let dashed = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 16, dy: 16),
            xRadius: 24,
            yRadius: 24
        )
        dashed.lineWidth = 2.2
        dashed.setLineDash([10, 8], count: 2, phase: 0)
        Palette.accent.setStroke()
        dashed.stroke()

        let cardSize = NSSize(width: 440, height: 224)
        let cardRect = NSRect(
            x: floor(bounds.midX - cardSize.width / 2),
            y: floor(bounds.midY - cardSize.height / 2),
            width: cardSize.width,
            height: cardSize.height
        )
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 20, yRadius: 20)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.14)
        shadow.shadowBlurRadius = 26
        shadow.shadowOffset = NSSize(width: 0, height: -14)
        shadow.set()
        Palette.sheet.setFill()
        cardPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        let circleRect = NSRect(x: floor(bounds.midX - 37), y: cardRect.minY + 28, width: 74, height: 74)
        Palette.accentSoft.setFill()
        NSBezierPath(ovalIn: circleRect).fill()
        drawSymbol("arrow.down.to.line", in: circleRect.insetBy(dx: 22, dy: 22), pointSize: 26, weight: .semibold, color: Palette.accent)

        let titleFont = serifFont(27, weight: .semibold)
        let title = "Largar para importar"
        let titleWidth = textWidth(title, font: titleFont) + 8
        drawText(
            title,
            in: NSRect(x: floor(bounds.midX - titleWidth / 2), y: cardRect.minY + 118, width: titleWidth, height: 36),
            font: titleFont,
            color: Palette.ink,
            alignment: .center
        )

        let subtitleFont = uiFont(12.5, weight: .medium)
        let subtitle = "JPG, PNG ou HEIC · a fotografia fica só no seu Mac"
        let subtitleWidth = textWidth(subtitle, font: subtitleFont) + 8
        drawText(
            subtitle,
            in: NSRect(x: floor(bounds.midX - subtitleWidth / 2), y: cardRect.minY + 160, width: subtitleWidth, height: 20),
            font: subtitleFont,
            color: Palette.secondaryInk,
            alignment: .center
        )
    }
}

// MARK: - Toast

private final class ToastView: FlippedView {
    private let titleLabel = makeLabel("", font: uiFont(12.5, weight: .semibold), color: .white)
    private let detailLabel = makeLabel("", font: uiFont(11, weight: .regular), color: NSColor.white.withAlphaComponent(0.64))
    private var iconRect = NSRect.zero

    var preferredSize: NSSize {
        let fontTitle = uiFont(12.5, weight: .semibold)
        let fontDetail = uiFont(11, weight: .regular)
        let textW = max(textWidth(titleLabel.stringValue, font: fontTitle), textWidth(detailLabel.stringValue, font: fontDetail))
        return NSSize(width: min(480, 30 + 18 + 9 + textW + 30), height: 52)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(titleLabel)
        addSubview(detailLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, detail: String) {
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
        needsLayout = true
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.set()
        Palette.ink.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        iconRect = NSRect(x: 15, y: floor((bounds.height - 18) / 2), width: 18, height: 18)
        drawSymbol("checkmark.circle.fill", in: iconRect, pointSize: 17, weight: .semibold, color: Palette.toastCheck)
    }

    override func layout() {
        super.layout()
        let textX: CGFloat = 42
        let textWidthAvailable = max(10, bounds.width - textX - 16)
        let titleHeight = singleLineHeight(uiFont(12.5, weight: .semibold)) + 1
        let detailHeight = singleLineHeight(uiFont(11, weight: .regular)) + 1
        let total = titleHeight + detailHeight
        let top = floor((bounds.height - total) / 2)
        titleLabel.frame = NSRect(x: textX, y: top, width: textWidthAvailable, height: titleHeight)
        detailLabel.frame = NSRect(x: textX, y: top + titleHeight, width: textWidthAvailable, height: detailHeight)
    }
}
