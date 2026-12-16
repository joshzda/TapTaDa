import AppKit
import TapTaDaCore

final class Board: Canvas, NSSearchFieldDelegate {
    let model: LibraryController
    var library: Library { model.library }
    var dismiss: (() -> Void)?
    var launch: ((Application) -> Void)?
    var showSettings: (() -> Void)?
    var showInFinder: ((URL) -> Void)?
    var onWallpaper: ((NSImage?) -> Void)?
    let background = NSImageView()
    let content = Canvas()
    let search = SearchBar()
    let settingsButton = NSButton()
    private let grid = Pager()
    private let results = Pager()
    var home: Pager { renderedQuery.isEmpty ? grid : results }
    let group = Pager()
    let folderName = NSTextField()
    let dots = PageDots()
    private let message = NSTextField(labelWithString: "")
    private(set) var screenInsets = NSEdgeInsets()
    private var renderedQuery = ""
    private var generation = 0
    private var folderTransition = 0
    private var hasLayout = false
    private var renaming = false
    private var pinch: CGFloat = 0
    var folder: String?
    var pager: Pager { folder == nil ? home : group }
    var searching: Bool { !search.query.isEmpty }
    var selected: Int? { didSet { updateSelection() } }
    var editing = false { didSet { if oldValue != editing { updateEditing() } } }
    var optionHeld = false { didSet { if oldValue != optionHeld { updateEditing() } } }
    var dragging: DragState?
    var dock = DockTarget()
    var landing: (floating: Tile, destination: Tile)?
    var backgroundPress: BackgroundPress?
    var longPress: DispatchWorkItem?
    var down: (index: Int, point: CGPoint)?
    var pressConsumed = false

