import CoreGraphics

enum HoldButtonBounds {
    static func contains(_ point: CGPoint, in bounds: CGRect) -> Bool {
        let radius = min(bounds.width, bounds.height) / 2
        return radius > 0 && hypot(point.x - bounds.midX, point.y - bounds.midY) <= radius
    }
}

#if os(iOS)
import SwiftUI
import UIKit

struct HoldToTalkButton: UIViewRepresentable {
    let title: String
    let enabled: Bool
    let active: Bool
    let begin: () -> Void
    let release: () -> Void
    let cancel: () -> Void
    func makeUIView(context: Context) -> HoldControl { HoldControl() }
    func updateUIView(_ view: HoldControl, context: Context) {
        view.accessibilityLabel = title
        view.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        view.isEnabled = enabled; view.alpha = enabled ? 1 : 0.45
        view.begin = begin; view.release = release; view.cancel = cancel
        if !active { view.resetInteraction() }
    }
    static func dismantleUIView(_ view: HoldControl, coordinator: ()) { view.abort() }
}

final class HoldControl: UIControl {
    var begin: (() -> Void)?
    var release: (() -> Void)?
    var cancel: (() -> Void)?
    private var held = false
    override init(frame: CGRect) {
        super.init(frame: frame)
        isExclusiveTouch = true
        backgroundColor = .clear
        isAccessibilityElement = true; accessibilityTraits = .button
        accessibilityHint = "双击开始录音，再次双击结束。也可使用取消按钮。"
    }
    required init?(coder: NSCoder) { nil }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        HoldButtonBounds.contains(point, in: bounds)
    }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, point(inside: touch.location(in: self), with: event) else { return false }
        isHighlighted = true; down(); return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard point(inside: touch.location(in: self), with: event) else {
            isHighlighted = false; abort(); return false
        }
        return held
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        isHighlighted = false
        if let touch, point(inside: touch.location(in: self), with: event) { up() } else { abort() }
    }
    override func cancelTracking(with event: UIEvent?) { isHighlighted = false; abort() }
    @objc private func down() { guard !held else { return }; held = true; begin?() }
    @objc private func up() { guard held else { return }; held = false; release?() }
    @objc func abort() { guard held else { return }; held = false; cancel?() }
    func resetInteraction() { held = false }
    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        if held { up() } else { down() }; return true
    }
}
#endif
