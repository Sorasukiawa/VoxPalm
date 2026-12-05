import CoreGraphics
import Foundation
import VoxPalmLink

/// 以触摸区域的点为单位。双指的中心为滚动基准，手指数变化时不复用旧坐标。
struct TrackpadGesture {
    private enum Mode { case idle, finger, scroll, suppressed }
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
        // 保留不足一点的位移，慢速滚动也能连续输出整个像素。
        let x = (center.x - delivered.x).rounded(.towardZero)
        let y = (center.y - delivered.y).rounded(.towardZero)
        guard x != 0 || y != 0 else { return nil }
        delivered.x += x; delivered.y += y
        return mode == .scroll ? .scroll(x: x, y: y) : .move(x: x, y: y)
    }

    mutating func ended(center: CGPoint, time: TimeInterval, remaining: Int, inside: Bool) -> TrackpadInput? {
        let lastDelta = moved(center: center)
        let tap = mode == .finger && !moving && inside && time - beganAt <= 0.3
        mode = remaining == 0 ? .idle : .suppressed
        return tap ? .click : lastDelta
    }

    mutating func cancel(remaining: Int) { mode = remaining == 0 ? .idle : .suppressed }
}
