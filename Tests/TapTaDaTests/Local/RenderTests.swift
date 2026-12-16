import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class RenderTests: XCTestCase {
    /// Local opt-in renders use the caller's own apps. They never ship with TapTaDa.
    @MainActor func testLocalPreview() throws {
        guard let output = ProcessInfo.processInfo.environment["TAPTADA_PREVIEWS"] else {
            throw XCTSkip("Set TAPTADA_PREVIEWS to a local output directory to render the installed apps")
        }
        let url = URL(fileURLWithPath: output, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first, let library = LayoutStorage.standard.load() else {
            throw XCTSkip("Requires a screen and a saved local layout")
        }
        let model = LibraryController()
        let board = Board(model: model)
        let window = BoardWindow(board: board)
        window.setFrame(screen.frame, display: false)
        model.apply(library, save: false)
        board.prepare(screen)
        func capture(_ name: String) throws {
            RunLoop.main.run(until: Date().addingTimeInterval(0.45))
            board.layoutSubtreeIfNeeded()
            let size = board.bounds.size
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            board.cacheDisplay(in: board.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: url.appendingPathComponent(name + ".png"))
        }
        let deadline = Date().addingTimeInterval(5)
        while board.background.image == nil, deadline > Date() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        try capture("home")
        XCTAssertNotNil(board.background.image)
        if let first = board.home.items.first(where: { library.folders[$0] != nil }) {
            board.openFolder(first)
            try capture("folder")
            board.closeFolder(animated: false)
        }
        board.search.field.stringValue = "wx"
        board.updateSearch()
        try capture("search")
        board.clearSearch()
        board.turn(1, animated: false)
        try capture("second")
        board.turn(0, animated: false)
        window.setFrame(CGRect(x: 0, y: 0, width: 1512, height: 982), display: false)
        board.resize(to: CGSize(width: 1512, height: 982), insets: NSEdgeInsets(top: 38, left: 0, bottom: 61, right: 0))
        try capture("laptop")
    }
}
