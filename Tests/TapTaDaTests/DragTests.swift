import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class DragTests: XCTestCase {
    @MainActor private func mouse(_ window: BoardWindow, _ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: window.board.convert(point, to: nil),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }

    @MainActor func testDraggingThroughRightDockTurnsPageAndKeepsTheAppOnReturn() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        let window = BoardWindow(board: board)
        let size = CGSize(width: 1920, height: 1080)
        window.setFrame(CGRect(origin: .zero, size: size), display: false)
        board.resize(to: size, insets: .init(top: 25, left: 0, bottom: 0, right: 66))
        board.model.apply(sample(42), save: false)
        board.dismiss = { XCTFail("Paging dismissed the launcher") }
        board.dock.contains = { _ in true }
        board.dock.begin = { _, _, _, _ in XCTFail("Crossing the Dock started a system drag") }
        board.mouseDown(with: try mouse(window, .leftMouseDown, board.home.metrics.center(0)))
        func drag(_ x: CGFloat) throws {
            board.mouseDragged(with: try mouse(window, .leftMouseDragged, CGPoint(x: x, y: 540)))
        }
        try drag(1847)
        let edge = try XCTUnwrap(board.dragging?.timer)
        try drag(1860)
        XCTAssertTrue(board.dragging?.timer === edge)
        try drag(1876)
        let entering = try XCTUnwrap(board.dragging?.timer)
        XCTAssertTrue(edge.isCancelled)
        try drag(1887)
        XCTAssertTrue(entering.isCancelled)
        let dock = try XCTUnwrap(board.dragging?.timer)
        XCTAssertEqual(board.dragging?.intent, "dock")
        try drag(1919)
        XCTAssertTrue(dock.isCancelled)
        try XCTUnwrap(board.dragging?.timer).perform()
        XCTAssertEqual(board.pager.page, 1)
        let repeatTurn = try XCTUnwrap(board.dragging?.timer)
        try drag(1887)
        XCTAssertNil(board.dragging?.dockHover)
        XCTAssertTrue(board.dragging?.timer === repeatTurn)
        let destination = CGPoint(x: 900, y: 680)
        board.mouseUp(with: try mouse(window, .leftMouseUp, destination))
        XCTAssertTrue(repeatTurn.isCancelled)
        XCTAssertNil(board.dragging)
        XCTAssertEqual(board.home.items.last, "a0")
        XCTAssertEqual(board.library.pages.map(\.count), [34, 8])
        XCTAssertTrue(board.library.valid)
    }

    @MainActor func testSideDockHoverCancelsOnEscapeReleaseOrLeavingTheDock() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        let window = BoardWindow(board: board)
        let size = CGSize(width: 1440, height: 900)
        window.setFrame(CGRect(x: -1440, y: 120, width: size.width, height: size.height), display: false)
        board.resize(to: size, insets: .init(top: 25, left: 80, bottom: 0, right: 0))
        var data = sample(45)
        data.group("a1", with: "a0")
        board.model.apply(data, save: false)
        let dock = CGPoint(x: 40, y: 350)
        board.dock.begin = { _, _, _, _ in XCTFail("Unexpected system drag") }
        board.dock.contains = { point in
            XCTAssertEqual(point.x, -1400)
            return point.y == 670
        }
        for cancel in [false, true] {
            board.mouseDown(with: try mouse(window, .leftMouseDown, board.home.metrics.center(1)))
            board.mouseDragged(with: try mouse(window, .leftMouseDragged, dock))
            XCTAssertEqual(board.dragging?.intent, "dock")
            let timer = try XCTUnwrap(board.dragging?.timer)
            if cancel { board.escape() }
            board.mouseUp(with: try mouse(window, .leftMouseUp, dock))
            XCTAssertTrue(timer.isCancelled)
            XCTAssertNil(board.dragging)
            XCTAssertEqual(board.library, data)
        }
        board.turn(1, animated: false)
        board.mouseDown(with: try mouse(window, .leftMouseDown, board.home.metrics.center(0)))
        board.mouseDragged(with: try mouse(window, .leftMouseDragged, dock))
        let pending = try XCTUnwrap(board.dragging?.timer)
        board.mouseDragged(with: try mouse(window, .leftMouseDragged, CGPoint(x: 40, y: 885)))
        XCTAssertTrue(pending.isCancelled)
        try XCTUnwrap(board.dragging?.timer).perform()
        XCTAssertEqual(board.home.page, 0)
        board.cancelDrag()
        board.turn(0, animated: false)
        board.mouseDown(with: try mouse(window, .leftMouseDown, board.home.metrics.center(0)))
        board.mouseDragged(with: try mouse(window, .leftMouseDragged, dock))
        XCTAssertTrue(try XCTUnwrap(board.dragging).floating.folder)
        XCTAssertNil(board.dragging?.dockHover)
        board.cancelDrag()
        XCTAssertEqual(board.library, data)
    }

    @MainActor func testDockHandoffUsesLatestEventAndDoesNotReorder() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        let window = BoardWindow(board: board)
        let size = CGSize(width: 1440, height: 900)
        window.setFrame(CGRect(origin: .zero, size: size), display: false)
        let data = sample(42)
        board.model.apply(data, save: false)
        board.dock.contains = { _ in true }
        var events = [NSEvent]()
        board.dock.begin = { source, application, point, event in
            XCTAssertNil(source.dragging)
            XCTAssertEqual(application.id, "a0")
            XCTAssertEqual(point, source.convert(event.locationInWindow, from: nil))
            events.append(event)
        }
        board.resize(to: size, insets: .init(top: 25, left: 0, bottom: 0, right: 64))
        board.mouseDown(with: try mouse(window, .leftMouseDown, board.home.metrics.center(0)))
        board.mouseDragged(with: try mouse(window, .leftMouseDragged, CGPoint(x: 1408, y: 530)))
        let timer = try XCTUnwrap(board.dragging?.timer)
        let latest = try mouse(window, .leftMouseDragged, CGPoint(x: 1406, y: 490))
        board.mouseDragged(with: latest)
        XCTAssertTrue(events.isEmpty)
        XCTAssertTrue(board.dragging?.timer === timer)
        timer.perform()
        XCTAssertEqual(events, [latest])
        XCTAssertEqual(board.library, data)

        board.resize(to: size, insets: .init(top: 25, left: 0, bottom: 64, right: 0))
        board.mouseDown(with: try mouse(window, .leftMouseDown, board.home.metrics.center(0)))
        let bottom = try mouse(window, .leftMouseDragged, CGPoint(x: 720, y: 870))
        board.mouseDragged(with: bottom)
        XCTAssertEqual(events, [latest, bottom])
        XCTAssertEqual(board.library, data)
    }

    @MainActor func testLastAppLeavesFolderForFullPreview() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        var data = sample(24)
        let source = try XCTUnwrap(data.group("a1", with: "a0"))
        let target = try XCTUnwrap(data.group("a3", with: "a2"))
        for i in 4...10 { data.group("a\(i)", with: target) }
        data.group("a1", with: target)
        board.model.apply(data, save: false)
        let tile = board.home.current[1]
        let preview = tile.previewIDs
        XCTAssertEqual(preview.count, 9)
        board.openFolder(source)
        board.startDrag(index: 0)
        let floating = try XCTUnwrap(board.dragging?.floating)
        board.preview(board.home.metrics.center(1))
        board.finishDrag()
        XCTAssertNil(board.library.folders[source])
        XCTAssertEqual(board.library.location(of: "a0"), Location(target, 0))
        XCTAssertTrue(board.home.current.first === tile)
        if Motion.enabled { XCTAssertNotNil(floating.layer?.animation(forKey: "fade")) }
        board.finishLanding()
        XCTAssertNil(floating.superview)
        XCTAssertEqual(tile.previewIDs, preview)
        XCTAssertTrue(board.library.valid)
    }

    @MainActor func testDirectDropFollowsFolderAcrossRowAndNextDragEndsHandoff() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        var library = sample(80)
        let id = try XCTUnwrap(library.group("a8", with: "a7"))
        board.model.apply(library, save: false)
        let folder = board.home.current[7]
        let neighbor = board.home.current[9]
        board.startDrag(index: 0)
        let floating = try XCTUnwrap(board.dragging?.floating)
        board.preview(board.home.metrics.center(7))
        board.finishDrag()
        XCTAssertNil(board.folder)
        XCTAssertEqual(board.library.location(of: "a0"), Location(id, 0))
        XCTAssertTrue(board.home.current[6] === folder)
        XCTAssertTrue(board.home.current[8] === neighbor)
        XCTAssertFalse(folder.target)
        if Motion.enabled {
            XCTAssertTrue(floating.superview === folder)
            XCTAssertNotNil(folder.layer?.animation(forKey: Tile.insertionKey) as? CAAnimationGroup)
            XCTAssertEqual(folder.previewIDs, ["a7", "a8"])
        } else {
            XCTAssertNil(floating.superview)
        }
        board.startDrag(index: 6)
        XCTAssertNil(floating.superview)
        XCTAssertEqual(folder.previewIDs, ["a7", "a8", "a0"])
        board.cancelDrag()
        XCTAssertTrue(board.home.current.allSatisfy { !$0.isHidden && $0.alphaValue == 1 })
    }

    @MainActor func testReleaseBeforeEnteringAndEscapeAfterLeavingFolder() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        board.resize(to: CGSize(width: 1512, height: 982), insets: .init())
        var library = sample(16)
        let id = try XCTUnwrap(library.group("a1", with: "a0"))
        board.model.apply(library, save: false)
        board.startDrag(index: 1)
        board.preview(board.home.metrics.center(0))
        try XCTUnwrap(board.dragging?.timer).perform()
        let first = board.group.current[0]
        XCTAssertTrue(try XCTUnwrap(board.dragging).awaitingFolderEntry)
        board.finishDrag()
        XCTAssertEqual(board.group.items, ["a0", "a1", "a2"])
        XCTAssertTrue(first === board.group.current[0])
        if Motion.enabled {
            XCTAssertNotNil(board.group.layer?.animation(forKey: "zoom"))
            XCTAssertTrue(board.landing?.destination === board.group.current[2])
        }
        let before = board.library
        board.startDrag(index: 2)
        XCTAssertNil(board.landing)
        XCTAssertTrue(board.group.current[2].isHidden)
        board.preview(CGPoint(x: 100, y: 80))
        XCTAssertNil(board.folder)
        XCTAssertFalse(board.home.current[0].previewIDs.contains("a2"))
        board.escape()
        XCTAssertNil(board.dragging)
        XCTAssertEqual(board.folder, id)
        XCTAssertEqual(board.library, before)
        board.reset()
        XCTAssertNil(board.landing)
        XCTAssertTrue(board.home.current.allSatisfy { !$0.isHidden && !$0.target && $0.alphaValue == 1 })
        XCTAssertEqual(board.home.current[0].previewIDs, ["a0", "a1", "a2"])
    }

    @MainActor func testEnteringFolderThroughTopPaddingDoesNotShiftTheWholeRow() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        for size in [CGSize(width: 1920, height: 1080), CGSize(width: 1280, height: 800)] {
            board.resize(to: size, insets: .init())
            var library = sample(12)
            let folder = try XCTUnwrap(library.group("a1", with: "a0"))
            for i in 2...4 { library.group("a\(i)", with: folder) }
            board.model.apply(library, save: false)
            board.startDrag(index: 1)
            board.preview(board.home.metrics.center(0))
            try XCTUnwrap(board.dragging?.timer).perform()
            let grid = board.group.metrics
            let x = grid.center(2).x + grid.pitchX / 2
            let original = board.group.current.map(\.frame)
            var gaps = [board.group.items.count]
            for y in stride(from: grid.folderBox.minY, through: grid.firstY, by: 1) {
                board.preview(CGPoint(x: x, y: y))
                let gap = try XCTUnwrap(board.dragging?.insert)
                if gap != gaps.last { gaps.append(gap) }
                if y == grid.folderBox.minY {
                    XCTAssertEqual(board.group.current.map(\.frame), original)
                }
            }
            XCTAssertEqual(gaps, [5, 3])
            XCTAssertEqual(board.group.current[3].frame, board.group.tileFrame(4, page: 0))
            board.cancelDrag()
        }
    }

    @MainActor func testDropOnIconRenameMoveOutAndCancelPreview() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let model = LibraryController(store: store)
        defer { model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        let board = Board(model: model)
        board.resize(to: CGSize(width: 1512, height: 982), insets: .init())
        model.apply(sample(12), save: false)
        let grid = board.home.metrics
        board.startDrag(index: 2)
        board.preview(grid.center(4))
        board.finishDrag()
        let id = try XCTUnwrap(board.folder)
        XCTAssertEqual(board.pager.items, ["a4","a2"])
        board.startDrag(index: 1)
        board.preview(CGPoint(x: 202, y: 94))
        XCTAssertNil(board.folder)
        board.finishDrag()
        XCTAssertEqual(model.library.pages.first?.first, "a2")
        XCTAssertEqual(model.library.folders[id]?.pages, [["a4"]])
        let after = model.library
        board.startDrag(index: 0)
        board.preview(grid.center(2))
        board.cancelDrag()
        XCTAssertEqual(model.library, after)
        XCTAssertTrue(board.home.current.allSatisfy { !$0.isHidden })
        board.startDrag(index: 0)
        let center = grid.center(2)
        board.preview(CGPoint(x: center.x + grid.pitchX / 2, y: center.y))
        board.finishDrag()
        XCTAssertEqual(board.pager.items[2], "a2")
        XCTAssertTrue(model.library.valid)
    }

    @MainActor func testHoverOpenAcrossGapThenInsertBetweenFolderIcons() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let model = LibraryController(store: store)
        defer { model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        let board = Board(model: model)
        board.resize(to: CGSize(width: 1920, height: 1080), insets: .init())
        var library = sample(15)
        let id = try XCTUnwrap(library.group("a1", with: "a0"))
        model.apply(library, save: false)
        let start = board.home.metrics.center(0)
        board.startDrag(index: 1)
        board.preview(start)
        try XCTUnwrap(board.dragging?.timer).perform()
        XCTAssertEqual(board.folder, id)
        let panel = board.group.frame
        let metrics = board.group.metrics
        let destination = CGPoint(x: metrics.center(0).x + metrics.pitchX / 2, y: metrics.center(0).y)
        XCTAssertGreaterThan(panel.minY - start.y, 150)
        // The panel is centered far below the icon. Cross the entire gap in small steps.
        for y in stride(from: start.y, to: destination.y, by: 12) {
            board.preview(CGPoint(x: start.x, y: y))
            guard board.folder == id else { return XCTFail("Closed before entry at y=\(y)") }
        }
        board.preview(destination)
        XCTAssertEqual(board.dragging?.insert, 1)
        XCTAssertEqual(board.group.current[1].frame, board.group.tileFrame(2, page: 0))
        // A brief excursion outside the box must not destroy this drop target.
        board.preview(CGPoint(x: destination.x, y: panel.minY - 25))
        XCTAssertEqual(board.folder, id)
        board.preview(destination)
        XCTAssertNil(board.dragging?.intent)
        board.preview(CGPoint(x: metrics.center(1).x + 6, y: destination.y))
        XCTAssertEqual(board.dragging?.insert, 1)
        let shift = board.group.current[1].layer?.animation(forKey: Tile.insertionKey)
        board.finishDrag()
        XCTAssertEqual(board.folder, id)
        XCTAssertEqual(board.group.items, ["a0", "a2", "a1"])
        if Motion.enabled {
            let continued = try XCTUnwrap(board.group.current[2].layer?.animation(forKey: Tile.insertionKey))
            XCTAssertEqual(continued.beginTime, try XCTUnwrap(shift).beginTime)
        }
        XCTAssertEqual(model.library.location(of: "a2"), Location(id, 0))
        XCTAssertTrue(model.library.valid)
        model.flush()
        XCTAssertEqual(store.load(), model.library)
    }

    @MainActor func testHoverOpenMakesRoomAndAllowsIntentionalExit() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1512, height: 982), insets: .init())
        var library = sample(20)
        let id = try XCTUnwrap(library.group("a1", with: "a0"))
        for i in 2...6 { library.group("a\(i)", with: id) }
        board.model.apply(library, save: false)
        board.startDrag(index: 1)
        board.preview(board.home.metrics.center(0))
        try XCTUnwrap(board.dragging?.timer).perform()
        XCTAssertEqual(board.group.metrics.folderRows, 2)
        let metrics = board.group.metrics
        board.preview(metrics.center(2))
        XCTAssertTrue(metrics.folderBox.contains(metrics.tile(7)))
        board.preview(CGPoint(x: board.bounds.midX, y: 80))
        try XCTUnwrap(board.dragging?.timer).perform()
        XCTAssertNil(board.folder)
        board.cancelDrag()
        XCTAssertEqual(board.model.library, library)
        XCTAssertTrue(board.home.current.allSatisfy { !$0.isHidden && !$0.target })
    }

    @MainActor func testDroppingAppOrFolderBeforeRepeatKeepsItOnTheFullPage() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let board = Board(model: LibraryController(store: store))
        defer { board.model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        var library = sample(90)
        let folder = try XCTUnwrap(library.group("a1", with: "a0"))
        for id in ["a2", folder] {
            board.model.apply(library, save: false)
            board.turn(0, animated: false)
            board.startDrag(index: try XCTUnwrap(board.home.items.firstIndex(of: id)))
            board.preview(CGPoint(x: 1439, y: 300))
            try XCTUnwrap(board.dragging?.timer).perform()
            XCTAssertEqual(board.home.page, 1)
            let repeatTurn = try XCTUnwrap(board.dragging?.timer)
            // Move along the edge, including a slight wobble across its threshold.
            for x in [1439, 1404, 1410] {
                board.preview(CGPoint(x: CGFloat(x), y: board.home.metrics.center(34).y))
            }
            XCTAssertTrue(repeatTurn.isCancelled)
            let reentered = try XCTUnwrap(board.dragging?.timer)
            board.finishDrag()
            XCTAssertTrue(reentered.isCancelled)
            XCTAssertEqual(board.home.page, 1)
            XCTAssertEqual(board.library.pages[1].last, id)
            XCTAssertTrue(board.library.valid)
        }
    }

    @MainActor func testRepeatWaitsOneSecondAfterSlideEvenWhenPointerWobbles() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        board.model.apply(sample(90), save: false)
        board.startDrag(index: 0)
        let drag = try XCTUnwrap(board.dragging)
        let right = CGPoint(x: 1439, y: 300)
        board.preview(right)
        XCTAssertEqual(drag.pageTurnDelay(in: nil, edge: 1), 0.53)
        let start = CACurrentMediaTime()
        try XCTUnwrap(drag.timer).perform()
        let settled = try XCTUnwrap(drag.lastPageTurn?.settledAt)
        let duration = Motion.enabled ? Motion.duration(0.39) : 0
        XCTAssertGreaterThanOrEqual(settled - start, duration - 0.001)
        XCTAssertEqual(drag.pageTurnDelay(in: nil, edge: 1, now: settled), 1, accuracy: 0.001)
        let pending = try XCTUnwrap(drag.timer)
        board.preview(CGPoint(x: 1404, y: 300))
        XCTAssertTrue(pending.isCancelled)
        XCTAssertNil(drag.timer)
        board.preview(right)
        XCTAssertEqual(drag.pageTurnDelay(in: nil, edge: 1, now: settled + 0.2), 0.8, accuracy: 0.001)
        XCTAssertEqual(drag.pageTurnDelay(in: nil, edge: 1, now: settled + 2), 0.53)
        XCTAssertEqual(drag.pageTurnDelay(in: nil, edge: -1, now: settled), 0.53)
        board.cancelDrag()
    }

    @MainActor func testHoldingEdgeRepeatsThroughNewPageAndBackWithoutMoving() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        let library = sample(90)
        board.model.apply(library, save: false)
        let right = CGPoint(x: 1439, y: 300)
        let left = CGPoint(x: 1, y: 300)
        board.startDrag(index: 0)
        board.preview(right)
        for page in 1...3 {
            try XCTUnwrap(board.dragging?.timer).perform()
            XCTAssertEqual(board.dragging?.appendPage, page == 3)
            XCTAssertEqual(board.home.page, min(2, page))
        }
        XCTAssertNil(board.dragging?.timer)
        board.preview(left)
        for page in [2, 1, 0] {
            try XCTUnwrap(board.dragging?.timer).perform()
            XCTAssertEqual(board.dragging?.appendPage, false)
            XCTAssertEqual(board.home.page, page)
        }
        XCTAssertNil(board.dragging?.timer)
        board.preview(right)
        let pending = try XCTUnwrap(board.dragging?.timer)
        board.escape()
        XCTAssertTrue(pending.isCancelled)
        XCTAssertEqual(board.home.page, 0)
        XCTAssertEqual(board.library, library)
    }

    @MainActor func testFolderAndHomeEdgesTurnIndependently() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        var library = sample(120)
        let folder = try XCTUnwrap(library.group("a1", with: "a0"))
        for i in 2...72 { library.group("a\(i)", with: folder) }
        board.model.apply(library, save: false)
        board.openFolder(folder)
        board.startDrag(index: 0)
        let rim = CGPoint(x: board.group.frame.maxX - 2, y: board.group.frame.midY)
        board.preview(rim)
        try XCTUnwrap(board.dragging?.timer).perform()
        let repeatTurn = try XCTUnwrap(board.dragging?.timer)
        board.preview(rim)
        XCTAssertEqual(board.group.page, 1)
        XCTAssertTrue(board.dragging?.timer === repeatTurn)
        board.preview(CGPoint(x: board.bounds.maxX - 2, y: rim.y))
        XCTAssertNil(board.folder)
        XCTAssertTrue(repeatTurn.isCancelled)
        try XCTUnwrap(board.dragging?.timer).perform()
        XCTAssertEqual(board.home.page, 1)
        XCTAssertNotNil(board.dragging?.timer)
        board.cancelDrag()
        XCTAssertEqual(board.folder, folder)
        XCTAssertEqual(board.library, library)
    }

    @MainActor func testEdgeDwellAndCreatingNewPage() throws {
        _ = NSApplication.shared
        let store = try scratch()
        let model = LibraryController(store: store)
        defer { model.flush(); try? FileManager.default.removeItem(at: store.directory) }
        let board = Board(model: model)
        board.resize(to: CGSize(width: 1920, height: 1080),
                     insets: NSEdgeInsets(top: 25, left: 0, bottom: 0, right: 62))
        model.apply(sample(42), save: false)
        let edge = CGPoint(x: 1847, y: 265)
        board.startDrag(index: 0)
        board.preview(edge)
        board.dragging?.timer?.perform()
        XCTAssertEqual(board.pager.page, 1)
        board.preview(CGPoint(x: 900, y: 680))
        board.finishDrag()
        XCTAssertEqual(board.home.items.last, "a0")
        board.startDrag(index: 0)
        board.preview(edge)
        board.dragging?.timer?.perform()
        XCTAssertEqual(board.dragging?.appendPage, true)
        board.finishDrag()
        XCTAssertEqual(board.home.items, ["a35"])
        XCTAssertEqual(model.library.pages.map(\.count), [34,7,1])
        XCTAssertTrue(model.library.valid)
    }
}
