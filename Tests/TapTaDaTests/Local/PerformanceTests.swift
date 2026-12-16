import AppKit
import XCTest
@testable import TapTaDaCore
@testable import TapTaDa

final class PerformanceTests: XCTestCase {
    @MainActor func testLocalMeasurements() throws {
        guard ProcessInfo.processInfo.environment["TAPTADA_BENCHMARK"] != nil else {
            throw XCTSkip("Set TAPTADA_BENCHMARK to benchmark against the local archive")
        }
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first, let data = LayoutStorage.standard.load(), data.pages.count > 1 else {
            throw XCTSkip("Requires a saved layout with two or more pages")
        }
        var hitCount = 0
        func benchmark(_ name: String, times: Int, _ body: (Int) -> Void) {
            let times = (0..<times).map { i -> Double in
                let start = DispatchTime.now().uptimeNanoseconds
                autoreleasepool { body(i) }
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            }.sorted()
            print(String(format: "%@ (n=%d) median %.3f ms, p95 %.3f ms", name, times.count,
                         times[times.count / 2], times[Int(Double(times.count) * 0.95)]))
        }
        print("Local benchmark with \(data.visibleApps.count) applications")
        benchmark("Decode & validate layout", times: 50) { _ in
            hitCount += LayoutStorage.standard.load()?.pages.count ?? 0
        }
        let queries = ["微信", "w", "wx", "weixin", "app", "safari", "xtsz", "tools", "1"]
        let index = SearchIndex(data)
        benchmark("Search index lookup", times: 900) { i in
            hitCount += index.matches(queries[i % queries.count]).count
        }
        let controller = LibraryController()
        let board = Board(model: controller)
        let window = BoardWindow(board: board)
        window.setFrame(screen.frame, display: false)
        controller.apply(data, save: false)
        board.prepare(screen)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        benchmark("Prepare cached board", times: 100) { _ in board.prepare(screen) }
        benchmark("Page switch without animation or presentation", times: 100) { i in
            board.turn(i % 2, animated: false)
        }
        benchmark("Search and update visible views", times: 90) { i in
            board.search.field.stringValue = queries[i % queries.count]
            board.updateSearch()
        }
        XCTAssertGreaterThan(hitCount, 100)
        withExtendedLifetime(window) {}
    }
}
