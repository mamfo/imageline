import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let model = AppModel()
    private var windowController: MainWindowController?
    private var pendingURL: URL?
    private var isCheckingForUpdates = false
    private var isInstallingUpdate = false
    private var automaticUpdateTimer: Timer?

    private let automaticUpdatesKey = "automaticUpdatesEnabled"
    private let lastAutomaticCheckKey = "lastAutomaticUpdateCheck"
    private let automaticCheckInterval: TimeInterval = 6 * 60 * 60

    private var automaticUpdatesEnabled: Bool {
        if UserDefaults.standard.object(forKey: automaticUpdatesKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: automaticUpdatesKey)
    }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController(model: model)
        windowController = controller
        buildMenu()
        controller.present()
        NSApp.activate(ignoringOtherApps: true)

        if let pendingURL {
            self.pendingURL = nil
            model.importPhoto(from: pendingURL)
        }
        startAutomaticUpdates()
    }

    func applicationWillTerminate(_ notification: Notification) {
        automaticUpdateTimer?.invalidate()
        automaticUpdateTimer = nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            windowController?.present()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if let windowController {
            windowController.importPhotoAndPresent(url)
        } else {
            pendingURL = url
        }
    }

    // MARK: Menu

    private func buildMenu() {
        let mainMenu = NSMenu()

        // Application menu.
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Imageline")
        appMenu.addItem(withTitle: "Acerca do Imageline", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let updateItem = appMenu.addItem(withTitle: "Procurar atualizações…", action: #selector(checkForUpdatesAction(_:)), keyEquivalent: "")
        updateItem.target = self
        let automaticUpdatesItem = appMenu.addItem(withTitle: "Atualizações automáticas", action: #selector(toggleAutomaticUpdatesAction(_:)), keyEquivalent: "")
        automaticUpdatesItem.target = self
        automaticUpdatesItem.toolTip = "Quando ligado, as versões novas são transferidas e instaladas sem pedir confirmação."
        appMenu.addItem(.separator())
        let hideItem = appMenu.addItem(withTitle: "Ocultar Imageline", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hideItem.keyEquivalentModifierMask = [.command]
        let hideOthers = appMenu.addItem(withTitle: "Ocultar Outras", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Mostrar Tudo", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let quitItem = appMenu.addItem(withTitle: "Sair do Imageline", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = [.command]
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu.
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "Ficheiro")
        let importItem = fileMenu.addItem(withTitle: "Importar fotografia…", action: #selector(importPhotoAction(_:)), keyEquivalent: "o")
        importItem.target = self
        fileMenu.addItem(.separator())
        let export3D = fileMenu.addItem(withTitle: "Exportar SVG para 3D…", action: #selector(export3DAction(_:)), keyEquivalent: "e")
        export3D.keyEquivalentModifierMask = [.command, .shift]
        export3D.target = self
        let exportStroke = fileMenu.addItem(withTitle: "Exportar SVG em traço…", action: #selector(exportStrokeAction(_:)), keyEquivalent: "")
        exportStroke.target = self
        fileMenu.addItem(.separator())
        let closeItem = fileMenu.addItem(withTitle: "Fechar janela", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        closeItem.keyEquivalentModifierMask = [.command]
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu (standard responders, used by panels and text fields).
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Editar")
        editMenu.addItem(withTitle: "Anular", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Refazer", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Selecionar Tudo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // View menu.
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "Vista")
        let linesItem = viewMenu.addItem(withTitle: "Mostrar linhas", action: #selector(showLinesAction(_:)), keyEquivalent: "1")
        linesItem.keyEquivalentModifierMask = [.command]
        linesItem.target = self
        let originalItem = viewMenu.addItem(withTitle: "Mostrar original", action: #selector(showOriginalAction(_:)), keyEquivalent: "2")
        originalItem.keyEquivalentModifierMask = [.command]
        originalItem.target = self
        viewMenu.addItem(.separator())
        let fullScreen = viewMenu.addItem(withTitle: "Entrar em ecrã inteiro", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // Window menu.
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Janela")
        windowMenu.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Trazer Tudo para a Frente", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func importPhotoAction(_ sender: Any?) {
        model.choosePhoto()
    }

    @objc private func export3DAction(_ sender: Any?) {
        model.export(.printOutline)
    }

    @objc private func exportStrokeAction(_ sender: Any?) {
        model.export(.stroke)
    }

    @objc private func showLinesAction(_ sender: Any?) {
        model.setShowOriginal(false)
    }

    @objc private func showOriginalAction(_ sender: Any?) {
        model.setShowOriginal(true)
    }

    // MARK: Updates

    private func startAutomaticUpdates() {
        automaticUpdateTimer?.invalidate()
        let timer = Timer(timeInterval: automaticCheckInterval, repeats: true) { [weak self] _ in
            self?.performAutomaticUpdateCheckIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        automaticUpdateTimer = timer
        performAutomaticUpdateCheckIfNeeded()
    }

    @objc private func toggleAutomaticUpdatesAction(_ sender: Any?) {
        let newValue = !automaticUpdatesEnabled
        UserDefaults.standard.set(newValue, forKey: automaticUpdatesKey)
        if newValue {
            UserDefaults.standard.removeObject(forKey: lastAutomaticCheckKey)
            performAutomaticUpdateCheckIfNeeded()
        }
    }

    /// Silent background check used at launch and every few hours. Never shows
    /// alerts: it either does nothing or installs a newer release on its own.
    private func performAutomaticUpdateCheckIfNeeded() {
        guard automaticUpdatesEnabled, !isCheckingForUpdates, !isInstallingUpdate else { return }
        if let last = UserDefaults.standard.object(forKey: lastAutomaticCheckKey) as? Date,
           Date().timeIntervalSince(last) < automaticCheckInterval {
            return
        }
        isCheckingForUpdates = true
        UpdateChecker.check { [weak self] result in
            guard let self else { return }
            self.isCheckingForUpdates = false
            switch result {
            case .success(let release):
                if UpdateChecker.isNewer(release.version, than: AppVersion.current) {
                    self.installUpdateSilently(release)
                } else {
                    UserDefaults.standard.set(Date(), forKey: self.lastAutomaticCheckKey)
                }
            case .failure:
                // Stay quiet; the next launch/interval tries again.
                break
            }
        }
    }

    private func installUpdateSilently(_ release: ReleaseInfo) {
        guard !isInstallingUpdate else { return }
        isInstallingUpdate = true
        UpdateInstaller.downloadAndInstall(release: release) { [weak self] result in
            guard let self else { return }
            self.isInstallingUpdate = false
            switch result {
            case .success(let appURL):
                UserDefaults.standard.set(Date(), forKey: self.lastAutomaticCheckKey)
                // If the user already has a photo open, do not interrupt the
                // session: the new version is already on disk and will be used
                // the next time the app starts.
                if self.canRelaunchWithoutInterruptingWork() {
                    self.relaunch(at: appURL)
                }
            case .failure:
                // Silent failure: retry on the next launch.
                break
            }
        }
    }

    private func canRelaunchWithoutInterruptingWork() -> Bool {
        !model.hasPhoto && !model.isGenerating && NSApp.modalWindow == nil
    }

    private func relaunch(at appURL: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
            guard error == nil else {
                self?.isInstallingUpdate = false
                return
            }
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    @objc private func checkForUpdatesAction(_ sender: Any?) {
        guard !isCheckingForUpdates, !isInstallingUpdate else { return }
        isCheckingForUpdates = true
        UpdateChecker.check { [weak self] result in
            guard let self else { return }
            self.isCheckingForUpdates = false
            self.presentUpdateResult(result)
        }
    }

    private func installUpdateManually(_ release: ReleaseInfo) {
        guard !isInstallingUpdate else { return }
        isInstallingUpdate = true
        UpdateInstaller.downloadAndInstall(release: release) { [weak self] result in
            guard let self else { return }
            self.isInstallingUpdate = false
            UserDefaults.standard.set(Date(), forKey: self.lastAutomaticCheckKey)
            switch result {
            case .success(let appURL):
                self.relaunch(at: appURL)
            case .failure(let error):
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Não foi possível instalar a atualização"
                alert.informativeText = (error as? LocalizedError)?.errorDescription
                    ?? "Tente novamente ou transfira a versão nova do GitHub."
                alert.addButton(withTitle: "Abrir no GitHub")
                alert.addButton(withTitle: "Fechar")
                self.present(alert: alert) { response in
                    if response == .alertFirstButtonReturn {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                }
            }
        }
    }

    private func presentUpdateResult(_ result: Result<ReleaseInfo, Error>) {
        NSApp.activate(ignoringOtherApps: true)

        switch result {
        case .success(let release):
            if UpdateChecker.isNewer(release.version, than: AppVersion.current) {
                let alert = NSAlert()
                alert.alertStyle = .informational
                alert.messageText = "Nova versão disponível: \(release.version)"
                alert.informativeText = """
                Está a usar a versão \(AppVersion.current). A versão \(release.version) já está disponível no GitHub.

                Ao escolher “Atualizar agora”, a atualização é transferida, instalada e a app reabre já na versão nova. Os seus ajustes mantêm-se.
                """
                alert.addButton(withTitle: "Atualizar agora")
                alert.addButton(withTitle: "Ver no GitHub")
                alert.addButton(withTitle: "Agora não")
                present(alert: alert) { [weak self] response in
                    switch response {
                    case .alertFirstButtonReturn:
                        self?.installUpdateManually(release)
                    case .alertSecondButtonReturn:
                        NSWorkspace.shared.open(release.htmlURL)
                    default:
                        break
                    }
                }
            } else {
                let alert = NSAlert()
                alert.alertStyle = .informational
                alert.messageText = "O Imageline está atualizado"
                alert.informativeText = "Está a usar a versão mais recente (\(AppVersion.current))."
                alert.addButton(withTitle: "OK")
                present(alert: alert) { _ in }
            }

        case .failure(let error):
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Não foi possível verificar atualizações"
            if let urlError = error as? URLError {
                switch urlError.code {
                case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .timedOut:
                    alert.informativeText = "Verifique a ligação à Internet e tente novamente."
                default:
                    alert.informativeText = "Não foi possível contactar o GitHub. Tente novamente mais tarde."
                }
            } else {
                alert.informativeText = (error as? LocalizedError)?.errorDescription
                    ?? "Tente novamente mais tarde."
            }
            alert.addButton(withTitle: "OK")
            present(alert: alert) { _ in }
        }
    }

    private func present(alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = windowController?.window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(checkForUpdatesAction(_:)):
            return !isCheckingForUpdates && !isInstallingUpdate
        case #selector(toggleAutomaticUpdatesAction(_:)):
            menuItem.state = automaticUpdatesEnabled ? .on : .off
            return true
        case #selector(export3DAction(_:)), #selector(exportStrokeAction(_:)):
            return model.canExport
        case #selector(showLinesAction(_:)):
            if model.photo == nil { return false }
            menuItem.state = model.showOriginal ? .off : .on
            return true
        case #selector(showOriginalAction(_:)):
            if model.photo == nil { return false }
            menuItem.state = model.showOriginal ? .on : .off
            return true
        default:
            return true
        }
    }
}
