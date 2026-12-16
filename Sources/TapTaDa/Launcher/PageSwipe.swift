import AppKit

/// One physical gesture drives one page. Measure velocity in points per
/// second so that the same flick works at different event sampling rates.
struct PageSwipe {
    private var horizontal: Bool?
    private var pending = CGPoint.zero
    private(set) var lastTime: TimeInterval?
    private var velocity: CGFloat = 0
    private var distance: CGFloat = 0
    private(set) var offset: CGFloat = 0
    private let start: CGFloat

    init(start: CGFloat = 0, time: TimeInterval? = nil) {
        self.start = start
        offset = start
        lastTime = time
    }

    mutating func move(dx: CGFloat, dy: CGFloat, time: TimeInterval, width: CGFloat, page: Int, count: Int,
                       horizontalScale: CGFloat = 1) {
        guard width > 0 else { return }
        pending.x += dx
        pending.y += dy
        if horizontal == nil {
            guard max(abs(pending.x), abs(pending.y)) >= 3 else { return }
            horizontal = abs(pending.x) >= abs(pending.y)
        }
        let delta = horizontal == true ? pending.x * horizontalScale : pending.y
        pending = .zero
        guard delta != 0 else { return }
        let previous = offset
        distance += delta
        // A re-grab during edge rebound starts at an already resisted
        // displacement. Undo that compression before adding fresh input.
        let resistance: CGFloat = 0.28
        let rebounding = (page == 0 && start > 0) || (page == count - 1 && start < 0)
        let origin = rebounding ? start / max(0.001, resistance - abs(start) / width) : start
        let proposed = origin + distance
        if (page == 0 && proposed > 0) || (page == count - 1 && proposed < 0) {
            offset = resistance * proposed / (1 + abs(proposed) / width)
        } else {
            // Discard travel beyond a full page: the very first movement
            // back must pull the strip with it, even after a long sweep.
            let limit = max(width, abs(previous))
            offset = max(-limit, min(limit, proposed))
            distance = offset - origin
        }

        // Follow the visible strip's speed, including resistance at an edge.
        // Shorten the history on a reversal so the old flick can't win.
        let dt = max(0.001, time - (lastTime ?? time - 1.0 / 60))
        lastTime = time
        let speed = (offset - previous) / dt
        let history = speed * velocity < 0 ? 0.012 : 0.026
        velocity += (1 - exp(-dt / history)) * (speed - velocity)
    }

    func releaseVelocity(at time: TimeInterval) -> CGFloat {
        guard let lastTime else { return 0 }
        return velocity * exp(-max(0, time - lastTime - 0.016) / 0.032)
    }

    func step(at time: TimeInterval, width: CGFloat) -> Int {
        let speed = releaseVelocity(at: time)
        // A tiny nudge cannot fling a page. Let a deliberate reversal cancel
        // the turn without flinging to the other side of the starting page.
        let projected = offset + speed * 0.10
        guard abs(distance) >= 12, projected * distance > 0,
              abs(projected) > min(130, width * 0.12) else { return 0 }
        return projected < 0 ? 1 : -1
    }
}
