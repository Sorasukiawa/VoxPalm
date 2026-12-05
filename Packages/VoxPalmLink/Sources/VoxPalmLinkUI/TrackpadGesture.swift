import CoreGraphics
import Foundation
import VoxPalmLink

/// 以触摸区域的点为单位。双指的中心为滚动基准，手指数变化时不复用旧坐标。
struct TrackpadGesture {
    private enum Mode { case idle, finger, scroll, suppressed }
    var preferences = TrackpadPreferences()
    private var mode = Mode.idle
    var tracking: Bool { mode == .finger || mode == .scroll }
    private var origin = CGPoint.zero
    private var delivered = CGPoint.zero
    private var beganAt: TimeInterval = 0
    private var moving = false

    mutating func began(count: Int, center: CGPoint, time: TimeInterval) {
        guard mode != .suppressed else { return }
        switch count {
        case 1 where mode == .idle: mode = .finger
        case 2: mode = .scroll
        default: mode = .suppressed
        }
        origin = center; delivered = center; beganAt = time; moving = false
    }

    mutating func moved(center: CGPoint) -> TrackpadInput? {
        guard tracking else { return nil }
        if mode == .finger && !moving {
            guard hypot(center.x - origin.x, center.y - origin.y) >= 5 else { return nil }
            moving = true
        }
        // 缩放后再取整，只扣除实际累积的位移，慢速细调不会吞掉小数。
        let gain = mode == .scroll ? preferences.scroll.gain : preferences.pointer.gain
        let x = ((center.x - delivered.x) * gain).rounded(.towardZero)
        let y = ((center.y - delivered.y) * gain).rounded(.towardZero)
        guard x != 0 || y != 0 else { return nil }
        delivered.x += x / gain; delivered.y += y / gain
        let limit = CGFloat(LinkLimits.maximumPointerDelta)
        let dx = min(limit, max(-limit, x)), dy = min(limit, max(-limit, y))
        if mode == .scroll {
            return preferences.reverseScroll ? .scroll(x: -dx, y: -dy) : .scroll(x: dx, y: dy)
        }
        return .move(x: dx, y: dy)
    }

    mutating func ended(center: CGPoint, time: TimeInterval, remaining: Int, inside: Bool) -> TrackpadInput? {
        let lastDelta = moved(center: center)
        let tap = mode == .finger && !moving && inside && time - beganAt <= 0.3
        mode = remaining == 0 ? .idle : .suppressed
        return tap ? .click : lastDelta
    }

    mutating func cancel(remaining: Int) { mode = remaining == 0 ? .idle : .suppressed }
}
