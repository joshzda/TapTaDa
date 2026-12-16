import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class ReorderTests: XCTestCase {
    @MainActor func testPassingOverMergeTargetsKeepsTheGapOnBothSides() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1920, height: 1080), insets: .init())
        let library = sample(35)
        board.model.apply(library, save: false)
        let grid = board.home.metrics
        for (start, direction) in [(0, 1), (6, -1)] {
            board.startDrag(index: start)
            let gap = CGPoint(x: grid.center(3).x - CGFloat(direction) * grid.pitchX / 2, y: grid.firstY)
            board.preview(gap)
            let before = board.home.current.map(\.frame)
            board.preview(grid.center(3))
            XCTAssertEqual(board.dragging?.target, "a3")
            XCTAssertTrue(board.home.current[3].target)
            XCTAssertEqual(board.home.current[3].frame, board.home.tileFrame(3, page: 0))
            let changed = board.home.current.indices.filter { board.home.current[$0].frame != before[$0] }
            XCTAssertEqual(changed, [], "An unrelated icon moved at the grouping threshold")
            board.preview(CGPoint(x: grid.center(3).x + CGFloat(direction) * grid.pitchX / 2, y: grid.firstY))
            XCTAssertNil(board.dragging?.target)
            let moved = board.home.current.indices.filter { board.home.current[$0].frame != before[$0] }
            XCTAssertEqual(moved, [3])
            board.cancelDrag()
            XCTAssertEqual(board.library, library)
        }
    }

    @MainActor func testLocalReorderMotion() throws {
        guard ProcessInfo.processInfo.environment["TAPTADA_MOTION"] != nil else {
            throw XCTSkip("Set TAPTADA_MOTION for windowed grid sampling")
        }
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first, Motion.enabled else { throw XCTSkip("Requires motion and a screen") }
        let board = Board(model: LibraryController())
        let window = BoardWindow(board: board)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        window.ignoresMouseEvents = true
        window.setFrame(screen.frame, display: false)
        board.resize(to: screen.frame.size, insets: .init())
        board.model.apply(sample(35), save: false)
        window.orderBack(nil)
        defer { board.cancelDrag(); window.orderOut(nil) }
        let grid = board.home.metrics
        let tile = try XCTUnwrap(board.home.current[1].layer)
        let x0 = tile.position.x
        func run(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
        run(0.25)
        board.startDrag(index: 0)
        var offsets = [CGFloat]()
        for i in 0..<25 {
            let column = min(5.5, 1.5 + CGFloat(i) / 4)
            board.preview(CGPoint(x: grid.center(0).x + column * grid.pitchX, y: grid.firstY))
            run(1.0 / 60)
            offsets.append(x0 - (try XCTUnwrap(tile.presentation())).position.x)
        }
        let backtracks = zip(offsets, offsets.dropFirst()).filter { $0 > $1 + 1 }.count
        print("Grid reorder travel in pt", offsets.map { Int($0.rounded()) }, "reversals", backtracks)
        XCTAssertEqual(backtracks, 0)
        XCTAssertEqual(try XCTUnwrap(offsets.last), grid.pitchX, accuracy: 1)

        // Move back far enough for the original slot to reopen. Interrupt
        // the movement mid-way without jumping to the model's final frame.
        board.preview(grid.center(0))
        run(Motion.duration(0.09))
        let caught = try XCTUnwrap(tile.presentation()).position.x
        XCTAssertGreaterThan(caught, x0 - grid.pitchX + 1)
        XCTAssertLessThan(caught, x0 - 1)
        board.preview(CGPoint(x: grid.center(2).x + grid.pitchX / 2, y: grid.firstY))
        let reversal = try XCTUnwrap(tile.animation(forKey: Tile.insertionKey) as? CABasicAnimation)
        XCTAssertEqual(try XCTUnwrap(reversal.fromValue as? CGPoint).x, caught, accuracy: 5)
        run(0.28)
        XCTAssertEqual(try XCTUnwrap(tile.presentation()).position.x, x0 - grid.pitchX, accuracy: 1)
    }

    @MainActor func testReleasePreservesAdjacentAndRowWrapAnimations() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        board.model.apply(sample(40), save: false)
        let grid = board.home.metrics
        board.startDrag(index: 0)
        let point = CGPoint(x: grid.center(9).x + grid.pitchX / 2, y: grid.center(9).y)
        board.preview(point)
        let initial = board.home.current[1].layer?.animation(forKey: Tile.insertionKey)
        let wrap = board.home.current[7].layer?.animation(forKey: Tile.insertionKey)
        board.preview(CGPoint(x: point.x + 2, y: point.y))
        XCTAssertEqual(board.home.current[1].layer?.animation(forKey: Tile.insertionKey)?.beginTime,
                       initial?.beginTime)
        board.finishDrag()
        XCTAssertEqual(board.home.items[9], "a0")
        XCTAssertEqual(board.home.items[6], "a7")
        XCTAssertTrue(board.library.valid)
        guard Motion.enabled else { return }
        let settled = try XCTUnwrap(board.home.current[0].layer?.animation(forKey: Tile.insertionKey))
        XCTAssertEqual(settled.beginTime, try XCTUnwrap(initial).beginTime)
        let wrapped = try XCTUnwrap(board.home.current[6].layer?.animation(forKey: Tile.insertionKey) as? CAAnimationGroup)
        XCTAssertEqual(wrapped.beginTime, try XCTUnwrap(wrap).beginTime)
        let fade = try XCTUnwrap(wrapped.animations?.last as? CAKeyframeAnimation)
        XCTAssertEqual(fade.keyPath, "opacity")
        XCTAssertEqual(fade.values as? [NSNumber], [1, 0, 0, 1])
    }
}
