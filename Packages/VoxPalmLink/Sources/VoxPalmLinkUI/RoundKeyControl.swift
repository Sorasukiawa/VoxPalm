import CoreGraphics
import VoxPalmLink

enum RoundKeyBounds {
    static func contains(_ point: CGPoint, in bounds: CGRect) -> Bool {
        let radius = min(bounds.width, bounds.height) / 2
        return radius > 0 && hypot(point.x - bounds.midX, point.y - bounds.midY) <= radius
    }
}

/// 重复松开、滑出后松开和禁用后的迟到事件都不能再次结束一次按键。
struct RoundKeyPress {
    private(set) var held = false

    mutating func accepts(_ phase: ButtonPhase) -> Bool {
        let next = phase == .down
        guard held != next else { return false }
        held = next
        return true
    }

    func accessibilityPhases(hold: Bool) -> [ButtonPhase] {
        if hold { return [held ? .up : .down] }
        return held ? [] : [.down, .up]
    }
}

#if os(iOS)
import UIKit

final class RoundKeyControl: UIControl {
    var begin: (() -> Void)?
    var release: (() -> Void)?
    var cancel: (() -> Void)?
    var accessibilityHolds = true
    private var press = RoundKeyPress()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; isExclusiveTouch = true
        isAccessibilityElement = true; accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() { super.layoutSubviews(); layer.cornerRadius = min(bounds.width, bounds.height) / 2 }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        RoundKeyBounds.contains(point, in: bounds)
    }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, point(inside: touch.location(in: self), with: event) else { return false }
        apply(.down); return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard point(inside: touch.location(in: self), with: event) else { abort(); return false }
        return press.held
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch, point(inside: touch.location(in: self), with: event) { apply(.up) } else { abort() }
    }
    override func cancelTracking(with event: UIEvent?) { abort() }
    func abort() { apply(.cancel) }
    func resetInteraction() {
        _ = press.accepts(.cancel)
        setPressedAppearance(false)
    }
    private func apply(_ phase: ButtonPhase) {
        guard press.accepts(phase) else { return }
        setPressedAppearance(press.held)
        switch phase {
        case .down: begin?()
        case .up: release?()
        case .cancel: cancel?()
        }
    }
    private func setPressedAppearance(_ pressed: Bool) {
        isHighlighted = pressed
        let tint: UIColor = pressed ? .white.withAlphaComponent(0.16) : .clear
        guard backgroundColor != tint else { return }
        if UIAccessibility.isReduceMotionEnabled {
            layer.removeAnimation(forKey: "backgroundColor")
            backgroundColor = tint
        } else {
            UIView.animate(withDuration: pressed ? 0.055 : 0.16, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.backgroundColor = tint
            }
        }
    }
    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        let phases = press.accessibilityPhases(hold: accessibilityHolds)
        for phase in phases { apply(phase) }
        return !phases.isEmpty
    }
}
#endif
