import Foundation

/// Only the average spread and centre are retained between four-finger frames.
/// Horizontal/vertical swipes and two-finger zoom should never toggle the grid.
public struct Pinch {
    public enum Direction { case inward, outward }
    private var baseline: (time: Double, fingers: Int, radius: Double, center: CGPoint)?
    private var fired = false

    public init() {}

    public mutating func update(time: Double, fingers: Int, radius: Double, center: CGPoint) -> Direction? {
        guard fingers == 4 || fingers == 5 else {
            if fingers < 3 { self = Pinch() }
            else { baseline = nil }
            return nil
        }
        guard !fired, radius > 0.01, radius < 0.8 else { return nil }
        guard let start = baseline, fingers == start.fingers, time >= start.time, time - start.time <= 0.9 else {
            baseline = (time, fingers, radius, center)
            return nil
        }
        let change = radius - start.radius
        let drift = hypot(start.center.x - center.x, start.center.y - center.y)
        guard time - start.time > 0.045, abs(change) > max(0.045, start.radius * 0.24),
              drift < abs(change) * 1.4 else { return nil }
        fired = true
        return change < 0 ? .inward : .outward
    }
}
