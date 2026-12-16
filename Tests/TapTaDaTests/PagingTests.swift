import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class PagingTests: XCTestCase {
    func testHorizontalScalingDoesNotBiasAxisOrAccumulateAtFullPage() {
        var swipe = PageSwipe(time: 0)
        swipe.move(dx: -140, dy: 10, time: 0.1, width: 1920, page: 0, count: 3, horizontalScale: 2)
        XCTAssertEqual(swipe.offset, -280)
        swipe.move(dx: -1300, dy: 0, time: 0.25, width: 1920, page: 0, count: 3, horizontalScale: 2)
        XCTAssertEqual(swipe.offset, -1920)
        swipe.move(dx: 5, dy: 0, time: 0.26, width: 1920, page: 0, count: 3, horizontalScale: 2)
        XCTAssertEqual(swipe.offset, -1910)
        var vertical = PageSwipe()
        vertical.move(dx: 5, dy: -7, time: 0, width: 1920, page: 0, count: 3, horizontalScale: 2)
        XCTAssertEqual(vertical.offset, -7)
    }

    func testHoldAndReleaseVelocityUseDisplayedTravel() {
        var slow = PageSwipe(time: 0)
        slow.move(dx: -65, dy: 0, time: 0.7, width: 1440, page: 0, count: 3)
        XCTAssertEqual(slow.step(at: 0.7, width: 1440), 0)
        var edge = PageSwipe(time: 0)
        edge.move(dx: 320, dy: 0, time: 0.15, width: 1440, page: 0, count: 3)
        XCTAssertEqual(edge.releaseVelocity(at: 0.15), edge.offset / 0.15, accuracy: 4)
        XCTAssertEqual(edge.releaseVelocity(at: 0.45), 0, accuracy: 1)
        for hz in [60, 120, 240] {
            var swipe = PageSwipe(time: 0)
            let dt = 1 / Double(hz)
            for i in 1...(hz / 5) {
                swipe.move(dx: -1800 * dt, dy: 0, time: Double(i) * dt, width: 1440, page: 0, count: 3)
            }
            XCTAssertEqual(swipe.releaseVelocity(at: 0.2), -1800, accuracy: 2)
            swipe.move(dx: 60, dy: 0, time: 0.22, width: 1440, page: 0, count: 3)
            XCTAssertGreaterThan(swipe.releaseVelocity(at: 0.22), 0)
            XCTAssertEqual(swipe.step(at: 0.22, width: 1440), 0)
        }
    }

    func testDominantAxisStaysLockedUntilRelease() {
        var swipe = PageSwipe()
        swipe.move(dx: 0, dy: 1, time: 0, width: 1440, page: 1, count: 3)
        swipe.move(dx: -32, dy: 2, time: 0.01, width: 1440, page: 1, count: 3)
        swipe.move(dx: -13, dy: 80, time: 0.02, width: 1440, page: 1, count: 3)
        XCTAssertEqual(swipe.offset, -45)
        XCTAssertEqual(swipe.step(at: 0.02, width: 1440), 1)
        XCTAssertEqual(swipe.step(at: 0.3, width: 1440), 0, "A pause dissipates flick velocity")

        var vertical = PageSwipe()
        vertical.move(dx: -1, dy: 75, time: 0, width: 1440, page: 1, count: 3)
        vertical.move(dx: -100, dy: 65, time: 0.02, width: 1440, page: 1, count: 3)
        XCTAssertEqual(vertical.offset, 140)
        XCTAssertEqual(vertical.step(at: 0.6, width: 1440), -1)
    }

    func testSamplingRateReversalAndEdgeResistance() {
        for hz in [60, 120, 240] {
            var swipe = PageSwipe()
            let dt = 1 / Double(hz)
            for i in 1...(hz / 20) {
                swipe.move(dx: -1100 * dt, dy: 1, time: Double(i) * dt, width: 1920, page: 0, count: 2)
            }
            XCTAssertEqual(swipe.offset, -55, accuracy: 0.01)
            XCTAssertEqual(swipe.step(at: 0.05, width: 1920), 1)
            swipe.move(dx: 48, dy: 0, time: 0.06, width: 1920, page: 0, count: 2)
            XCTAssertEqual(swipe.step(at: 0.06, width: 1920), 0)
        }
        for (page, delta) in [(0, 400.0), (2, -400.0)] {
            var edge = PageSwipe()
            edge.move(dx: delta, dy: 0, time: 1, width: 1440, page: page, count: 3)
            XCTAssertGreaterThan(edge.offset * delta, 0)
            XCTAssertLessThan(abs(edge.offset), 100)
            var grabbed = PageSwipe(start: edge.offset)
            grabbed.move(dx: delta / 100, dy: 0, time: 2, width: 1440, page: page, count: 3)
            XCTAssertEqual(grabbed.offset, edge.offset, accuracy: 1)
        }
    }

    @MainActor func testConsecutiveSlidesKeepVisibleTilesAndDeferOffscreenWork() throws {
        _ = NSApplication.shared
        guard Motion.enabled else { throw XCTSkip("Motion disabled") }
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        board.model.apply(sample(125), save: false)
        let strip = try XCTUnwrap(board.home.subviews.first)
        let layer = try XCTUnwrap(strip.layer)
        let first = try XCTUnwrap(board.home.current.first)
        XCTAssertEqual(strip.subviews.count, 70)
        board.turn(1)
        XCTAssertEqual(strip.subviews.count, 70)
        XCTAssertTrue(first.superview === strip)
        XCTAssertNotNil(layer.animation(forKey: "pageSlide"))
        board.home.scroll(to: 1)
        XCTAssertNotNil(layer.animation(forKey: "pageSlide"))
        board.turn(2)
        XCTAssertEqual(board.home.items.first, "a70")
        XCTAssertEqual(board.home.current.first?.id, "a70")
        XCTAssertTrue(first.superview === strip)
        board.turn(3, animated: false)
        XCTAssertNil(layer.animation(forKey: "pageSlide"))
        XCTAssertNil(first.superview)
        XCTAssertEqual(strip.subviews.count, 55)
    }

    @MainActor func testFastReleaseKeepsVelocityInBothDirections() throws {
        _ = NSApplication.shared
        guard Motion.enabled else { throw XCTSkip("Motion disabled") }
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1920, height: 1080), insets: .init())
        board.model.apply(sample(85), save: false)
        let layer = try XCTUnwrap(board.home.subviews.first?.layer)
        for speed in [-11000.0, 11000.0] {
            board.home.beginTracking(at: 0)
            for tick in 1...12 {
                board.home.track(dx: speed / 120, dy: 0, phase: tick == 12 ? .ended : .changed,
                                 time: Double(tick) / 120) { board.finishSwipe($0) }
            }
            let slide = try XCTUnwrap(layer.animation(forKey: "pageSlide") as? CABasicAnimation)
            let distance = try XCTUnwrap(slide.fromValue as? CGFloat)
            XCTAssertEqual(distance, speed < 0 ? 820 : -820, accuracy: 0.1)
            var point = [Float](repeating: 0, count: 2)
            try XCTUnwrap(slide.timingFunction).getControlPoint(at: 1, values: &point)
            let initialSpeed = -distance / slide.duration * Double(point[1] / point[0])
            XCTAssertEqual(initialSpeed, speed, accuracy: abs(speed) * 0.04)
            board.turn(board.home.page, animated: false)
        }
    }

    @MainActor func testHoldCancelAndRepeatedHorizontalSwipes() throws {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        board.model.apply(sample(95), save: false)
        let strip = try XCTUnwrap(board.home.subviews.first)
        let layer = try XCTUnwrap(strip.layer)
        var turns = 0
        func send(_ x: CGFloat, _ phase: NSEvent.Phase) {
            board.home.track(dx: x, dy: 0, phase: phase, time: CACurrentMediaTime()) {
                turns += 1
                board.turn($0, animated: false)
            }
        }
        send(-145, .began)
        send(-30, .changed)
        RunLoop.main.run(until: Date().addingTimeInterval(0.17))
        XCTAssertEqual(turns, 0)
        XCTAssertEqual(layer.transform.m41, -175)
        XCTAssertEqual(strip.frame.origin.x, 0)
        send(0, .cancelled)
        XCTAssertEqual(board.home.page, 0)
        XCTAssertEqual(layer.transform.m41, 0)
        for (x, page) in [(-200.0, 1), (-180.0, 2), (-170.0, 2), (150.0, 1), (300.0, 0)] {
            send(x, .began)
            send(0, .ended)
            XCTAssertEqual(board.home.page, page)
            XCTAssertEqual(layer.transform.m41, 0)
            XCTAssertEqual(strip.frame.origin.x, -1440 * CGFloat(page))
            XCTAssertEqual(board.home.current.first?.id, "a\(page * 35)")
        }
        XCTAssertEqual(turns, 6)
    }

    @MainActor func testPhaselessScrollOnlyCommitsOnceAndCanBeCancelled() {
        _ = NSApplication.shared
        let board = Board(model: LibraryController())
        board.resize(to: CGSize(width: 1440, height: 900), insets: .init())
        board.model.apply(sample(90), save: false)
        var turns = 0
        func push() {
            board.home.track(dx: -70, dy: 0, phase: [], time: CACurrentMediaTime()) {
                turns += 1
                board.turn($0, animated: false)
            }
        }
        push()
        push()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        XCTAssertEqual(turns, 1)
        XCTAssertEqual(board.home.page, 1)
        push()
        board.reset()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        XCTAssertEqual(turns, 1)
        XCTAssertEqual(board.home.page, 1)
    }
}
