import AppKit
import ServiceManagement
import TapTaDaCore

final class Preferences: NSObject, NSToolbarDelegate, NSWindowDelegate {
    private let model: LibraryController
    private let shortcut: Shortcut
    private let corner: HotCorner
    private let options = LauncherOptions.shared
    private let keys = SettingsPage.popup([], 174, "显示或隐藏启动台")
    private let login = NSSwitch()
    private let loginHelp = NSButton(title: "登录项设置…", target: nil, action: nil)
    private let menuBarIcon = NSSwitch()
    private let dockIcon = NSSwitch()
    var setMenuBarIcon: ((Bool) -> Void)?
    private let pinch = NSSwitch()
    private let corners = SettingsPage.popup(Corner.allCases.map(\.title), 98, "屏幕边角")
    private let modifiers = SettingsPage.popup(CornerKey.allCases.map(\.title), 112, "触发角修饰键")
    private var shortcutNote: NSTextField!
    private let screens = SettingsPage.popup(["跟随鼠标", "主显示器"], 155, "显示器")
    private let startPage = SettingsPage.popup(["上次停留的页面", "第一页"], 155, "打开时显示")
    private let speed = SettingsPage.popup(AnimationSpeed.allCases.map(\.title), 155, "动画速度")
    private let columns = SettingsPage.popup(GridSize.columnRange.map { "\($0) 列" }, 82, "每页列数")
    private let rows = SettingsPage.popup(GridSize.rowRange.map { "\($0) 行" }, 82, "每页行数")
    private let preview = GridPreview()
    private let capacity = NSTextField(labelWithString: "")
    private let resetGrid = NSButton(title: "恢复默认网格", target: nil, action: nil)
    private let summary = NSTextField(labelWithString: "")
    private let unhide = NSPopUpButton(frame: .zero, pullsDown: true)
    private let restore = NSButton(title: "还原…", target: nil, action: nil)
    private let scan = NSButton(title: "重新扫描", target: nil, action: nil)
    private let sections = [("general", "通用", "gearshape"), ("layout", "布局与动画", "square.grid.3x3"),
                            ("apps", "应用管理", "square.stack.3d.up")]
    private let pages = [SettingsPage(), SettingsPage(), SettingsPage()]
    private let versionLabel = NSTextField(labelWithString: "")
    private var bindings: [KeyBinding] = []
    private let toolbar = NSToolbar(identifier: "TapTaDaSettings")
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 506, height: 450),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)

    init(model: LibraryController, shortcut: Shortcut, corner: HotCorner,
         version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) {
        self.model = model
        self.shortcut = shortcut
        self.corner = corner
        super.init()
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.title = "TapTaDa 设置"
        window.toolbarStyle = .preference
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar
        window.center()

        let view = window.contentView!
        for page in pages {
            view.addSubview(page)
            NSLayoutConstraint.activate([
                page.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
                page.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
                page.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22)
            ])
        }
        versionLabel.stringValue = "TapTaDa \(version ?? "开发版")"
        versionLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(versionLabel)
        NSLayoutConstraint.activate([
            versionLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            versionLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14)
        ])

        makeGeneral(pages[0])
        makeLayout(pages[1])
        makeManagement(pages[2])
        selectSection(0)
        model.layoutUpdated = { [weak self] in
            if let self, self.window.isVisible { self.updateLibrary() }
        }
    }

    private func bind(_ control: NSControl, _ action: Selector) {
        control.target = self
        control.action = action
    }

    private func makeGeneral(_ page: SettingsPage) {
        bind(login, #selector(changeLogin))
        bind(loginHelp, #selector(showLoginSettings))
        bind(menuBarIcon, #selector(changeMenuBarIcon))
        bind(dockIcon, #selector(changeDockIcon))
        bind(keys, #selector(changeKey))
        bind(pinch, #selector(changePinch))
        bind(corners, #selector(changeCorner))
        bind(modifiers, #selector(changeCorner))
        login.setAccessibilityLabel("登录时在后台启动 TapTaDa")
        page.group([
            SettingsPage.row("登录时启动", loginHelp, login, detail: "登录 Mac 后在后台运行，不自动展开启动台。"),
            SettingsPage.row("显示或隐藏启动台", keys)
        ])
        page.group([
            SettingsPage.row("在菜单栏显示图标", menuBarIcon, detail: "点按可显示或隐藏启动台，右键点按打开快捷菜单。"),
            SettingsPage.row("在程序坞（Dock）显示图标", dockIcon, detail: "关闭后，TapTaDa 也会从 ⌘ Tab 应用切换器中隐藏。")
        ])
        page.group([
            SettingsPage.row("触发角", modifiers, corners),
            SettingsPage.row("四指捏合手势", pinch, detail: "捏合打开，张开关闭。实验性功能。")
        ])
        shortcutNote = page.note("")
    }

    private func makeLayout(_ page: SettingsPage) {
        bind(columns, #selector(changeGrid))
        bind(rows, #selector(changeGrid))
        bind(resetGrid, #selector(useDefaultGrid))
        for button in [screens, startPage, speed] { bind(button, #selector(changeAppearance)) }
        let grid = NSStackView(views: [columns, rows])
        let top = NSTextField(labelWithString: "每页网格")
        top.font = .systemFont(ofSize: 13, weight: .medium)
        capacity.font = .systemFont(ofSize: 12)
        capacity.textColor = .secondaryLabelColor
        let description = NSStackView(views: [top, capacity])
        description.orientation = .vertical
        description.alignment = .leading
        description.spacing = 6
        let inputs = NSStackView(views: [grid, resetGrid])
        inputs.orientation = .vertical
        inputs.alignment = .trailing
        inputs.spacing = 8
        let header = NSStackView(views: [preview, description, NSView(), inputs])
        header.spacing = 14
        header.alignment = .centerY
        header.heightAnchor.constraint(equalToConstant: 108).isActive = true
        page.group([header])
        page.group([
            SettingsPage.row("显示器", screens),
            SettingsPage.row("打开时显示", startPage),
            SettingsPage.row("动画速度", speed)
        ])
        page.note("调整网格会同时改变图标大小。放不下的应用会顺延到新页，原来的分页和文件夹会保留。")
    }

    private func makeManagement(_ page: SettingsPage) {
        bind(scan, #selector(rescan))
        bind(restore, #selector(restoreLayout))
        let files = NSButton(title: "在访达中显示", target: self, action: #selector(revealFiles))
        let heading = NSTextField(labelWithString: "应用与文件夹")
        heading.font = .systemFont(ofSize: 13, weight: .medium)
        summary.font = .systemFont(ofSize: 12)
        summary.textColor = .secondaryLabelColor
        let info = NSStackView(views: [heading, summary])
        info.orientation = .vertical
        info.alignment = .leading
        info.spacing = 5
        let scanRow = NSStackView(views: [info, NSView(), scan])
        scanRow.alignment = .centerY
        scanRow.heightAnchor.constraint(equalToConstant: 68).isActive = true
        page.group([scanRow, SettingsPage.row("已隐藏的应用", unhide)])
        page.group([
            SettingsPage.row("布局存档", files),
            SettingsPage.row("首次导入的布局", restore, detail: "还原会重置排序、隐藏状态和文件夹。")
        ])
        page.note("TapTaDa 会自动扫描应用程序目录，新安装的应用会追加到末页。还原布局只影响 TapTaDa，不会卸载应用或修改系统启动台。")
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        sections.map { .init($0.0) }
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarSelectableItemIdentifiers(toolbar) + [.flexibleSpace]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + toolbarSelectableItemIdentifiers(toolbar) + [.flexibleSpace]
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let index = sections.firstIndex(where: { $0.0 == identifier.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        let (_, name, icon) = sections[index]
        item.label = name
        item.image = NSImage(systemSymbolName: icon, accessibilityDescription: name)
        item.target = self
        item.action = #selector(switchTab(_:))
        item.tag = index
        return item
    }

    @objc private func switchTab(_ sender: NSToolbarItem) { selectSection(sender.tag) }
    func selectSection(_ index: Int) {
        for i in pages.indices { pages[i].isHidden = i != index }
        toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(sections[index].0)
        // Keep the toolbar in place as the content changes height.
        var frame = window.frame
        let footerHeight = versionLabel.intrinsicContentSize.height + 16
        let change = (index == 0 ? 450.0 : 349.0) + footerHeight - window.contentLayoutRect.height
        if change != 0 {
            frame.origin.y -= change
            frame.size.height += change
            window.setFrame(frame, display: true, animate: window.isVisible && Motion.enabled)
        }
        window.recalculateKeyViewLoop()
    }

    func show() {
        update()
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { updateLogin() }

    func update() {
        updateLogin()
        menuBarIcon.state = options.showMenuBarIcon ? .on : .off
        dockIcon.state = options.showDockIcon ? .on : .off
        updateBindings()
        updateLibrary()
        corners.selectItem(at: options.corner.rawValue)
        modifiers.selectItem(at: options.modifier.rawValue)
        modifiers.isEnabled = options.corner != .off
        screens.selectItem(at: options.mainScreen ? 1 : 0)
        startPage.selectItem(at: options.firstPage ? 1 : 0)
        speed.selectItem(at: options.animation.rawValue)
        pinch.state = Trackpad.shared.enabled ? .on : .off
    }

    private func updateLogin() {
        let status = SMAppService.mainApp.status
        login.state = status == .enabled ? .on : .off
        loginHelp.isHidden = status != .requiresApproval
    }

    private func updateBindings() {
        bindings = KeyBinding.presets
        if !bindings.contains(shortcut.current) { bindings.insert(shortcut.current, at: 0) }
        keys.removeAllItems()
        keys.addItems(withTitles: bindings.map(\.title))
        keys.addItem(withTitle: "自定快捷键…")
        keys.selectItem(at: bindings.firstIndex(of: shortcut.current) ?? 0)
        updateHint()
    }

    private func updateHint() {
        var hints: [String] = []
        if let unavailable = shortcut.unavailable {
            hints.append("“\(unavailable.title)”不可用。当前快捷键为“\(shortcut.current.title)”。")
        }
        if !options.showDockIcon {
            if !options.showMenuBarIcon {
                let way = shortcut.current == .disabled ? "在访达中打开 TapTaDa.app" : "按 \(shortcut.current.title) 唤出启动台"
                hints.append("两个图标都已关闭。\(way)，再按 ⌘ , 打开设置。")
            }
            hints.append("如已将 TapTaDa 固定在程序坞，可将图标拖出程序坞，直到出现“移除”。")
        }
        shortcutNote.stringValue = hints.isEmpty
            ? "指针在选定的屏幕角落停留片刻即可显示或隐藏启动台。若该角落已有系统操作，建议同时指定修饰键。"
            : hints.joined(separator: "\n")
    }

    private func updateLibrary() {
        let lib = model.library
        let grid = lib.grid
        preview.grid = grid
        columns.selectItem(at: grid.columns - GridSize.columnRange.lowerBound)
        rows.selectItem(at: grid.rows - GridSize.rowRange.lowerBound)
        columns.isEnabled = model.ready
        rows.isEnabled = model.ready
        resetGrid.isEnabled = grid != .standard
        capacity.stringValue = "最多 \(grid.capacity) 项"
        summary.stringValue = "\(lib.visibleApps.count) 个应用，\(lib.folders.count) 个文件夹，共 \(lib.pages.count) 页"
        unhide.removeAllItems()
        unhide.addItem(withTitle: lib.hidden.isEmpty ? "无隐藏应用" : "恢复应用（\(lib.hidden.count)）")
        for id in lib.hidden.sorted(by: { lib.title($0).localizedStandardCompare(lib.title($1)) == .orderedAscending }) {
            unhide.menu?.addAction(lib.title(id)) { [weak self] in self?.unhideApps(id) }
        }
        if lib.hidden.count > 1 {
            unhide.menu?.addItem(.separator())
            unhide.menu?.addAction("全部恢复") { [weak self] in self?.unhideApps(nil) }
        }
        unhide.isEnabled = !lib.hidden.isEmpty
        restore.isEnabled = model.ready && FileManager.default.fileExists(atPath: LayoutStorage.standard.original.path)
        scan.isEnabled = model.ready
    }

    @objc private func changeKey() {
        defer { updateBindings() }
        let index = keys.indexOfSelectedItem
        guard let key = bindings.indices.contains(index) ? bindings[index] : recordKey() else { return }
        if !shortcut.select(key) {
            let alert = NSAlert()
            alert.messageText = "无法使用“\(key.title)”"
            alert.informativeText = "这个组合可能已被系统或其他应用占用。原有快捷键未更改。"
            alert.runModal()
        }
    }

    private func recordKey() -> KeyBinding? {
        let prompt = NSAlert()
        prompt.messageText = "请按下新的快捷键"
        prompt.informativeText = "按住 ⌘、⌥ 或 ⌃ 并按另一个键，也可以单独使用 F1 至 F20。按 Esc 取消。"
        prompt.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        var result: KeyBinding?
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !event.isARepeat else { return nil }
            if event.keyCode == 53 {
                NSApp.stopModal()
            } else if let next = KeyBinding.capture(code: Int(event.keyCode), flags: event.modifierFlags,
                                                    characters: event.charactersIgnoringModifiers) {
                result = next
                NSApp.stopModal()
            } else { NSSound.beep() }
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        prompt.runModal()
        return result
    }

    @objc private func changeMenuBarIcon() {
        options.showMenuBarIcon = menuBarIcon.state == .on
        setMenuBarIcon?(options.showMenuBarIcon)
        updateHint()
    }

    @objc private func changeDockIcon() {
        let showIcon = dockIcon.state == .on
        guard NSApp.setActivationPolicy(showIcon ? .regular : .accessory) else {
            dockIcon.state = options.showDockIcon ? .on : .off
            let alert = NSAlert()
            alert.messageText = "无法更改程序坞图标"
            alert.informativeText = "已保留原来的设置。请重新打开 TapTaDa 后再试。"
            alert.runModal()
            return
        }
        options.showDockIcon = showIcon
        updateHint()
        // Changing activation policy can hide the current key window.
        DispatchQueue.main.async { [weak self] in self?.show() }
    }

    @objc func changeLogin() {
        do {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() }
            else if service.status != .requiresApproval { try service.register() }
            if service.status == .requiresApproval { showLoginSettings() }
        } catch { NSAlert(error: error).runModal() }
        updateLogin()
    }

    @objc private func showLoginSettings() { SMAppService.openSystemSettingsLoginItems() }

    @objc private func changeCorner() {
        options.corner = Corner(rawValue: corners.indexOfSelectedItem) ?? .off
        options.modifier = CornerKey(rawValue: modifiers.indexOfSelectedItem) ?? .none
        modifiers.isEnabled = options.corner != .off
        corner.configure()
    }

    @objc private func changeAppearance() {
        options.animation = AnimationSpeed(rawValue: speed.indexOfSelectedItem) ?? .standard
        options.mainScreen = screens.indexOfSelectedItem == 1
        options.firstPage = startPage.indexOfSelectedItem == 1
    }

    @objc private func useDefaultGrid() { resize(to: .standard) }

    @objc private func changeGrid() {
        resize(to: GridSize(columns: GridSize.columnRange.lowerBound + columns.indexOfSelectedItem,
                            rows: GridSize.rowRange.lowerBound + rows.indexOfSelectedItem))
    }

    private func resize(to size: GridSize) {
        guard model.ready, model.library.grid != size else { return }
        var next = model.library
        next.resizeGrid(size)
        model.apply(next)
        updateLibrary()
    }

    @objc private func revealFiles() {
        NSWorkspace.shared.activateFileViewerSelecting([LayoutStorage.standard.current])
    }

    @objc private func changePinch() {
        defer { pinch.state = Trackpad.shared.enabled ? .on : .off }
        if pinch.state == .on {
            let alert = NSAlert()
            alert.messageText = "启用四指手势？"
            alert.informativeText = "TapTaDa 会通过非公开系统接口在本机识别触控板手势，不保存触点数据。系统更新可能影响兼容性。如果系统已有捏合手势，请先在系统设置中关闭对应手势，以免同时触发。"
            alert.addButton(withTitle: "启用")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            if !Trackpad.shared.start() {
                let unavailable = NSAlert()
                unavailable.messageText = "未找到兼容的触控板。仍可使用快捷键或程序坞。"
                unavailable.runModal()
            }
        } else {
            Trackpad.shared.stop()
        }
        UserDefaults.standard.set(Trackpad.shared.enabled, forKey: "pinch")
    }

    @objc private func rescan() {
        scan.isEnabled = false
        scan.title = "正在扫描…"
        model.refresh(force: true) { [weak self] in
            self?.scan.title = "重新扫描"
            self?.updateLibrary()
        }
    }

    private func unhideApps(_ id: String?) {
        var next = model.library
        next.restoreHidden(id)
        model.apply(next)
    }

    @objc private func restoreLayout() {
        let alert = NSAlert()
        alert.messageText = "还原第一次导入的启动台布局？"
        alert.informativeText = "TapTaDa 中做过的排列、网格、改名和隐藏将被重置。之后安装的应用会追加到末页。"
        alert.addButton(withTitle: "还原")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn { model.restoreOriginal() }
    }
}
