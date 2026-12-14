/// Relative jumps in the current episode. Repeated taps build on the pending seek.
public enum PlaybackJump: Int, Sendable {
    case backward = -10
    case forward = 10
    case opening = 90

    public static func doubleTap(onLeft: Bool) -> Self {
        onLeft ? .backward : .forward
    }

    public func target(from position: Double, duration: Double) -> Double? {
        guard position.isFinite else { return nil }
        let target = max(0, position + Double(rawValue))
        return duration.isFinite && duration > 0 ? min(duration, target) : target
    }
}
