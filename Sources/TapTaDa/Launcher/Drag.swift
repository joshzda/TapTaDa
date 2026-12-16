import AppKit
import TapTaDaCore

struct BackgroundPress {
    let origin: CGPoint
    let time: TimeInterval
    var lastX: CGFloat
    var moved = false
    var panning = false
}

struct DockTarget {
    var contains: (CGPoint) -> Bool

    init() {
        // The inset includes empty space at both ends. Hit-test each point,
        // but only look up the owning process when the window changes.
        var lastHit: (number: Int, isDock: Bool)?
        contains = { point in
            let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            if let lastHit, lastHit.number == number { return lastHit.isDock }
            guard let id = CGWindowID(exactly: number), id != kCGNullWindowID,
                  let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
                  let pid = info.first?[kCGWindowOwnerPID as String] as? pid_t else { return false }
            let isDock = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock"
            lastHit = (number, isDock)
            return isDock
        }
    }

    var begin: (Board, Application, CGPoint, NSEvent) -> Void = { board, app, point, event in
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return }
        let item = NSDraggingItem(pasteboardWriter: app.url as NSURL)
        let rect = CGRect(x: point.x - 38, y: point.y - 38, width: 76, height: 76)
        item.setDraggingFrame(rect, contents: NSWorkspace.shared.icon(forFile: app.path))
        board.beginDraggingSession(with: [item], event: event, source: board)
    }
}

final class DragState {
    struct Preview: Equatable {
        let location: Location
        let insert: Int
        let target: String?
        let appendPage: Bool
    }

    let id: String
    let floating: Tile
    let source: Location
    let sourceIndex: Int
    let snapshot: Library
    var target: String?
    var insert = 0
    var appendPage = false
    var lastPageTurn: (folder: String?, edge: Int, settledAt: TimeInterval)?
    var awaitingFolderEntry = false
    var reachedScreenEdge = false
    var dockHover: (startX: CGFloat, event: NSEvent)?
    var last: CGPoint = .zero
    var preview: Preview?
    var timer: DispatchWorkItem?
    var intent: String?

    init(tile: Tile, source: Location, index: Int, snapshot: Library) {
        floating = tile
        id = tile.id
        self.source = source
        sourceIndex = index
        self.snapshot = snapshot
    }

    func follow(_ point: CGPoint) {
        last = point
        floating.setFrameOrigin(CGPoint(x: point.x - floating.iconRect.midX,
                                        y: point.y - floating.iconRect.midY))
    }

    func pageTurnDelay(in folder: String?, edge: Int, now: TimeInterval = CACurrentMediaTime()) -> TimeInterval {
        let firstDwell = 0.53
        guard let turn = lastPageTurn, turn.folder == folder, turn.edge == edge else { return firstDwell }
        // Briefly leaving and re-entering the edge must not shorten the pause.
        return max(firstDwell, turn.settledAt + 1 - now)
    }

    func schedule(_ key: String?, wait: TimeInterval = 0, action: @escaping () -> Void = {}) {
        guard key != intent else { return }
        intent = key
        timer?.cancel()
        timer = nil
        guard key != nil else { return }
        let timer = DispatchWorkItem { [weak self] in
            guard self?.intent == key else { return }
            self?.intent = nil
            self?.timer = nil
            action()
        }
        self.timer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: timer)
    }
}

extension Board: NSDraggingSource {
    func endPress() {
        longPress?.cancel()
        longPress = nil
        down = nil
        if backgroundPress?.panning == true { pager.scroll(to: pager.page) }
        backgroundPress = nil
        for tile in pager.current { tile.pressed = false }
    }

    func cancelDrag(animated: Bool = false) {
        pager.alphaValue = 1
        endPress()
        guard let drag = dragging else { return }
        drag.timer?.cancel()
        dragging = nil
        if animated, Motion.enabled, library == drag.snapshot {
            if folder != drag.source.folder { closeFolder() }
            layoutDrop(drag.id, at: drag.source)
            if let source = drag.source.folder, folder != source {
                openFolder(source)
                turn(drag.source.page, animated: false)
            }
            land(drag, on: drag.id)
            return
        }
        drag.floating.removeFromSuperview()
        folder = drag.source.folder
        reload()
        turn(drag.source.page, animated: false)
    }

