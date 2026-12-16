import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

@available(macOS 14.0, *)
@MainActor private final class SlideSampler: NSObject {
    let layer: CALayer
    var positions: [CGFloat] = []
    var times: [TimeInterval] = []
    var onFrame: (() -> Void)?

    init(_ layer: CALayer) { self.layer = layer }

    @objc func sample(_ link: CADisplayLink) {
        if let frame = layer.presentation() {
            times.append(CACurrentMediaTime())
            positions.append(frame.position.x + frame.transform.m41)
            onFrame?()
        }
    }
}

final class PageAnimationTests: XCTestCase {
    /// Sample the presentation layer once per display-link callback. This
    /// measures motion across samples, not actual GPU frame delivery.
    @MainActor func testLocalSlideMotion() throws {
        guard #available(macOS 14.0, *), ProcessInfo.processInfo.environment["TAPTADA_MOTION"] != nil else {
            throw XCTSkip("Set TAPTADA_MOTION on macOS 14+ for the windowed motion test")
        }
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first, let library = LayoutStorage.standard.load(),
              library.pages.count > 1, Motion.enabled else {
            throw XCTSkip("Requires a display, animation, and at least two saved pages")
        }
        let board = Board(model: LibraryController())
        let window = BoardWindow(board: board)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
        window.ignoresMouseEvents = true
        window.setFrame(screen.frame, display: false)
        board.model.apply(library, save: false)
        board.prepare(screen)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        let sampler = SlideSampler(try XCTUnwrap(board.home.subviews.first?.layer))
        let link = screen.displayLink(target: sampler, selector: #selector(SlideSampler.sample(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))

        let width = board.home.bounds.width
        for i in 1...6 {
            sampler.positions.removeAll(keepingCapacity: true)
            sampler.times.removeAll(keepingCapacity: true)
            let destination = i % 2
            board.turn(destination)
            RunLoop.main.run(until: Date().addingTimeInterval(0.55))
            let samples = sampler.positions
            let steps = zip(samples, samples.dropFirst()).map { abs($0 - $1) }
            XCTAssertEqual(try XCTUnwrap(samples.last), -CGFloat(destination) * width, accuracy: 1)
            XCTAssertTrue(samples.contains { $0 < -1 && $0 > -width + 1 })
            print(String(format: "Page slide %d at %d Hz, largest sample step %.1f pt, width %.0f pt",
                         i, screen.maximumFramesPerSecond, steps.max() ?? 0, width))
        }

        // Feed a steady drag at display cadence, then compare the last
        // finger-driven step to the first steps of the settling animation.
        for i in 1...6 {
            sampler.positions.removeAll(keepingCapacity: true)
            sampler.times.removeAll(keepingCapacity: true)
            let destination = i % 2
            let direction: CGFloat = destination == 1 ? -1 : 1
            let hz = Double(screen.maximumFramesPerSecond)
            let frames = Int((0.10 * hz).rounded())
            let delta = direction * width * (i <= 2 ? 1.8 : 5.8) / hz
            let lift = frames + (i > 4 ? 1 : 0)
            var tick = 0
            sampler.onFrame = {
                guard tick < lift else { return }
                tick += 1
                let phase: NSEvent.Phase = tick == 1 ? .began : (tick == lift ? .ended : .changed)
                board.home.track(dx: tick > frames ? 0 : delta, dy: 0, phase: phase, time: Double(tick) / hz) {
                    board.finishSwipe($0)
                }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.65))
            sampler.onFrame = nil
            let samples = sampler.positions
            let steps = zip(samples, samples.dropFirst()).map { ($1 - $0) * direction }
            XCTAssertEqual(tick, lift)
            XCTAssertEqual(try XCTUnwrap(samples.last), -CGFloat(destination) * width, accuracy: 1)
            XCTAssertTrue(steps.allSatisfy { $0 >= -1 }, "The strip reversed at release")
            // A delayed display-link callback may be followed by a short
            // interval. Report speed over actual elapsed time, not tick count.
            guard samples.count > frames + 2 else { return XCTFail("Missing release samples") }
            let elapsed = sampler.times[frames + 2] - sampler.times[frames]
            let speed = (samples[frames + 2] - samples[frames]) * direction / elapsed
            print(String(format: "Page release %d at %d Hz, input %.0f pt/s, next %.1f ms average %.0f pt/s",
                         i, Int(hz), abs(delta) * hz, elapsed * 1000, speed))
        }

        // Catch the moving page by its presentation position, hold, then
        // reverse. The logical destination has already changed to page 1.
        board.turn(1)
        RunLoop.main.run(until: Date().addingTimeInterval(Motion.duration(0.15)))
        let frame = try XCTUnwrap(sampler.layer.presentation())
        let caught = frame.position.x + frame.transform.m41
        XCTAssertTrue(caught < -width * 0.1 && caught > -width * 0.9)
        board.home.beginTracking(at: 2)
        RunLoop.main.run(until: Date().addingTimeInterval(0.09))
        XCTAssertEqual(try XCTUnwrap(sampler.positions.last), caught, accuracy: 8)
        board.home.track(dx: 60, dy: 0, phase: .changed, time: 2.10) { _ in XCTFail() }
        XCTAssertEqual(sampler.layer.position.x + sampler.layer.transform.m41, caught + 60, accuracy: 8)
        board.home.track(dx: 0, dy: 0, phase: .ended, time: 2.15) { board.finishSwipe($0) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.55))
        XCTAssertEqual(board.home.page, 0)
        XCTAssertEqual(try XCTUnwrap(sampler.positions.last), 0, accuracy: 1)
    }
}
