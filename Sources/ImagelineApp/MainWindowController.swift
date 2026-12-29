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
        Self.center(window, onActiveScreen: true)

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

    /// Centers the window on the screen that contains the pointer (the screen
    /// the user is looking at). NSWindow.center() can pick a secondary display
    /// and leave the window apparently "missing" on multi-monitor setups.
    private static func center(_ window: NSWindow, onActiveScreen: Bool) {
        let pointer = NSEvent.mouseLocation
        let pointerScreen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        let target = (onActiveScreen ? pointerScreen : nil) ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = target?.visibleFrame else {
            window.center()
            return
        }
        let size = window.frame.size
        let origin = NSPoint(
            x: floor(visible.midX - size.width / 2),
            y: floor(visible.midY - size.height / 2)
        )
        window.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    func present() {
        showWindow(nil)
        // Bring an existing window back if it ended up off every screen (for
        // example after disconnecting an external monitor).
        if let window {
            let isOnSomeScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(window.frame) }
            if !isOnSomeScreen {
                Self.center(window, onActiveScreen: true)
            }
        }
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