    private func mousePoint(_ event: NSEvent) -> CGPoint {
        var point = event.locationInWindow
        if let source = event.window, let window, source !== window {
            point = window.convertPoint(fromScreen: source.convertPoint(toScreen: point))
        }
        return convert(point, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        finishLanding()
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        let point = mousePoint(event)
        if folderName.currentEditor() != nil {
            window?.makeFirstResponder(self)
            return
        }
        if search.editing { window?.makeFirstResponder(self) }
        endPress()
        pressConsumed = false
        // During a slide the logical icon frames are already on the target
        // page. Catch the moving strip before testing those frames.
        if pager.isSliding {
            pager.beginTracking(at: event.timestamp)
            backgroundPress = BackgroundPress(origin: point, time: event.timestamp, lastX: point.x,
                                              moved: true, panning: true)
            return
        }
        if editing || optionHeld {
            for (index, tile) in pager.current.enumerated() where tile.showRemove {
                if tile.badge.contains(tile.convert(point, from: self)) {
                    hide(pager.items[index])
                    return
                }
            }
        }
        guard let index = pager.metrics.hit(point, count: pager.items.count) else {
            backgroundPress = BackgroundPress(origin: point, time: event.timestamp, lastX: point.x)
            return
        }
        selected = nil
        down = (index, point)
        pager.current[index].pressed = true
        guard !searching, !editing else { return }
        let hold = DispatchWorkItem { [weak self] in
            guard let self, self.down != nil else { return }
            self.editing = true
            self.pressConsumed = true
            self.pager.current.forEach { $0.pressed = false }
        }
        longPress = hold
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.54, execute: hold)
    }

    override func mouseUp(with event: NSEvent) {
        let point = mousePoint(event)
        if backgroundPress != nil {
            trackBackground(point, time: event.timestamp, released: true)
            return
        }
        if let drag = dragging {
            // A release can carry the final movement into the Dock. Don't
            // commit a stale grid or folder target before the handoff.
            let overDock = point == drag.last ? drag.dockHover != nil : targetsSideDock(point, drag: drag)
            if overDock {
                cancelDrag(animated: true)
                return
            }
            if point != drag.last { preview(point) }
            finishDrag()
            return
        }
        defer { endPress() }
        guard let down, !pressConsumed,
              let index = pager.metrics.hit(point, count: pager.items.count), index == down.index else { return }
        let id = pager.items[index]
        if editing && library.folders[id] == nil { editing = false; return }
        activate(id)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = mousePoint(event)
        if backgroundPress != nil {
            trackBackground(point, time: event.timestamp, released: false)
            return
        }
        if dragging == nil {
            guard let start = down, pager.items.indices.contains(start.index), !searching,
                  hypot(point.x - start.point.x, point.y - start.point.y) > 5 else { return }
            startDrag(index: start.index)
        }
        guard let drag = dragging else { return }
        if screenInsets.bottom > 3 && point.y > bounds.height - screenInsets.bottom,
           let app = library.applications[drag.id] {
            cancelDrag()
            dock.begin(self, app, point, event)
            return
        }
        let overDock = targetsSideDock(point, drag: drag)
        // Restart the dwell while crossing slowly. Allow jitter and movement
        // along the row of Dock icons while choosing an insertion point.
        if let hover = drag.dockHover, !overDock || abs(point.x - hover.startX) > 6 {
            drag.dockHover = nil
            drag.schedule(nil)
        }
        guard overDock else { preview(point); return }
        drag.follow(point)
        drag.dockHover = (drag.dockHover?.startX ?? point.x, event)
        drag.schedule("dock", wait: 0.24) { [weak self, weak drag] in
            guard let self, let drag, drag === self.dragging, let hover = drag.dockHover else { return }
            self.cancelDrag()
            guard let app = self.library.applications[drag.id] else { return }
            self.dock.begin(self, app, drag.last, hover.event)
        }
    }

    private func trackBackground(_ point: CGPoint, time: TimeInterval, released: Bool) {
        guard var press = backgroundPress else { return }
        let dx = point.x - press.origin.x
        if hypot(dx, point.y - press.origin.y) >= 4 { press.moved = true }
        if !press.panning, abs(dx) >= 4, pager.count > 1 {
            pager.beginTracking(at: press.time)
            press.panning = true
        }
        let delta = point.x - press.lastX
        if press.panning { press.lastX = point.x }
        backgroundPress = released ? nil : press
        if press.panning {
            // Include the final movement even if the window server coalesced
            // it into mouseUp. Never turn a drag back into a click.
            pager.track(dx: delta, dy: 0, phase: released ? .ended : .changed, time: time) { [weak self] in
                self?.finishSwipe($0)
            }
        } else if released && !press.moved {
            if editing { editing = false }
            else if folder == nil { dismiss?() }
            else if !group.frame.contains(press.origin) { closeFolder() }
        }
    }

