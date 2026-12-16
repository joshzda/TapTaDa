import AppKit
import XCTest
@testable import TapTaDa

final class FolderAnimationTests: XCTestCase {
    @MainActor private func makeWindow() throws -> BoardWindow {
        guard ProcessInfo.processInfo.environment["TAPTADA_MOTION"] != nil else {
            throw XCTSkip("Set TAPTADA_MOTION for the windowed folder test")
        }
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first, Motion.enabled else {
            throw XCTSkip("Requires a display and animation")
        }
        var library = sample(80)
        let folder = try XCTUnwrap(library.group("a1", with: "a0"))
        for i in 2...4 { library.group("a\(i)", with: folder) }
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        addTeardownBlock {
            board.model.flush()
            try? FileManager.default.removeItem(at: store.directory)
        }
        let window = BoardWindow(board: board)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        window.ignoresMouseEvents = true
        window.setFrame(screen.frame, display: false)
        board.resize(to: screen.frame.size, insets: .init())
        board.model.apply(library, save: false)
        window.orderBack(nil)
        return window
    }

    @MainActor func testReversingFolderTransitionUsesVisibleScaleAndKeepsNewPanel() throws {
        let window = try makeWindow()
        let board = window.board
        defer { window.orderOut(nil) }
        let id = board.home.items[0]
        let panel = try XCTUnwrap(board.group.layer)
        func run(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
        run(0.15)
        board.openFolder(id)
        run(Motion.duration(0.09))
        let opening = try XCTUnwrap(panel.presentation()).transform.m11
        XCTAssertGreaterThan(opening, 0.15)
        XCTAssertLessThan(opening, 1)
        board.escape()
        let closing = try XCTUnwrap(panel.animation(forKey: "zoom") as? CABasicAnimation)
        XCTAssertEqual(try XCTUnwrap(closing.fromValue as? CATransform3D).m11, opening, accuracy: 0.06)
        run(Motion.duration(0.075))
        let caught = try XCTUnwrap(panel.presentation()).transform.m11
        XCTAssertLessThan(caught, opening)
        board.openFolder(id)
        let reversal = try XCTUnwrap(panel.animation(forKey: "zoom") as? CABasicAnimation)
        XCTAssertEqual(try XCTUnwrap(reversal.fromValue as? CATransform3D).m11, caught, accuracy: 0.06)
        run(0.36)
        XCTAssertEqual(board.folder, id)
        XCTAssertFalse(board.group.isHidden)
        XCTAssertTrue(board.home.isHidden)
        XCTAssertEqual(board.group.current.count, 5)
        XCTAssertNil(panel.animation(forKey: "zoom"))
    }

    @MainActor func testDropIntoPreviewAndReleaseDuringCollapse() throws {
        let window = try makeWindow()
        let board = window.board
        defer { board.cancelDrag(); window.orderOut(nil) }
        func run(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
        run(0.25)
        let grid = board.home.metrics
        let folder = board.home.current[0]
        board.startDrag(index: 1)
        board.preview(grid.center(0))
        run(0.16)
        let floating = try XCTUnwrap(board.dragging?.floating)
        let mini = folder.convert(folder.miniRect(5), to: board)
        board.finishDrag()
        var widths: [CGFloat] = []
        var positions: [CGPoint] = []
        for _ in 0..<22 {
            run(1.0 / 60)
            guard floating.superview != nil, let frame = floating.layer?.presentation(),
                  let parent = board.layer?.presentation() else { break }
            let icon = frame.convert(floating.iconRect, to: parent)
            widths.append(icon.width)
            positions.append(CGPoint(x: icon.midX, y: icon.midY))
        }
        print("Direct drop icon widths in points", widths.map { Int($0.rounded()) })
        XCTAssertTrue(widths.contains { $0 > mini.width + 1 && $0 < grid.icon - 1 })
        XCTAssertTrue(zip(widths, widths.dropFirst()).allSatisfy { $0 + 1 >= $1 })
        XCTAssertEqual(try XCTUnwrap(positions.last).x, mini.midX, accuracy: 2)
        XCTAssertEqual(try XCTUnwrap(positions.last).y, mini.midY, accuracy: 2)
        XCTAssertNil(floating.superview)
        XCTAssertEqual(folder.previewIDs.last, "a5")

        board.openFolder(folder.id)
        run(0.34)
        XCTAssertTrue(board.home.isHidden)
        board.startDrag(index: 5)
        board.preview(CGPoint(x: grid.center(2).x + grid.pitchX / 2, y: grid.firstY))
        run(Motion.duration(0.045))
        let panel = try XCTUnwrap(board.group.layer)
        let caught = try XCTUnwrap(panel.presentation()).transform.m11
        board.finishDrag()
        var scales = [caught]
        for _ in 0..<22 {
            run(1.0 / 60)
            if board.group.isHidden { break }
            scales.append(try XCTUnwrap(panel.presentation()).transform.m11)
        }
        print("Folder collapse scale (%)", scales.map { Int(($0 * 100).rounded()) })
        XCTAssertGreaterThan(scales.count, 2)
        XCTAssertTrue(zip(scales, scales.dropFirst()).allSatisfy { $0 >= $1 - 0.01 })
        XCTAssertLessThan(try XCTUnwrap(scales.last), caught - 0.05)
        run(0.18)
        XCTAssertTrue(board.group.isHidden)
        XCTAssertTrue(board.group.current.isEmpty)
        XCTAssertFalse(board.home.isHidden)
        XCTAssertNil(board.landing)
        XCTAssertEqual(board.home.current[3].id, "a5")
        XCTAssertEqual(board.home.current[3].alphaValue, 1)
        XCTAssertFalse(folder.previewIDs.contains("a5"))
    }

    @MainActor func testFolderEntryWhileCrossingTheRow() throws {
        let window = try makeWindow()
        let board = window.board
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
