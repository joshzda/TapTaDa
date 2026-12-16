import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class DragTests: XCTestCase {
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
