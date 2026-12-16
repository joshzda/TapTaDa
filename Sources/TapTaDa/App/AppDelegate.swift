import AppKit
import Carbon.HIToolbox
import TapTaDaCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = LibraryController()
    private let shortcut = Shortcut()
    private let corner = HotCorner()
    private let menuBar = MenuBarIcon()
    private lazy var board = Board(model: model)
    private lazy var window = BoardWindow(board: board)
    private lazy var cover = MenuCover()
    private lazy var preferences: Preferences = {
        let panel = Preferences(model: model, shortcut: shortcut, corner: corner)
        panel.setMenuBarIcon = { [weak self] in self?.menuBar.setVisible($0) }
        return panel
    }()
    private var showing = false
    private var transition = 0
    private var lastCall = Date.distantPast
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        installMenu()
        menuBar.action = { [weak self] in self?.perform($0) }
        menuBar.makeMenu = { [weak self] in
            guard let self else { return NSMenu() }
            return self.menuBar.menu(showing: self.showing, shortcut: self.shortcut.current,
                                     canScan: self.model.ready, login: SMAppService.mainApp.status)
        }
        menuBar.setVisible(LauncherOptions.shared.showMenuBarIcon)
        board.dismiss = { [weak self] in self?.dismiss() }
        board.launch = { [weak self] in self?.open($0) }
        board.showSettings = { [weak self] in self?.settings() }
        board.showInFinder = { [weak self] url in
            self?.dismiss(animated: false, hide: false)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        cover.board = board
        board.onWallpaper = { [weak self] image in self?.cover.update(image) }
        model.errorHandler = { [weak self] error in self?.report(error) }
        shortcut.action = { [weak self] in self?.toggle() }
        shortcut.start()
        corner.trigger = { [weak self] in self?.toggle() }
        corner.configure()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, NSApp.modalWindow == nil else { return event }
            if self.shortcut.matches(event), !event.isARepeat {
                self.toggle()
                return nil
            }
            // Accessory apps have no application menu to consume these commands.
            if NSApp.activationPolicy() == .accessory,
               event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case ",": self.settings()
                case "w": self.closeWindow()
                case "q": NSApp.terminate(nil)
                default: return event
                }
                return nil
            }
            return event
        }
        Trackpad.shared.action = { [weak self] direction in
            guard let self, NSApp.modalWindow == nil else { return }
            if direction == .inward && !self.showing { self.present() }
            if direction == .outward && self.showing { self.dismiss() }
        }
        if UserDefaults.standard.bool(forKey: "pinch") { _ = Trackpad.shared.start() }
        model.start()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        if !launchedAtLogin { present() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Date().timeIntervalSince(lastCall) > 0.24 { toggle() }
        return false
    }

    func applicationDidResignActive(_ notification: Notification) {
        if showing { dismiss(animated: false, hide: false) }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        Wallpaper.shared.invalidate()
        if showing { dismiss(animated: false) }
    }

    @objc private func spaceChanged() {
        Wallpaper.shared.invalidate()
        if showing && Date().timeIntervalSince(lastCall) > 0.4 { dismiss(animated: false) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        menuBar.setVisible(false)
        corner.stop()
        Trackpad.shared.stop()
        model.flush()
    }

    private func toggle() {
        guard NSApp.modalWindow == nil else { return }
        if showing { dismiss() } else { present() }
    }

    private func present() {
        let screens = NSScreen.screens
        let preferred = LauncherOptions.shared.mainScreen ? screens.first :
            screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        guard let screen = preferred ?? NSScreen.main else { return }
        lastCall = Date()
        transition += 1
        showing = true
        if preferences.window.isVisible { preferences.window.orderOut(nil) }
        model.refresh()
        window.setFrame(screen.frame, display: false)
        cover.align(screen)
        let sequence = transition
        board.prepare(screen) { [weak self] in
            guard let self, self.showing, self.transition == sequence else { return }
            self.showPreparedWindow()
        }
    }

    private func showPreparedWindow() {
        if LauncherOptions.shared.firstPage && board.home.page != 0 { board.turn(0, animated: false) }
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.alphaValue = 1
        cover.alphaValue = 1
        board.content.layer?.removeAnimation(forKey: "zoom")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(board)
        // Leave the menu bar reachable when its button can dismiss the grid.
        if !LauncherOptions.shared.showMenuBarIcon { cover.orderFrontRegardless() }
        if Motion.enabled {
            Motion.zoom(board.content, from: 1.12, duration: 0.23)
            for view in [board as NSView, cover.contentView!] {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.duration = Motion.duration(0.15)
                view.layer?.add(fade, forKey: "entrance")
            }
        }
    }

    private func dismiss(animated: Bool = true, hide: Bool = true) {
        guard showing || window.isVisible else { return }
        showing = false
        transition += 1
        let sequence = transition
        let finish = { [weak self] in
            guard let self, self.transition == sequence else { return }
            self.window.orderOut(nil)
            self.cover.orderOut(nil)
            self.board.reset()
            if hide && NSApp.isActive { NSApp.hide(nil) }
        }
        if animated && Motion.enabled {
            Motion.zoom(board.content, from: 1, to: 1.10, duration: 0.16)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.duration(0.15)
                self.window.animator().alphaValue = 0
                self.cover.animator().alphaValue = 0
            } completionHandler: { finish() }
        } else { finish() }
    }

    private func open(_ app: Application) {
        dismiss(hide: false)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let url = (try? URL(resolvingAliasFileAt: app.url, options: [.withoutUI, .withoutMounting])) ?? app.url
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                self?.model.refresh(force: true)
                self?.report(error)
            }
        }
    }

    private func report(_ error: Error) {
        dismiss(animated: false, hide: false)
        NSApp.activate(ignoringOtherApps: true)
        NSAlert(error: error).runModal()
    }

    private func settings() {
        dismiss(animated: false, hide: false)
        preferences.show()
    }

    private func closeWindow() {
        if showing { dismiss() } else { NSApp.keyWindow?.performClose(nil) }
    }

    private func perform(_ action: MenuBarIcon.Action) {
        switch action {
        case .toggle: toggle()
        case .scan: model.refresh(force: true)
        case .login: preferences.changeLogin()
        case .settings: settings()
        case .about:
            dismiss(animated: false, hide: false)
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: AppVersion.current])
        case .quit: NSApp.terminate(nil)
        }
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addAction(MenuBarIcon.toggleTitle(showing: showing, shortcut: shortcut.current)) {
            [weak self] in self?.toggle()
        }
        menu.addAction("设置…") { [weak self] in self?.settings() }
        return menu
    }

    private func installMenu() {
        let main = NSMenu()
        let application = NSMenu()
        main.addItem(withTitle: "TapTaDa", action: nil, keyEquivalent: "").submenu = application
        application.addAction("关于 TapTaDa") { [weak self] in self?.perform(.about) }
        application.addAction("设置…", key: ",") { [weak self] in self?.settings() }
        application.addItem(.separator())
        application.addAction("关闭", key: "w") { [weak self] in self?.closeWindow() }
        application.addAction("退出 TapTaDa", key: "q") { NSApp.terminate(nil) }
        let edit = NSMenu(title: "编辑")
        main.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        for (title, key, selector) in [("撤销", "z", "undo:"), ("剪切", "x", "cut:"), ("拷贝", "c", "copy:"),
                                       ("粘贴", "v", "paste:"), ("全选", "a", "selectAll:")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        NSApp.mainMenu = main
    }
}
