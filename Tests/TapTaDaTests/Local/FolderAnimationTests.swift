import AppKit
import XCTest
@testable import TapTaDa

final class FolderAnimationTests: XCTestCase {
    @MainActor func testFolderEntryWhileCrossingTheRow() throws {
        guard ProcessInfo.processInfo.environment["TAPTADA_MOTION"] != nil else {
            throw XCTSkip("Set TAPTADA_MOTION for the windowed folder test")
        }
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first, Motion.enabled else {
            throw XCTSkip("Requires a display and animation")
        }
        var library = sample(12)
        let folder = try XCTUnwrap(library.group("a1", with: "a0"))
        for i in 2...4 { library.group("a\(i)", with: folder) }
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        let window = BoardWindow(board: board)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        window.ignoresMouseEvents = true
        window.setFrame(screen.frame, display: false)
        board.resize(to: screen.frame.size, insets: .init())
        board.model.apply(library, save: false)
        window.orderBack(nil)
        defer { board.cancelDrag(); window.orderOut(nil) }
        board.startDrag(index: 1)
        board.preview(board.home.metrics.center(0))
        try XCTUnwrap(board.dragging?.timer).perform()
        func run(_ interval: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: interval)) }
        run(0.32)

        let grid = board.group.metrics
        var left = try XCTUnwrap(board.group.current[1].layer)
        var right = try XCTUnwrap(board.group.current[3].layer)
        let x0 = left.position.x, x1 = right.position.x
        var fixed: [CGFloat] = [], shifted: [CGFloat] = []
        func sampleRow() throws {
            fixed.append(try XCTUnwrap(left.presentation()).position.x - x0)
            shifted.append(try XCTUnwrap(right.presentation()).position.x - x1)
        }

        // Cross a different slot briefly on the way to the real destination.
        board.preview(CGPoint(x: grid.center(0).x + grid.pitchX / 2, y: grid.firstY))
        run(0.025)
        try sampleRow()
        board.preview(CGPoint(x: grid.center(2).x + grid.pitchX / 2, y: grid.firstY))
        for i in 0..<24 {
            if i == 4 {
                board.finishDrag()
                XCTAssertEqual(board.group.items, ["a0", "a1", "a2", "a5", "a3", "a4"])
                left = try XCTUnwrap(board.group.current[1].layer)
                right = try XCTUnwrap(board.group.current[4].layer)
            }
            run(1.0 / 60)
            try sampleRow()
        }
        print("Folder motion in points, leading", fixed.map { Int($0.rounded()) }, "trailing", shifted.map { Int($0.rounded()) })
        XCTAssertTrue(fixed.allSatisfy { abs($0) < 1 })
        XCTAssertTrue(shifted.contains { $0 > 1 && $0 < grid.pitchX - 1 })
        XCTAssertTrue(zip(shifted, shifted.dropFirst()).allSatisfy { $0 <= $1 + 1 })
        XCTAssertEqual(try XCTUnwrap(shifted.last), grid.pitchX, accuracy: 1)
    }
}
