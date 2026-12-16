import AppKit
import XCTest
@testable import TapTaDaCore
@testable import TapTaDa

final class InteractionTests: XCTestCase {
    @MainActor func testSettingsButtonBesideSearchReceivesClicksAndHidesInFolder() throws {
        _ = NSApplication.shared
        var library = sample(45)
        let folder = try XCTUnwrap(library.group("a1", with: "a0"))
        let board = Board(model: LibraryController())
        let window = BoardWindow(board: board)
        board.model.apply(library, save: false)
        var openings = 0
        board.showSettings = { openings += 1 }
        board.dismiss = { XCTFail("Button was treated as a background click") }
        let gear = board.settingsButton
        XCTAssertNotNil(gear.image)
        XCTAssertEqual(gear.accessibilityLabel(), "TapTaDa 设置")
        for size in [CGSize(width: 1920, height: 1080), CGSize(width: 540, height: 740)] {
            window.setFrame(CGRect(origin: .zero, size: size), display: false)
            board.resize(to: size, insets: .init())
            board.layoutSubtreeIfNeeded()
            let center = board.convert(CGPoint(x: gear.frame.midX, y: gear.frame.midY), to: board.superview)
            XCTAssertEqual(board.search.frame.midX, size.width / 2, accuracy: 1)
            XCTAssertGreaterThan(gear.frame.minX, board.search.frame.maxX)
            XCTAssertLessThan(gear.frame.maxX, board.bounds.maxX)
            XCTAssertTrue(board.hitTest(center) === gear)
            board.openFolder(folder)
            XCTAssertTrue(gear.isHidden)
            XCTAssertFalse(board.hitTest(center) === gear)
            board.closeFolder(animated: false)
            XCTAssertFalse(gear.isHidden)
            board.search.field.stringValue = "a2"
            board.updateSearch()
            XCTAssertTrue(board.hitTest(center) === gear)
            gear.performClick(nil)
            XCTAssertEqual(board.search.query, "a2")
            board.clearSearch()
        }
        XCTAssertEqual(openings, 2)
    }

