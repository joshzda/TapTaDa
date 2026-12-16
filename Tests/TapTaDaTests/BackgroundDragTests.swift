import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class BackgroundDragTests: XCTestCase {
    @MainActor private func makeWindow(_ library: Library) -> BoardWindow {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        let window = BoardWindow(board: board)
        let size = CGSize(width: 1440, height: 900)
        window.setFrame(CGRect(origin: .zero, size: size), display: false)
        board.resize(to: size, insets: .init())
        board.model.apply(library, save: false)
        return window
    }

    @MainActor private func send(_ window: BoardWindow, _ type: NSEvent.EventType,
                                 _ x: CGFloat, _ y: CGFloat, at time: TimeInterval) throws {
        let board = window.board
        let point = board.convert(CGPoint(x: x, y: y), to: nil)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
            timestamp: time, windowNumber: window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: board.mouseDown(with: event)
        case .leftMouseDragged: board.mouseDragged(with: event)
        case .leftMouseUp: board.mouseUp(with: event)
        default: XCTFail("Unexpected mouse event")
        }
    }

    @MainActor func testBlankDragFollowsPointerAndNeverLaunchesOrDismisses() throws {
        let library = sample(90)
        let window = makeWindow(library)
        let board = window.board
        board.dismiss = { XCTFail("Drag dismissed the board") }
        board.launch = { _ in XCTFail("Drag launched an app") }
        let point = board.home.metrics.center(4)
        let layer = try XCTUnwrap(board.home.subviews.first?.layer)
        try send(window, .leftMouseDown, 1390, point.y, at: 0)
        try send(window, .leftMouseDragged, 1388, point.y, at: 0.61)
        try send(window, .leftMouseDragged, 1363, point.y, at: 0.63)
        XCTAssertEqual(layer.transform.m41, -27)
        try send(window, .leftMouseDragged, 1130, point.y, at: 0.80)
        XCTAssertEqual(layer.transform.m41, -260)
        XCTAssertEqual(board.home.page, 0)
        XCTAssertNil(board.dragging)
        try send(window, .leftMouseUp, point.x, point.y, at: 0.9)
        XCTAssertEqual(board.home.page, 1)
        XCTAssertNil(board.backgroundPress)
        board.turn(1, animated: false)
        try send(window, .leftMouseDown, 32, point.y, at: 1)
        try send(window, .leftMouseUp, 350, point.y, at: 1.18)
        XCTAssertEqual(board.home.page, 0)
        XCTAssertEqual(board.library, library)
    }

    @MainActor func testTapJitterEdgeReversalAndCancel() throws {
        let window = makeWindow(sample(90))
        let board = window.board
        var exits = 0
        board.dismiss = { exits += 1 }
        try send(window, .leftMouseDown, 650, 850, at: 0)
        XCTAssertEqual(exits, 0)
        try send(window, .leftMouseUp, 652, 849, at: 0.10)
        XCTAssertEqual(exits, 1)
        for (x, y) in [(980.0, 850.0), (650.0, 520.0), (400.0, 850.0)] {
            board.turn(0, animated: false)
            try send(window, .leftMouseDown, 650, 850, at: 1)
            try send(window, .leftMouseDragged, x, y, at: 1.1)
            try send(window, .leftMouseDragged, 650, 850, at: 1.2)
            try send(window, .leftMouseUp, 650, 850, at: 1.3)
            XCTAssertEqual(board.home.page, 0)
        }
        try send(window, .leftMouseDown, 650, 850, at: 2)
        try send(window, .leftMouseDragged, 200, 850, at: 2.1)
        board.escape()
        try send(window, .leftMouseUp, 200, 850, at: 2.2)
        XCTAssertNil(board.backgroundPress)
        XCTAssertEqual(board.home.page, 0)
        XCTAssertEqual(exits, 1)
    }

    @MainActor func testMenuCoverForwardsBackgroundDragAcrossWindows() throws {
        let window = makeWindow(sample(90))
        let board = window.board
        board.dismiss = { XCTFail("Top strip dismissed on mouse down") }
        let cover = MenuCover()
        cover.board = board
        let frame = window.frame
        cover.setFrame(CGRect(x: frame.minX, y: frame.maxY - 25, width: frame.width, height: 25), display: false)
        func sendToCover(_ type: NSEvent.EventType, x: CGFloat, time: TimeInterval) throws {
            cover.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 15),
                modifierFlags: [], timestamp: time, windowNumber: cover.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)))
        }
        try sendToCover(.leftMouseDown, x: 970, time: 1)
        XCTAssertEqual(board.backgroundPress?.origin, CGPoint(x: 970, y: 10))
        try sendToCover(.leftMouseDragged, x: 680, time: 1.15)
        try sendToCover(.leftMouseUp, x: 680, time: 1.2)
        XCTAssertEqual(board.home.page, 1)
    }

    @MainActor func testFolderPagingAndBlankClickRemainDistinct() throws {
        var library = sample(95)
        let id = try XCTUnwrap(library.group("a0", with: "a1"))
        for i in 2...38 { library.group("a\(i)", with: id) }
        let window = makeWindow(library)
        let board = window.board
        board.openFolder(id)
        let panel = board.group.frame
        let y = panel.minY + 5
        try send(window, .leftMouseDown, panel.midX, y, at: 0)
        try send(window, .leftMouseDragged, panel.midX - 240, y, at: 0.1)
        try send(window, .leftMouseUp, panel.midX - 240, y, at: 0.2)
        XCTAssertEqual(board.group.page, 1)
        XCTAssertEqual(board.folder, id)
        XCTAssertEqual(board.home.page, 0)
        board.turn(1, animated: false)
        try send(window, .leftMouseDown, panel.midX, y, at: 1)
        try send(window, .leftMouseUp, panel.midX, y, at: 1.1)
        XCTAssertEqual(board.folder, id)
        try send(window, .leftMouseDown, 12, 600, at: 2)
        XCTAssertEqual(board.folder, id)
        try send(window, .leftMouseUp, 12, 600, at: 2.1)
        XCTAssertNil(board.folder)
    }
}
