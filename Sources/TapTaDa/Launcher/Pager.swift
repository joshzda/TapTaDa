import AppKit
import TapTaDaCore

/// One horizontal strip per grid, with adjacent pages ready to composite.
final class Pager: Canvas {
    private let strip = Canvas()
    private var tiles = [Int: [Tile]]()
    private var pages = [[String]]()
    private var library = Library()
    private(set) var metrics = GridMetrics(size: CGSize(width: 1440, height: 900))
    private(set) var page = 0
    var count: Int { pages.count }
    var items: [String] { pages.indices.contains(page) ? pages[page] : [] }
    var current: [Tile] { tiles[page] ?? [] }
    var activate: ((String) -> Void)?
    private var swipe: PageSwipe?
    private var releaseTime: TimeInterval?
    private let slideKey = "pageSlide"
    private var slideGeneration = 0
    private var lastWheel: TimeInterval = -1
    private var wheelEnd: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(strip)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ pages: [[String]], at page: Int, metrics: GridMetrics, library: Library,
                   dropping: String? = nil) {
        // Drops only change membership and order. Keep the actual layers,
        // including in-flight row wraps, instead of rasterizing three pages.
        var reusable = [String: Tile]()
        let previous = dropping != nil && self.page == page ? Set(items) : []
        if dropping != nil {
            reusable = Dictionary(uniqueKeysWithValues: tiles.values.joined().map { ($0.id, $0) })
            tiles.removeAll(keepingCapacity: true)
            if self.page != page { cancelGesture() }
        } else {
            reset()
        }
        self.pages = pages
        self.library = library
        self.metrics = metrics
        self.page = min(max(0, page), max(0, count - 1))
        frame = metrics.folderBox == .zero ? CGRect(origin: .zero, size: metrics.size) : metrics.folderBox
        if metrics.folderRows > 0 {
            layer?.cornerRadius = min(32, metrics.pitchY * 0.21)
            layer?.cornerCurve = .continuous
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.30).cgColor
            layer?.borderColor = NSColor.white.withAlphaComponent(0.13).cgColor
            layer?.borderWidth = 1
        }
        strip.frame = CGRect(x: -CGFloat(self.page) * bounds.width, y: 0,
                             width: bounds.width * CGFloat(max(1, count)), height: bounds.height)
        mount(reusing: reusable, dropping: dropping, previous: previous)
    }

    func reset() {
        cancelGesture()
        strip.layer?.removeAllAnimations()
        for tile in tiles.values.joined() { tile.removeFromSuperview() }
        tiles = [:]
        pages = []
        library = Library()
        page = 0
    }

    /// Only search results change here. The library and tile sizes are
    /// unchanged, so surviving matches keep their already drawn layers.
    func replaceResults(_ matches: [[String]]) {
        if matches == pages {
            scroll(to: 0, animated: false)
            return
        }
        cancelGesture()
        let reusable = Dictionary(uniqueKeysWithValues: tiles.values.joined().map { ($0.id, $0) })
        tiles.removeAll(keepingCapacity: true)
        pages = matches
        page = 0
        strip.frame = CGRect(x: 0, y: 0, width: bounds.width * CGFloat(max(1, count)), height: bounds.height)
        mount(reusing: reusable)
    }

    private func mount(reusing existing: [String: Tile] = [:], adjacent: Bool = true,
                       dropping: String? = nil, previous: Set<String> = []) {
        var reusable = existing
        let now = CACurrentMediaTime()
        if adjacent {
            for p in Array(tiles.keys) where abs(p - page) > 1 {
                for tile in tiles.removeValue(forKey: p) ?? [] { tile.removeFromSuperview() }
            }
        }
        let needed = adjacent ? [page, page - 1, page + 1] : [page]
        for p in needed where pages.indices.contains(p) && tiles[p] == nil {
            tiles[p] = pages[p].enumerated().map { index, id in
                let tile: Tile
                let frame = tileFrame(index, page: p)
                if let cached = reusable.removeValue(forKey: id) {
                    tile = cached
                    if let dropping {
                        tile.isHidden = false
                        tile.target = false
                        if tile.folder { tile.updatePreview(library) }
                        if p == page, previous.contains(id), id != dropping {
                            if tile.frame != frame {
                                tile.makeRoom(in: frame, pitch: metrics.pitchX, at: now, delay: 0)
                            }
                            return tile
                        }
                        tile.layer?.removeAnimation(forKey: Tile.insertionKey)
                        if p != page { tile.jiggle(false); tile.showRemove = false }
                    }
                } else {
                    tile = Tile(id, library: library, metrics: metrics, index: index)
                    tile.activate = { [weak self] in self?.activate?(id) }
                    strip.addSubview(tile)
                }
                tile.frame = frame
                return tile
            }
        }
        for tile in reusable.values { tile.removeFromSuperview() }
        setAccessibilityChildren(current)
    }

    func tileFrame(_ index: Int, page p: Int) -> CGRect {
        metrics.tile(index).offsetBy(dx: CGFloat(p) * bounds.width - frame.minX, dy: -frame.minY)
    }

    // The view frame stays at the logical page while the compositor moves
    // the strip. Re-grabbing a moving page starts at its on-screen location.
    private var displayedOffset: CGFloat {
        if let swipe { return swipe.offset }
        guard let layer = strip.layer, layer.animation(forKey: slideKey) != nil else { return 0 }
        guard let frame = layer.presentation() else { return 0 }
        return frame.position.x - layer.position.x + frame.transform.m41
    }

    var isSliding: Bool { abs(displayedOffset) > 1 }
    var slideDuration: TimeInterval { strip.layer?.animation(forKey: slideKey)?.duration ?? 0 }

    func beginTracking(at time: TimeInterval? = nil) {
        let start = displayedOffset
        cancelGesture()
        swipe = PageSwipe(start: start, time: time)
        strip.layer?.transform = CATransform3DMakeTranslation(start, 0, 0)
    }

    func scroll(to next: Int, animated: Bool = true) {
        let previous = page
        let target = min(max(0, next), max(0, count - 1))
        // More wheel ticks against the same boundary must not restart the slide.
        if animated, previous == target, swipe == nil { return }
        let width = bounds.width
        let distance = displayedOffset + CGFloat(target - previous) * width
        let gesture = swipe
        let lifted = releaseTime
        let animate = animated && abs(target - previous) < 2 && abs(distance) > 0.5 && width > 0 && Motion.enabled
        cancelGesture()
        if previous != target {
            page = target
            strip.setFrameOrigin(CGPoint(x: -CGFloat(page) * width, y: 0))
            // The destination is normally already drawn. Avoid constructing
            // another page of icons or evicting visible ones on finger lift.
            mount(adjacent: !animate)
        }
        guard animate else { return }

        let fraction = min(1.6, abs(distance) / width)
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = distance
        slide.toValue = 0
        if let gesture {
            let speed = lifted.map { gesture.releaseVelocity(at: $0) } ?? 0
            // A cubic's initial velocity is -distance / duration * y1 / x1.
            // Match the finger even for quick flicks and for short drags
            // that still have outward velocity when they spring back.
            let rate = -speed / distance
            let duration = Motion.duration(0.12 + 0.25 * sqrt(fraction))
            slide.duration = rate > 0 ? min(duration, max(0.09, 2.1 / rate)) : duration
            let slope = rate * slide.duration
            let x = min(0.28, (slope < 0 ? 0.32 : 0.85) / max(0.001, abs(slope)))
            slide.timingFunction = CAMediaTimingFunction(controlPoints: Float(x), Float(x * slope), 0.61, 1)
            // If the lift carries the final delta, present it on the next
            // refresh. With a separate zero-delta lift some or all of that
            // interval has already elapsed, so start moving immediately.
            if let lifted, let last = gesture.lastTime, let layer = strip.layer {
                let frame = 1.0 / Double(max(1, window?.screen?.maximumFramesPerSecond ?? 60))
                let remaining = max(0, frame - max(0, lifted - last))
                slide.beginTime = layer.convertTime(CACurrentMediaTime() + remaining, from: nil)
                slide.fillMode = .backwards
            }
        } else {
            slide.duration = Motion.duration(0.12 + 0.27 * sqrt(fraction))
            slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.24, 0.1872, 0.67, 1)
        }
        Motion.preferDisplayRate(slide, on: self)
        CATransaction.begin()
        if count > 2 {
            let generation = slideGeneration
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.slideGeneration == generation else { return }
                self.mount()
            }
        }
        strip.layer?.add(slide, forKey: slideKey)
        CATransaction.commit()
    }

    func cancelGesture() {
        slideGeneration &+= 1
        wheelEnd?.cancel()
        wheelEnd = nil
        swipe = nil
        releaseTime = nil
        strip.layer?.removeAnimation(forKey: slideKey)
        strip.layer?.transform = CATransform3DIdentity
    }

    func wheel(_ event: NSEvent, completed: @escaping (Int) -> Void) {
        guard count > 1, event.momentumPhase.isEmpty else { return }
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            let delta = abs(dx) > abs(dy) ? dx : dy
            guard event.timestamp - lastWheel > 0.22, delta != 0 else { return }
            lastWheel = event.timestamp
            completed(page + (delta < 0 ? 1 : -1))
            return
        }
        // Keep a horizontal trackpad sweep proportional to the viewport.
        // Pointer dragging and vertical scrolling stay in screen points.
        let scale = event.phase.isEmpty ? 1 : min(2.4, max(1, bounds.width / 960))
        track(dx: dx, dy: dy, phase: event.phase, time: event.timestamp,
              horizontalScale: scale, completed: completed)
    }

    func track(dx: CGFloat, dy: CGFloat, phase: NSEvent.Phase, time: TimeInterval,
               horizontalScale: CGFloat = 1, completed: @escaping (Int) -> Void) {
        guard count > 1, !phase.contains(.mayBegin) else { return }
        if swipe == nil && dx == 0 && dy == 0 { return }
        if phase.contains(.began) || swipe == nil { beginTracking() }
        guard var swipe else { return }
        if dx != 0 || dy != 0 {
            swipe.move(dx: dx, dy: dy, time: time, width: bounds.width, page: page, count: count,
                       horizontalScale: horizontalScale)
            self.swipe = swipe
            // A second swipe can arrive before the previous slide settles.
            let neighbor = page + (swipe.offset < 0 ? 1 : -1)
            if pages.indices.contains(neighbor), tiles[neighbor] == nil { mount() }
        }
        strip.layer?.transform = CATransform3DMakeTranslation(swipe.offset, 0, 0)
        if phase.contains(.cancelled) {
            completed(page)
        } else if phase.contains(.ended) {
            releaseTime = time
            completed(page + swipe.step(at: time, width: bounds.width))
        } else if phase.isEmpty {
            // Only devices without gesture phases need a quiet-time fallback.
            wheelEnd?.cancel()
            let finish = DispatchWorkItem { [weak self] in
                guard let self, let swipe = self.swipe else { return }
                completed(self.page + swipe.step(at: time, width: self.bounds.width))
            }
            wheelEnd = finish
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: finish)
        }
    }
}