    @MainActor func testScalingAndJiggleKeepTheLayerCentreFixed() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 181, height: 134)
        for anchor in [CGPoint.zero, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0, y: 1)] {
            layer.anchorPoint = anchor
            let x = layer.bounds.width * (0.5 - anchor.x)
            let y = layer.bounds.height * (0.5 - anchor.y)
            for transform in [CATransform3DMakeScale(0.16, 0.16, 1), CATransform3DMakeRotation(0.025, 0, 0, 1)] {
                let t = Motion.centered(transform, on: layer)
                XCTAssertEqual(x * t.m11 + y * t.m21 + t.m41, x, accuracy: 0.0001)
                XCTAssertEqual(x * t.m12 + y * t.m22 + t.m42, y, accuracy: 0.0001)
            }
        }
    }

    @MainActor func testReorderingPreservesPinyinAndUpdatesSearchTiesDuringIndexing() {
        let model = LibraryController()
        var data = Library()
        data.reconcile([app("a", name: "微信甲"), app("b", name: "微信乙")])
        let indexed = expectation(description: "Pinyin index ready")
        model.indexed = { indexed.fulfill() }
        model.apply(data, save: false)
        data.move("b", to: Location(), index: 0)
        model.apply(data, save: false)
        XCTAssertEqual(model.index.matches("微信"), ["b", "a"])
        wait(for: [indexed], timeout: 3)
        model.indexed = nil
        XCTAssertEqual(model.index.matches("wx"), ["b", "a"])
        data.group("b", with: "a")
        model.apply(data, save: false)
        XCTAssertEqual(model.index.matches("wx"), ["a", "b"])
        data.hide("a")
        model.apply(data, save: false)
        XCTAssertEqual(model.index.matches("微信"), ["b"])
        data.applications["b"]?.name = "工具"
        model.apply(data, save: false)
        XCTAssertEqual(model.index.matches("工具"), ["b"])
        XCTAssertTrue(model.index.matches("微信").isEmpty)
    }

    func testSearchMatchOrderAndHidden() {
        var library = Library()
        library.reconcile([
            app("first", name: "微信开发者工具", file: "Developer"),
            app("second", name: "微信", file: "WeChat"),
            app("third", name: "系统设置", file: "System Settings"),
            app("fourth", name: "Résumé"),
            app("fifth", name: "微信支付")
        ])
        library.hide("fifth")
        _ = library.group("second", with: "third")
        let index = SearchIndex(library)
        for query in ["wx","微信","wei xin","WECHAT","ｗｘ"] {
            XCTAssertEqual(index.matches(query).first, "second", query)
        }
        XCTAssertEqual(index.matches("xtsz"), ["third"])
        XCTAssertEqual(index.matches("syStEm-set"), ["third"])
        XCTAssertEqual(index.matches("resume"), ["fourth"])
        XCTAssertEqual(index.matches("微信"), ["second","first"])
        XCTAssertEqual(index.matches(""), [])
    }

    func testPinchOnceAndIgnoreSwipes() {
        let c = CGPoint(x: 0.5, y: 0.5)
        var detector = Pinch()
        XCTAssertNil(detector.update(time: 0, fingers: 4, radius: 0.27, center: c))
        XCTAssertNil(detector.update(time: 0.01, fingers: 4, radius: 0.15, center: c))
        XCTAssertEqual(detector.update(time: 0.1, fingers: 4, radius: 0.14, center: c), .inward)
        XCTAssertNil(detector.update(time: 0.2, fingers: 4, radius: 0.45, center: c))
        XCTAssertNil(detector.update(time: 0.3, fingers: 0, radius: 0, center: c))
        XCTAssertNil(detector.update(time: 0.4, fingers: 5, radius: 0.15, center: c))
        XCTAssertEqual(detector.update(time: 0.5, fingers: 5, radius: 0.3, center: c), .outward)
        XCTAssertNil(detector.update(time: 0.6, fingers: 2, radius: 0.1, center: c))
        XCTAssertNil(detector.update(time: 0.7, fingers: 4, radius: 0.26, center: c))
        XCTAssertNil(detector.update(time: 0.8, fingers: 4, radius: 0.18, center: CGPoint(x: 0.75, y: 0.5)))
        XCTAssertNil(detector.update(time: 0.9, fingers: 2, radius: 0.35, center: c))
    }

    func testGeometryAcrossDisplaysAndDockPositions() {
        for (w, h) in [(540,921),(1024,600),(1366,768),(1440,900),(1512,982),(1920,1080),(3440,1440)] {
            for edge in [NSEdgeInsets(top: 38, left: 0, bottom: 61, right: 0),
                         NSEdgeInsets(top: 25, left: 0, bottom: 0, right: 62),
                         NSEdgeInsets(top: 25, left: 80, bottom: 0, right: 0)] {
                let size = CGSize(width: w, height: h)
                let m = GridMetrics(size: size, insets: edge)
                XCTAssertGreaterThan(m.tile(0).minY, m.search.maxY)
                XCTAssertLessThan(m.tile(34).maxY, m.dotsY - 3)
                XCTAssertGreaterThan(m.tile(0).minX, edge.left)
                XCTAssertLessThan(m.tile(34).maxX, size.width - edge.right)
                XCTAssertLessThan(m.dotsY, size.height - edge.bottom)
                for i in 0..<35 { XCTAssertEqual(m.hit(m.center(i), count: 35), i) }
                for rows in 1...5 {
                    let f = GridMetrics(size: size, insets: edge, folderRows: rows, folderPaged: true)
                    XCTAssertTrue(f.folderBox.contains(f.tile(0)))
                    XCTAssertTrue(f.folderBox.contains(f.tile(rows * 7 - 1)))
                    XCTAssertLessThan(f.tile(rows * 7 - 1).maxY, f.dotsY)
                    XCTAssertGreaterThan(f.folderBox.minY, 45)
                }
            }
        }
    }

    @MainActor func testBoardFolderPaginationAndSearchFlow() throws {
        _ = NSApplication.shared
        let model = LibraryController()
        var data = sample(100)
        let group = try XCTUnwrap(data.group("a0", with: "a1"))
        let board = Board(model: model)
        board.resize(to: CGSize(width: 1920, height: 1080), insets: .init())
        model.apply(data, save: false)
        XCTAssertEqual(board.home.current.count, 34)
        board.activate(group)
        XCTAssertEqual(board.folder, group)
        XCTAssertEqual(board.group.items, ["a1","a0"])
        board.escape()
        XCTAssertNil(board.folder)
        board.turn(1, animated: false)
        board.search.field.stringValue = "a99"
        board.updateSearch()
        XCTAssertEqual(board.home.items, ["a99"])
        XCTAssertEqual(board.selected, 0)
        var received: Application?
        board.launch = { received = $0 }
        board.home.current.first?.activate?()
        XCTAssertEqual(received?.id, "a99")
        board.escape()
        XCTAssertFalse(board.searching)
        XCTAssertEqual(board.home.page, 1)
        XCTAssertEqual(board.home.items.first, "a35")
        board.search.field.stringValue = "missing"
        board.updateSearch()
        XCTAssertNil(board.selected)
        XCTAssertTrue(board.home.items.isEmpty)
        board.clearSearch()
        XCTAssertEqual(board.home.page, 1)
    }

    @MainActor func testNativeFieldAndSearchReuseOnSecondPage() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        let window = BoardWindow(board: board)
        let size = CGSize(width: 1440, height: 900)
        window.setFrame(CGRect(origin: .zero, size: size), display: false)
        board.resize(to: size, insets: .init())
        board.model.apply(sample(90), save: false)
        board.turn(1, animated: false)
        let original = try XCTUnwrap(board.home.current.first)
        board.layoutSubtreeIfNeeded()
        board.focusSearch()
        let field = board.search.field
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertTrue(field.cell?.wantsNotificationForMarkedText == true)
        XCTAssertTrue(editor.insertionPointColor.isEqual(NSColor.white))
        let editorRect = editor.convert(editor.bounds, to: field)
        XCTAssertEqual(editorRect.minX, field.searchTextBounds.minX, accuracy: 1)
        XCTAssertEqual(editorRect.midY, field.bounds.midY, accuracy: 1)
        XCTAssertLessThan(field.searchButtonBounds.midX, field.searchTextBounds.minX)
        XCTAssertGreaterThan(field.cancelButtonBounds.midX, field.searchTextBounds.maxX)
        editor.insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0))
        let match = try XCTUnwrap(board.home.current.first { $0.id == "a1" })
        editor.insertText("1", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(board.home.current.first === match)
        XCTAssertTrue(match.highlighted)
        XCTAssertEqual(board.home.items.first, "a1")
        board.escape()
        XCTAssertFalse(board.searching)
        XCTAssertFalse(board.search.editing)
        XCTAssertEqual(board.home.page, 1)
        XCTAssertTrue(board.home.current.first === original)
        XCTAssertFalse(original.highlighted)
        withExtendedLifetime(window) {}
    }

    @MainActor func testDurableRenameAndHide() throws {
        _ = NSApplication.shared
        let store = try scratch()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let model = LibraryController(store: store)
        var library = sample(9)
        let folder = try XCTUnwrap(library.group("a1", with: "a2"))
        model.apply(library)
        library.rename(folder, "工具")
        library.hide("a3")
        model.apply(library)
        model.flush()
        XCTAssertEqual(store.load(), library)
        XCTAssertEqual(try store.initial().title(folder), "工具")
    }
}
