import AppKit
import UniformTypeIdentifiers
import ImagelineCore

enum ExportKind {
    case printOutline
    case stroke

    var mode: SVGExportMode {
        switch self {
        case .printOutline: return .printOutline
        case .stroke: return .stroke
        }
    }

    var fileSuffix: String {
        switch self {
        case .printOutline: return "-3d.svg"
        case .stroke: return "-linhas.svg"
        }
    }

    var panelTitle: String {
        switch self {
        case .printOutline: return "Exportar SVG para 3D"
        case .stroke: return "Exportar SVG em traço"
        }
    }

    var successTitle: String {
        switch self {
        case .printOutline: return "SVG para 3D exportado"
        case .stroke: return "SVG em traço exportado"
        }
    }
}

/// UI-agnostic application state. All mutation happens on the main thread;
/// heavy line tracing and SVG outline expansion run on a background queue.
final class AppModel {

    // MARK: State

    private(set) var photo: LoadedPhoto?
    private(set) var artwork: LineArtwork?
    private(set) var settings = LineArtSettings()
    private(set) var isGenerating = false
    private(set) var isExporting = false
    private(set) var showOriginal = false

    /// Called whenever any observable state changes.
    var onStateChange: (() -> Void)?
    /// Called after a successful SVG export.
    var onToast: ((_ title: String, _ detail: String) -> Void)?
    /// Called when loading, tracing or exporting fails.
    var onError: ((String) -> Void)?

    // MARK: Derived state

    var hasPhoto: Bool { photo != nil }

    var hasArtwork: Bool {
        guard let artwork else { return false }
        return !artwork.isEmpty
    }

    var canExport: Bool {
        hasArtwork && !isExporting && !isGenerating
    }

    var pieceWidthMM: Double {
        if let artwork, !artwork.isEmpty {
            return artwork.settingsUsed.widthMM
        }
        return settings.clamped().widthMM
    }

    var pieceHeightMM: Double {
        if let artwork, !artwork.isEmpty {
            return artwork.pieceHeightMM
        }
        if let photo, photo.sourceWidth > 0 {
            let clamped = settings.clamped()
            return clamped.widthMM * Double(photo.sourceHeight) / Double(photo.sourceWidth)
        }
        return settings.clamped().widthMM
    }

    var dimensionsText: String {
        Fmt.dimensions(width: pieceWidthMM, height: pieceHeightMM)
    }

    /// Aspect ratio of the whole sheet (piece + margins) to fit in the preview.
    var sheetAspectRatio: CGFloat {
        if let artwork, artwork.sheetWidthMM > 0, artwork.sheetHeightMM > 0 {
            return CGFloat(artwork.sheetWidthMM / artwork.sheetHeightMM)
        }
        if let photo, photo.sourceWidth > 0 {
            let clamped = settings.clamped()
            let height = clamped.widthMM * Double(photo.sourceHeight) / Double(photo.sourceWidth)
            return CGFloat((clamped.widthMM + 2 * clamped.marginMM) / (height + 2 * clamped.marginMM))
        }
        return 0.8
    }

    // MARK: Private work state

    private var pendingWork: DispatchWorkItem?
    private var generationToken = UUID()
    /// Cached Vision subject isolation for the current photo. Slider changes
    /// reuse it; it is cleared when another photo is imported.
    private var subjectAnalysis: SubjectAnalysis?

    private func notify() {
        onStateChange?()
    }

    // MARK: Import

