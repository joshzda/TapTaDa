import AppKit

class Overlay: NSWindow {
    init(level: NSWindow.Level) {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        isRestorable = false
        hasShadow = false
        backgroundColor = .clear
        isOpaque = false
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class BoardWindow: Overlay {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    let board: Board

    init(board: Board) {
        self.board = board
        super.init(level: .init(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1))
        title = "TapTaDa"
        contentView = board
        initialFirstResponder = board
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, board.consume(event) { return }
        if event.type == .flagsChanged { board.optionHeld = event.modifierFlags.contains(.option) }
        super.sendEvent(event)
        if event.type == .keyDown && board.search.editing { board.syncComposition() }
    }
}

/// The grid stays under the real Dock. Only the wallpaper's top strip needs to
/// sit above the menu bar, so neither the Dock nor system settings are changed.
final class MenuCover: Overlay {
    private let picture = NSImageView()
    weak var board: Board?
    init() {
        super.init(level: .init(rawValue: NSWindow.Level.statusBar.rawValue + 1))
        let view = Canvas()
        view.layer?.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.21, blue: 0.32, alpha: 1).cgColor
        view.clipsToBounds = true
        contentView = view
        picture.imageScaling = .scaleAxesIndependently
        view.addSubview(picture)
    }

    func align(_ screen: NSScreen) {
        let display = screen.frame
        let height = max(display.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top, 25)
        setFrame(CGRect(x: display.minX, y: display.maxY - height, width: display.width, height: height), display: false)
        picture.frame = CGRect(origin: .zero, size: display.size)
    }

    func update(_ image: NSImage?) { picture.image = image }
    override func sendEvent(_ event: NSEvent) {
        // The wallpaper above the menu bar is also draggable background.
        switch event.type {
        case .leftMouseDown: board?.mouseDown(with: event)
        case .leftMouseDragged: board?.mouseDragged(with: event)
        case .leftMouseUp: board?.mouseUp(with: event)
        case .scrollWheel: board?.scrollWheel(with: event)
        default: super.sendEvent(event)
        }
    }
}
