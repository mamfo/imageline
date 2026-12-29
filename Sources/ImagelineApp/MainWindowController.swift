import AppKit

final class MainWindowController: NSWindowController, NSWindowDelegate {
    let model: AppModel
    private let rootView: RootView

    init(model: AppModel) {
        self.model = model
        self.rootView = RootView(model: model)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Imageline"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Dragging is handled explicitly by the sidebar and main headers so a
        // drag that starts on a slider label never moves the window.
        window.isMovableByWindowBackground = false
        window.backgroundColor = Palette.paper
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = NSSize(width: 1080, height: 720)
        window.tabbingMode = .disallowed

        super.init(window: window)

        window.contentView = rootView
        window.delegate = self
        window.center()

        model.onStateChange = { [weak self] in
            self?.rootView.refreshAll()
        }
        model.onToast = { [weak self] title, detail in
            self?.rootView.showToast(title: title, detail: detail)
        }
        model.onError = { [weak self] message in
            self?.rootView.showError(message)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        rootView.refreshAll()
    }

    func importPhotoAndPresent(_ url: URL) {
        present()
        model.importPhoto(from: url)
    }

    func windowWillClose(_ notification: Notification) {
        // Nothing persistent to flush; the app terminates after the last window
        // closes (see AppDelegate).
    }
}