    func choosePhoto() {
        let panel = NSOpenPanel()
        panel.title = "Escolher fotografia"
        panel.prompt = "Importar"
        panel.message = "Escolha uma fotografia para transformar em linhas."
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            importPhoto(from: url)
        }
    }

    func importPhoto(from url: URL) {
        do {
            let loaded = try ImageLoader.load(from: url)
            pendingWork?.cancel()
            generationToken = UUID()
            photo = loaded
            artwork = nil
            subjectAnalysis = nil
            showOriginal = false
            isGenerating = false
            scheduleRegeneration(immediate: true)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription
                ?? "Não foi possível abrir a fotografia."
            onError?(message)
        }
    }

    // MARK: Settings

    func updateSetting(_ keyPath: WritableKeyPath<LineArtSettings, Double>, to value: Double) {
        let oldValue = settings[keyPath: keyPath]
        guard abs(oldValue - value) > 1e-9 else { return }
        settings[keyPath: keyPath] = value
        if photo != nil {
            scheduleRegeneration()
        }
    }

    func resetAdjustments() {
        guard photo != nil else { return }
        let fresh = LineArtSettings()
        var updated = settings
        updated.detail = fresh.detail
        updated.smoothness = fresh.smoothness
        updated.cleanup = fresh.cleanup
        guard updated != settings else { return }
        settings = updated
        scheduleRegeneration()
    }

    func setFocusOnSubjects(_ enabled: Bool) {
        guard settings.focusOnSubjects != enabled else { return }
        settings.focusOnSubjects = enabled
        if photo != nil {
            scheduleRegeneration()
        }
    }

    func setStyle(_ style: ArtStyle) {
        guard settings.style != style else { return }
        settings.style = style
        if photo != nil {
            scheduleRegeneration()
        } else {
            notify()
        }
    }

    func setShowOriginal(_ value: Bool) {
        guard showOriginal != value else { return }
        showOriginal = value
        notify()
    }

    // MARK: Generation

    private func scheduleRegeneration(immediate: Bool = false) {
        guard let photo else { return }
        pendingWork?.cancel()

        let snapshot = settings.clamped()
        let token = UUID()
        generationToken = token
        isGenerating = true
        notify()

        let image = photo.image
        // Read the cache on the main thread before dispatching. When focus is
        // enabled for the first time, Vision runs once on the background queue
        // and its mask is cached for all subsequent slider adjustments.
        let cachedAnalysis = snapshot.focusOnSubjects ? subjectAnalysis : nil

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var analysis: SubjectAnalysis? = cachedAnalysis
            if snapshot.focusOnSubjects, analysis == nil {
                analysis = LineArtist.analyzeSubjects(image: image)
            }
            let result = LineArtist.generate(
                image: image,
                settings: snapshot,
                subjectAnalysis: snapshot.focusOnSubjects ? analysis : nil
            )
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generationToken == token else { return }
                if snapshot.focusOnSubjects, cachedAnalysis == nil {
                    self.subjectAnalysis = analysis
                }
                self.artwork = result
                self.isGenerating = false
                self.notify()
            }
        }
        pendingWork = work

        let delay: DispatchTimeInterval = immediate ? .milliseconds(0) : .milliseconds(120)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: Export

    func export(_ kind: ExportKind) {
        guard let artwork, !artwork.isEmpty, !isExporting, !isGenerating else { return }

        let isEngraving = artwork.style == .engraving
        let panel = NSSavePanel()
        panel.title = isEngraving
            ? (kind == .printOutline ? "Exportar gravura para 3D" : "Exportar contornos da gravura")
            : kind.panelTitle
        panel.prompt = "Exportar"
        if isEngraving {
            panel.message = kind == .printOutline
                ? "Gravura preto e branco em formas fechadas, pronta a extrudar num programa de modelação 3D."
                : "Contornos vetoriais da gravura, sem preenchimento."
        } else {
            panel.message = kind == .printOutline
                ? "Contorno preenchido, pronto a extrudar num programa de modelação 3D."
                : "Um único caminho contínuo, sem preenchimento."
        }
        panel.allowedContentTypes = [.svg]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let suffix: String
        if isEngraving {
            suffix = kind == .printOutline ? "-gravura-3d.svg" : "-gravura-contornos.svg"
        } else {
            suffix = kind.fileSuffix
        }
        panel.nameFieldStringValue = (photo?.baseName ?? "imageline") + suffix

        guard panel.runModal() == .OK, let chosenURL = panel.url else { return }
        let destination = chosenURL.pathExtension.lowercased() == "svg"
            ? chosenURL
            : chosenURL.appendingPathExtension("svg")

        isExporting = true
        notify()

        let exportKind = kind
        let art = artwork
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failureMessage: String?
            do {
                try SVGExporter.write(artwork: art, mode: exportKind.mode, to: destination)
            } catch {
                failureMessage = (error as? LocalizedError)?.errorDescription
                    ?? "Não foi possível guardar o ficheiro."
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isExporting = false
                self.notify()
                if let failureMessage {
                    self.onError?(failureMessage)
                } else {
                    let successTitle = isEngraving
                        ? (exportKind == .printOutline ? "Gravura 3D exportada" : "Contornos exportados")
                        : exportKind.successTitle
                    self.onToast?(successTitle, destination.lastPathComponent)
                }
            }
        }
    }
}