    private func targetsSideDock(_ point: CGPoint, drag: DragState) -> Bool {
        let width = max(screenInsets.left, screenInsets.right)
        guard width > 3, !drag.floating.folder else { return false }
        let distance = screenInsets.left > screenInsets.right ? point.x : bounds.width - point.x
        // Aim at the icons to enter the Dock. A small overshoot or pushing
        // through to the physical edge (including the way back) still pages.
        if distance <= width * 0.25 { drag.reachedScreenEdge = true }
        if distance >= width { drag.reachedScreenEdge = false }
        guard !drag.reachedScreenEdge, distance < width * 0.75, let window else { return false }
        return dock.contains(window.convertPoint(toScreen: convert(point, to: nil)))
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.link, .copy, .generic] : []
    }

    func startDrag(index: Int) {
        finishLanding()
        let floating = Tile(pager.items[index], library: library, metrics: pager.metrics, index: index)
        let center = pager.metrics.center(index)
        let offset = down.map { CGPoint(x: center.x - $0.point.x, y: center.y - $0.point.y) } ?? .zero
        dragging = DragState(tile: floating, source: Location(folder, pager.page),
                             index: index, snapshot: library)
        dragging?.last = center
        endPress()
        pager.current[index].isHidden = true
        addSubview(floating)
        floating.alphaValue = 0.91
        Motion.zoom(floating, from: 0.94, offset: offset, duration: 0.13, pivot: floating.iconCenter)
    }

    private func pageTurnEdge(at x: CGFloat, drag: DragState) -> Int {
        let fromLeft = x - (folder == nil ? screenInsets.left : pager.frame.minX)
        let fromRight = (folder == nil ? bounds.width - screenInsets.right : pager.frame.maxX) - x
        if fromLeft < 34 && (pager.page > 0 || drag.appendPage) { return -1 }
        if fromRight < 34 && !drag.appendPage { return 1 }
        return 0
    }

    func preview(_ point: CGPoint) {
        guard let drag = dragging else { return }
        drag.follow(point)
        if drag.awaitingFolderEntry {
            // The folder opens in the center of the display, possibly a long
            // way from its icon. An exit requires an actual entry first.
            guard group.frame.contains(point) else { return }
            drag.awaitingFolderEntry = false
        }
        if folder != nil && !group.frame.insetBy(dx: -12, dy: -12).contains(point) {
            if folder != drag.source.folder {
                drag.schedule("leave-folder", wait: 0.22) { [weak self, weak drag] in
                    guard let self, let drag, drag === self.dragging else { return }
                    self.leaveHoveredFolder(drag)
                }
                return
            }
            closeFolder()
            drag.appendPage = false
        }
        let metrics = pager.metrics
        let ids = pager.items
        let location = Location(folder, pager.page)
        let same = location == drag.source && !drag.appendPage
        let gap = folder != nil && !same && !drag.appendPage ? min(drag.insert, ids.count) : nil
        let column = metrics.insertion(point, count: ids.count, keeping: gap)
        // Reserve the last visible slot for a drop at the end of a full page.
        let index = column - (same && column > drag.sourceIndex ? 1 : 0)
        drag.insert = min(index, metrics.grid.capacity - 1)
        let previousTarget = drag.target
        drag.target = nil
        if folder == nil && library.applications[drag.id] != nil && !drag.appendPage,
           let target = metrics.hit(point, count: ids.count), ids[target] != drag.id {
            let center = metrics.center(target)
            let radius = metrics.icon * (previousTarget == ids[target] ? 0.34 : 0.29)
            if hypot(center.x - point.x, center.y - point.y) < radius {
                drag.target = ids[target]
                // Keep the target in its original cell and the gap on the
                // source side. Passing over it must not undo every prior shift.
                drag.insert = same && drag.sourceIndex < target ? target - 1 : target + 1
            }
        }
        let edge = pageTurnEdge(at: point.x, drag: drag)
        if edge != 0 {
            let wait = drag.pageTurnDelay(in: folder, edge: edge)
            drag.schedule("edge-\(edge)-\(pager.page)", wait: wait) { [weak self, weak drag] in
                guard let self, let drag, drag === self.dragging else { return }
                let next = self.pager.page + edge
                if drag.appendPage {
                    guard edge < 0 else { return }
                    drag.appendPage = false
                    self.pager.alphaValue = 1
                    self.updateDots()
                } else if next >= 0 && next < self.pager.count {
                    self.turn(next)
                } else if next == self.pager.count && !(same && ids.count == 1) {
                    drag.appendPage = true
                    self.pager.alphaValue = 0
                    self.dots.show(next + 1, page: next, at: CGPoint(x: metrics.centerX, y: metrics.dotsY))
                } else { return }
                // Leave a full second to place the icon once the page is still.
                let settledAt = CACurrentMediaTime() + self.pager.slideDuration
                drag.lastPageTurn = (self.folder, edge, settledAt)
                if drag.appendPage { return }
                self.preview(drag.last)
            }
        } else if let id = drag.target, library.folders[id] != nil {
            drag.schedule("folder-" + id, wait: 0.55) { [weak self, weak drag] in
                guard let self, let drag, drag === self.dragging else { return }
                self.openFolder(id)
                drag.preview = nil
                drag.awaitingFolderEntry = true
                drag.target = nil
                drag.insert = self.group.items.count
            }
        } else {
            drag.schedule(nil)
        }
        // The floating icon still follows every event. Touch the grid only
        // when its layout or highlighted destination actually changes.
        let preview = DragState.Preview(location: location, insert: drag.insert, target: drag.target,
                                        appendPage: drag.appendPage)
        guard drag.preview != preview else { return }
        drag.preview = preview
        let time = CACurrentMediaTime()
        for (i, tile) in pager.current.enumerated() {
            if tile.id == drag.id { tile.isHidden = true }
            tile.target = tile.id == drag.target
            guard !tile.isHidden else { continue }
            var slot = i
            if !drag.appendPage {
                if same && slot > drag.sourceIndex { slot -= 1 }
                if slot >= drag.insert { slot += 1 }
            }
            let frame = pager.tileFrame(slot, page: pager.page)
            guard tile.frame != frame else { continue }
            tile.makeRoom(in: frame, pitch: metrics.pitchX, at: time, delay: gap == nil ? 0 : 0.045)
        }
    }

    private func leaveHoveredFolder(_ drag: DragState) {
        drag.schedule(nil)
        drag.appendPage = false
        closeFolder()
        preview(drag.last)
    }

    func finishDrag() {
        guard let drag = dragging else { return }
        guard library == drag.snapshot else { cancelDrag(); return }
        if drag.intent == "leave-folder" { leaveHoveredFolder(drag) }
        var layout = library
        let target = drag.target
        let location = Location(folder, drag.appendPage ? pager.count : pager.page)
        let origin = home.current.first { $0.id == target }.map { tile in
            if let visible = tile.layer?.presentation(), let board = layer?.presentation() {
                return visible.convert(tile.iconCenter, to: board)
            }
            return tile.convert(tile.iconCenter, to: self)
        }
        var newFolder: String?
        if !drag.appendPage, let target {
            let grouped = layout.group(drag.id, with: target)
            if library.applications[target] != nil { newFolder = grouped }
        } else {
            layout.move(drag.id, to: location, index: drag.appendPage ? 0 : drag.insert)
        }
        guard let result = layout.location(of: drag.id) else { cancelDrag(); return }
        drag.timer?.cancel()
        // Keep dragging set during the synchronous model notification. A
        // normal reload would discard both strips and cut the panel short.
        if layout != library { model.apply(layout) }
        dragging = nil
        pager.alphaValue = 1
        layoutDrop(drag.id, at: result)
        if let newFolder {
            openFolder(newFolder, from: origin)
            folderName.selectText(nil)
        }
        land(drag, on: result.folder == folder ? drag.id : result.folder, origin: origin)
    }

    // Keep the floating icon independent of any opening panel. Only its
    // destination is hidden during the handoff.
    private func land(_ drag: DragState, on id: String?, origin: CGPoint? = nil) {
        let floating = drag.floating
        guard Motion.enabled, let tile = pager.current.first(where: { $0.id == id }) else {
            floating.removeFromSuperview()
            return
        }
        let miniature = tile.id != drag.id
        let index = tile.previewIDs.firstIndex(of: drag.id)
        // Beyond the nine visible miniatures, dissolve into the folder.
        let rect = miniature ? tile.miniRect(index ?? 4) : tile.iconRect
        let scale = rect.width / floating.iconRect.width
        let offset: CGPoint
        let duration: Double
        landing = (floating, tile)
        if miniature {
            let origin = origin ?? tile.convert(tile.iconCenter, to: self)
            // Travel with the folder if closing the gap moves it to a
            // different column or wraps it around a row boundary.
            let start = CGPoint(x: tile.iconCenter.x + drag.last.x - origin.x,
                                y: tile.iconCenter.y + drag.last.y - origin.y)
            tile.addSubview(floating)
            floating.setFrameOrigin(CGPoint(x: start.x - floating.iconCenter.x, y: start.y - floating.iconCenter.y))
            offset = CGPoint(x: rect.midX - start.x, y: rect.midY - start.y)
            duration = 0.22
            tile.updatePreview(library, excluding: drag.id)
        } else {
            tile.alphaValue = 0
            let end = tile.convert(rect, to: self)
            offset = CGPoint(x: end.midX - drag.last.x, y: end.midY - drag.last.y)
            let distance = min(1, hypot(offset.x, offset.y) / (pager.metrics.pitchX * 2))
            duration = group.layer?.animation(forKey: "zoom") != nil ? 0.26 : 0.14 + 0.10 * sqrt(distance)
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak floating] in
            guard let self, self.landing?.floating === floating else { return }
            self.finishLanding()
        }
        Motion.zoom(floating, from: 1, to: scale, destination: offset, duration: duration,
                    pivot: floating.iconCenter)
        if miniature && index == nil { Motion.fade(floating, visible: false, duration: duration) }
        CATransaction.commit()
    }

    func finishLanding() {
        guard let landing else { return }
        self.landing = nil
        landing.floating.removeFromSuperview()
        landing.destination.alphaValue = 1
        if landing.destination.id != landing.floating.id {
            landing.destination.updatePreview(library)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard dragging == nil else { return }
        let location = mousePoint(event)
        let menu = NSMenu()
        if let i = pager.metrics.hit(location, count: pager.items.count) {
            let id = pager.items[i]
            menu.addAction("打开") { [weak self] in self?.activate(id) }
            if let app = library.applications[id] {
                menu.addAction("在访达中显示") { [weak self] in self?.showInFinder?(app.url) }
                menu.addItem(.separator())
                menu.addAction("从 TapTaDa 隐藏…") { [weak self] in self?.hide(id) }
            } else {
                menu.addAction("重新命名") { [weak self] in
                    self?.openFolder(id)
                    self?.folderName.selectText(nil)
                }
            }
        } else {
            menu.addAction(editing ? "完成整理" : "整理应用") { [weak self] in self?.editing.toggle() }
            menu.addAction("刷新应用") { [weak self] in self?.model.refresh(force: true) }
            menu.addItem(.separator())
            menu.addAction("TapTaDa 设置…") { [weak self] in self?.showSettings?() }
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    private func hide(_ id: String) {
        guard let app = library.applications[id] else { return }
        let alert = NSAlert()
        alert.messageText = "从 TapTaDa 隐藏“\(app.name)”？"
        alert.informativeText = "应用会保留在 Mac 上。你可以在 TapTaDa 设置中恢复隐藏的应用。"
        alert.addButton(withTitle: "隐藏")
        alert.addButton(withTitle: "取消")
        // A Finder trash operation is offered separately for local App Store
        // apps. Never remove a bundle as a side effect of changing the layout.
        let url = app.url.resolvingSymlinksInPath()
        let receipt = url.appendingPathComponent("Contents/_MASReceipt/receipt")
        let inApplications = Catalog.roots.dropFirst().contains { url.path.hasPrefix($0.path + "/") }
        if inApplications, url == app.url, url.pathExtension == "app",
           FileManager.default.fileExists(atPath: receipt.path) {
            alert.addButton(withTitle: "移到废纸篓…")
        }
        switch alert.runModal() {
        case .alertFirstButtonReturn: break
        case .alertThirdButtonReturn:
            confirmTrash(app)
            return
        default: return
        }
        var next = library
        next.hide(id)
        model.apply(next)
    }

    private func confirmTrash(_ app: Application) {
        let confirmation = NSAlert()
        confirmation.alertStyle = .warning
        confirmation.messageText = "将“\(app.name)”移到废纸篓？"
        confirmation.informativeText = "这会从 Mac 的应用程序目录移走以下应用。\n\(app.path)"
        confirmation.addButton(withTitle: "取消")
        confirmation.addButton(withTitle: "移到废纸篓").hasDestructiveAction = true
        guard confirmation.runModal() == .alertSecondButtonReturn else { return }
        NSWorkspace.shared.recycle([app.url]) { [weak self] _, error in
            DispatchQueue.main.async {
                if let error { self?.model.errorHandler?(error) }
                self?.model.refresh(force: true)
            }
        }
    }
}

final class ActionItem: NSMenuItem {
    var actionBody: (() -> Void)?
    @objc func performAction() { actionBody?() }
}

extension NSMenu {
    @discardableResult
    func addAction(_ title: String, key: String = "", _ block: @escaping () -> Void) -> NSMenuItem {
        let item = ActionItem(title: title, action: #selector(ActionItem.performAction), keyEquivalent: key)
        item.target = item
        item.actionBody = block
        addItem(item)
        return item
    }
}