    init(model: LibraryController) {
        self.model = model
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        layer?.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.21, blue: 0.32, alpha: 1).cgColor
        background.imageScaling = .scaleAxesIndependently
        addSubview(background)
        addSubview(content)
        for view in [grid, results, search, settingsButton, group, folderName, dots, message] { content.addSubview(view) }
        search.field.delegate = self
        settingsButton.bezelStyle = .recessed
        settingsButton.showsBorderOnlyWhileMouseInside = true
        settingsButton.imagePosition = .imageOnly
        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "TapTaDa 设置")
        settingsButton.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        settingsButton.contentTintColor = .white.withAlphaComponent(0.78)
        settingsButton.toolTip = "TapTaDa 设置（⌘,）"
        settingsButton.setAccessibilityLabel("TapTaDa 设置")
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        folderName.font = .systemFont(ofSize: 32, weight: .regular)
        folderName.textColor = .white
        folderName.alignment = .center
        folderName.drawsBackground = false
        folderName.isBordered = false
        folderName.focusRingType = .none
        folderName.usesSingleLineMode = true
        folderName.lineBreakMode = .byTruncatingTail
        folderName.delegate = self
        folderName.setAccessibilityLabel("文件夹名称")
        message.font = .systemFont(ofSize: 22, weight: .regular)
        message.textColor = NSColor.white.withAlphaComponent(0.85)
        message.alignment = .center
        message.isHidden = true
        dots.jump = { [weak self] in self?.turn($0) }
        grid.activate = { [weak self] in self?.activate($0) }
        results.activate = grid.activate
        group.activate = grid.activate
        model.changed = { [weak self] in self?.reload() }
        model.indexed = { [weak self] in
            guard let self, self.searching else { return }
            self.updateSearch()
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }

    @objc private func openSettings() { showSettings?() }

    func prepare(_ screen: NSScreen, ready: (() -> Void)? = nil) {
        let frame = screen.frame
        let work = screen.visibleFrame
        let insets = NSEdgeInsets(top: frame.maxY - work.maxY, left: work.minX - frame.minX,
                                  bottom: work.minY - frame.minY, right: frame.maxX - work.maxX)
        resize(to: frame.size, insets: insets)
        home.current.first(where: { $0.id == "com.apple.iCal" })?.needsDisplay = true
        generation += 1
        let request = generation
        var firstFrame = ready
        let apply: (NSImage?) -> Void = { [weak self] image in
            guard let self, self.generation == request else { return }
            if self.background.image !== image {
                self.background.image = image
                self.onWallpaper?(image)
            }
            let callback = firstFrame
            firstFrame = nil
            callback?()
        }
        Wallpaper.shared.image(for: screen, completion: apply)
        // Avoid blocking interaction if the OS is switching displays or Spaces.
        if firstFrame != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if firstFrame != nil { apply(nil) }
            }
        }
    }

    func resize(to size: CGSize, insets: NSEdgeInsets) {
        let needsLayout = !hasLayout || content.frame.size != size || !NSEdgeInsetsEqual(screenInsets, insets)
        guard needsLayout else { return }
        frame = CGRect(origin: .zero, size: size)
        content.frame = bounds
        background.frame = bounds
        screenInsets = insets
        hasLayout = true
        reload()
    }

    func reload() {
        guard hasLayout, dragging == nil else { return }
        finishLanding()
        endPress()
        let metrics = GridMetrics(size: bounds.size, insets: screenInsets, grid: library.grid)
        grid.configure(library.pages, at: grid.page, metrics: metrics, library: library)
        results.configure([], at: 0, metrics: metrics, library: library)
        search.frame = metrics.search
        // The recessed bezel draws its symbol slightly above the frame center.
        settingsButton.frame = CGRect(x: metrics.search.maxX + 6, y: metrics.search.minY + 2,
                                      width: 28, height: metrics.search.height)
        message.frame = CGRect(x: 0, y: bounds.midY - 16, width: bounds.width, height: 34)
        if let folder, library.folders[folder] == nil { self.folder = nil }
        displayQuery()
        configureFolder(page: group.page)
        transitionFolder()
        updateEditing()
    }

    // Keep the grid and its page intact underneath search. Typing should not
    // rebuild the folder, background, or the user's original icons.
    private func displayQuery() {
        renderedQuery = search.query
        let active = !renderedQuery.isEmpty
        let matches = active ? model.index.matches(renderedQuery) : []
        results.replaceResults(library.grid.paginate(matches))
        grid.isHidden = active || folder != nil
        results.isHidden = !active
        selected = matches.isEmpty ? nil : 0
        message.isHidden = home.count > 0
        message.stringValue = !model.ready ? "正在读取应用…" : (active ? "未找到结果" : "没有可显示的应用")
    }

    private func configureFolder(page: Int, dropping: String? = nil) {
        guard let folder, let container = library.folders[folder] else { return }
        var largest = container.pages.map(\.count).max() ?? 1
        // Reserve the incoming icon's slot before the opening animation,
        // so a full row can shift without clipping its last icon.
        if let drag = dragging, drag.source.folder != folder {
            largest = min(library.grid.capacity, largest + 1)
        }
        let columns = library.grid.columns
        let rows = max(1, (largest + columns - 1) / columns)
        let metrics = GridMetrics(size: bounds.size, insets: screenInsets, grid: library.grid,
                                  folderRows: rows, folderPaged: container.pages.count > 1)
        group.configure(container.pages, at: page, metrics: metrics, library: library, dropping: dropping)
        if !renaming { folderName.stringValue = container.name }
        let width = min(metrics.folderBox.width, max(300, folderName.intrinsicContentSize.width + 60))
        let top = metrics.folderBox.minY
        folderName.frame = CGRect(x: metrics.centerX - width / 2, y: max(4, top - 65), width: width, height: 46)
    }

    // A drop may arrive while the folder is still opening or closing.
    // Update the strip without touching the panel's transform or opacity.
    func layoutDrop(_ id: String, at result: Location) {
        let page = result.folder.flatMap { library.location(of: $0)?.page } ?? result.page
        grid.configure(library.pages, at: page, metrics: grid.metrics, library: library, dropping: id)
        configureFolder(page: result.page, dropping: id)
        updateDots()
        updateEditing()
    }

    func reset() {
        finishLanding()
        cancelDrag()
        editing = false
        optionHeld = false
        selected = nil
        if folder != nil { closeFolder(animated: false) }
        if searching || search.editing { clearSearch() }
        home.scroll(to: home.page, animated: false)
    }

    func updateDots() {
        let m = pager.metrics
        dots.show(pager.count, page: pager.page, at: CGPoint(x: m.search.midX, y: m.dotsY))
    }

    func updateSelection() {
        for (i, tile) in pager.current.enumerated() { tile.highlighted = i == selected }
    }

    func updateEditing() {
        let active = (editing || optionHeld) && !searching
        for tile in pager.current {
            tile.showRemove = active && !tile.folder
            tile.jiggle(active)
        }
    }

    func turn(_ next: Int, animated: Bool = true) {
        finishLanding()
        if dragging == nil { endPress() }
        if selected != nil { selected = nil }
        let arranging = editing || optionHeld
        if arranging {
            for tile in pager.current { tile.jiggle(false); tile.showRemove = false }
        }
        pager.scroll(to: next, animated: animated)
        updateDots()
        if arranging { updateEditing() }
        if searching && !pager.items.isEmpty { selected = 0 }
    }

    func activate(_ id: String) {
        if let app = library.applications[id] {
            launch?(app)
        } else if library.folders[id] != nil {
            openFolder(id)
        }
    }

    func openFolder(_ id: String, from origin: CGPoint? = nil) {
        guard library.folders[id] != nil else { return }
        finishLanding()
        home.cancelGesture()
        window?.makeFirstResponder(self)
        let source = origin ?? home.items.firstIndex(of: id).map { home.metrics.center($0) }
        selected = nil
        folder = id
        configureFolder(page: 0)
        if let drag = dragging {
            group.current.first { $0.id == drag.id }?.isHidden = true
        }
        transitionFolder(at: source)
        updateEditing()
    }

    func closeFolder(animated: Bool = true) {
        guard let folder else { return }
        finishLanding()
        if renaming { window?.makeFirstResponder(self) }
        group.cancelGesture()
        let index = home.items.firstIndex(of: folder)
        let focus = selected != nil ? index : nil
        self.folder = nil
        if let drag = dragging, drag.source.folder == folder, let index {
            home.current[index].updatePreview(library, excluding: drag.id)
        }
        transitionFolder(at: animated ? index.map { home.metrics.center($0) } : nil)
        selected = focus
        updateEditing()
    }

    private func transitionFolder(at icon: CGPoint? = nil) {
        folderTransition &+= 1
        let sequence = folderTransition
        let opening = folder != nil
        group.alphaValue = 1
        search.isHidden = opening
        settingsButton.isHidden = opening
        updateDots()

        // Keep both grids mounted through the crossfade. An interrupted
        // transition starts from the visible pose and owns its own cleanup.
        let finish = { [weak self] in
            guard let self, self.folderTransition == sequence else { return }
            self.group.isHidden = !opening
            self.folderName.isHidden = !opening
            self.grid.isHidden = opening || self.searching
            self.group.layer?.removeAnimation(forKey: "zoom")
            for view in [self.grid, self.group, self.folderName] {
                view.layer?.removeAnimation(forKey: "fade")
            }
            if !opening { self.group.reset() }
        }
        guard let icon, Motion.enabled else { finish(); return }
        grid.isHidden = false
        group.isHidden = false
        folderName.isHidden = false
        let offset = CGPoint(x: icon.x - group.frame.midX, y: icon.y - group.frame.midY)
        let scale = min(0.24, grid.metrics.icon / group.frame.width)
        CATransaction.begin()
        CATransaction.setCompletionBlock(finish)
        Motion.zoom(group, from: opening ? scale : 1, to: opening ? 1 : scale,
                    offset: opening ? offset : .zero, destination: opening ? .zero : offset,
                    duration: opening ? 0.26 : 0.23)
        Motion.fade(grid, visible: !opening, duration: 0.18)
        Motion.fade(group, visible: opening, duration: opening ? 0.15 : 0.22)
        Motion.fade(folderName, visible: opening, duration: 0.16)
        CATransaction.commit()
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        if obj.object as? NSTextField === folderName { renaming = true }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if obj.object as? NSTextField === folderName, let id = folder {
            renaming = false
            var next = library
            next.rename(id, folderName.stringValue)
            if next != library { model.apply(next) }
            folderName.stringValue = library.title(id)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if obj.object as? NSTextField === search.field { syncComposition() }
    }

    func updateSearch() {
        guard hasLayout, dragging == nil else { return }
        finishLanding()
        if editing { editing = false }
        if down != nil || backgroundPress != nil { endPress() }
        if selected != nil { selected = nil }
        if home === grid {
            grid.cancelGesture()
            if optionHeld { updateEditing() }
        }
        displayQuery()
        updateDots()
        if optionHeld && !searching { updateEditing() }
    }

    func syncComposition() {
        if search.query != renderedQuery { updateSearch() }
    }

    func clearSearch() {
        search.field.abortEditing()
        search.field.stringValue = ""
        window?.makeFirstResponder(self)
        updateSearch()
    }

    func focusSearch() {
        if folder != nil { closeFolder(animated: false) }
        window?.makeFirstResponder(search.field)
    }

    func escape() {
        if dragging != nil { cancelDrag(animated: true) }
        else if backgroundPress != nil { endPress() }
        else if editing { editing = false }
        else if searching { clearSearch() }
        else if folder != nil { closeFolder() }
        else { dismiss?() }
    }

    /// The field editor handles marked text, IME candidates and standard edit commands.
    func consume(_ event: NSEvent) -> Bool {
        let key = event.keyCode
        let command = event.modifierFlags.contains(.command)
        if renaming || folderName.currentEditor() != nil {
            if (folderName.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            if key == 53 || key == 36 || key == 76 {
                if key == 53, let folder { folderName.stringValue = library.title(folder) }
                window?.makeFirstResponder(self)
                return true
            }
            return false
        }
        if search.hasMarkedText { return false }
        if key == 53 { escape(); return true }
        if dragging != nil || backgroundPress != nil { return true }
        if command {
            switch key {
            case 123, 124: turn(pager.page + (key == 123 ? -1 : 1))
            case 3: focusSearch(); search.field.selectText(nil)
            case 9: if !search.editing { focusSearch() }; return false
            case 36, 76:
                if let selected, pager.items.indices.contains(selected),
                   let app = library.applications[pager.items[selected]] { showInFinder?(app.url) }
            default: return false
            }
            return true
        }
        switch key {
        case 36, 76:
            if let selected, pager.items.indices.contains(selected) { activate(pager.items[selected]) }
        case 123, 124, 125, 126, 48:
            if search.editing && (key == 123 || key == 124) && event.modifierFlags.contains(.shift) { return false }
            let step = key == 125 ? library.grid.columns : key == 126 ? -library.grid.columns :
                (key == 123 || (key == 48 && event.modifierFlags.contains(.shift)) ? -1 : 1)
            moveSelection(step)
        case 116, 121: turn(pager.page + (key == 116 ? -1 : 1))
        case 115, 119: turn(key == 115 ? 0 : pager.count - 1)
        default:
            if !search.editing, !event.modifierFlags.contains(.control),
               !event.modifierFlags.contains(.function), event.characters?.isEmpty == false,
               key != 51 && key != 117 { focusSearch() }
            return false
        }
        return true
    }

    private func moveSelection(_ step: Int) {
        guard !pager.items.isEmpty else { return }
        guard let selected else { self.selected = 0; return }
        let proposed = selected + step
        if proposed < 0, pager.page > 0 {
            turn(pager.page - 1)
            self.selected = max(0, pager.items.count - 1)
        } else if proposed >= pager.items.count, pager.page + 1 < pager.count {
            turn(pager.page + 1)
            self.selected = 0
        } else {
            self.selected = min(pager.items.count - 1, max(0, proposed))
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard dragging == nil, backgroundPress == nil, down == nil else { return }
        if pager.count > 1, event.momentumPhase.isEmpty { finishLanding() }
        let current = pager
        current.wheel(event) { [weak self, weak current] next in
            guard let self, current === self.pager else { return }
            self.finishSwipe(next)
        }
    }

    func finishSwipe(_ next: Int) {
        if next == pager.page || !(0..<pager.count).contains(next) {
            // A cancelled swipe or edge bounce keeps the keyboard selection.
            pager.scroll(to: pager.page)
        } else {
            turn(next)
        }
    }

    override func magnify(with event: NSEvent) {
        if event.phase.contains(.began) { pinch = 0 }
        pinch += event.magnification
        if pinch > 0.22 { pinch = 0; dismiss?() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if hit === dots || hit === settingsButton || hit.isDescendant(of: search) { return hit }
        if folder != nil, hit === folderName || hit.isDescendant(of: folderName) { return hit }
        return self
    }
}
