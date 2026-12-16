import AppKit
import ServiceManagement

/// The button remains a one-click launcher. Build its secondary menu on demand
/// so external changes to Login Items and the current shortcut are reflected.
final class MenuBarIcon: NSObject {
    enum Action { case toggle, scan, login, settings, about, quit }
    private(set) var item: NSStatusItem?
    var action: ((Action) -> Void)?
    var makeMenu: (() -> NSMenu)?

    func setVisible(_ visible: Bool) {
        if !visible {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        guard item == nil else { return }
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item = status
        status.autosaveName = "TapTaDa"
        status.isVisible = true
        guard let button = status.button else { return }
        let image = NSImage(systemSymbolName: "square.grid.3x3", accessibilityDescription: "TapTaDa")
        image?.isTemplate = true
        button.image = image
        button.toolTip = "TapTaDa · 点按显示或隐藏启动台，右键点按打开菜单"
        button.setAccessibilityLabel("TapTaDa")
        button.target = self
        button.action = #selector(click(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    static func opensMenu(on type: NSEvent.EventType?, modifiers: NSEvent.ModifierFlags) -> Bool {
        type == .rightMouseUp || modifiers.contains(.control)
    }

    @objc private func click(_ button: NSStatusBarButton) {
        guard NSApp.modalWindow == nil else { return }
        let event = NSApp.currentEvent
        if Self.opensMenu(on: event?.type, modifiers: event?.modifierFlags ?? []) {
            guard let menu = makeMenu?() else { return }
            let edge = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            button.highlight(true)
            defer { button.highlight(false) }
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: edge), in: button)
        } else {
            action?(.toggle)
        }
    }

    static func toggleTitle(showing: Bool, shortcut: KeyBinding) -> String {
        let title = showing ? "隐藏启动台" : "显示启动台"
        return shortcut == .disabled ? title : "\(title)  \(shortcut.title)"
    }

    func menu(showing: Bool, shortcut: KeyBinding, canScan: Bool, login: SMAppService.Status) -> NSMenu {
        let menu = NSMenu(title: "TapTaDa")
        menu.autoenablesItems = false
        if #available(macOS 14.0, *) {
            menu.addItem(.sectionHeader(title: "TapTaDa"))
        } else {
            menu.addItem(withTitle: "TapTaDa", action: nil, keyEquivalent: "").isEnabled = false
        }
        @discardableResult func add(_ title: String, _ command: Action, key: String = "") -> NSMenuItem {
            menu.addAction(title, key: key) { [weak self] in self?.action?(command) }
        }
        add(Self.toggleTitle(showing: showing, shortcut: shortcut), .toggle)
        add("重新扫描应用", .scan).isEnabled = canScan
        menu.addItem(.separator())
        let loginItem = add(login == .requiresApproval ? "登录时启动（需批准）…" : "登录时启动", .login)
        loginItem.state = login == .enabled ? .on : (login == .requiresApproval ? .mixed : .off)
        add("设置…", .settings, key: ",")
        menu.addItem(.separator())
        add("关于 TapTaDa", .about)
        add("退出 TapTaDa", .quit, key: "q")
        return menu
    }
}
