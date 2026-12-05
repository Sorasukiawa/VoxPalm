#if os(iOS)
import SwiftUI
import UIKit
import VoxPalmLink

struct TrackpadSurface: UIViewRepresentable {
    @AppStorage(TrackpadPreferences.pointerKey) private var pointer = TrackpadSpeed.standard
    @AppStorage(TrackpadPreferences.scrollKey) private var scroll = TrackpadSpeed.standard
    @AppStorage(TrackpadPreferences.reverseKey) private var reverseScroll = false
    let send: (TrackpadInput) -> Void
    init(send: @escaping (TrackpadInput) -> Void) { self.send = send }
    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.isMultipleTouchEnabled = true
        surface.isAccessibilityElement = true
        surface.accessibilityLabel = "Mac 触控板"
        surface.accessibilityHint = "单指移动，轻点点击，双指滚动。"
        surface.accessibilityTraits = .allowsDirectInteraction
        return surface
    }
    func updateUIView(_ surface: Surface, context: Context) {
        surface.send = send
        surface.preferences = TrackpadPreferences(pointer: pointer, scroll: scroll, reverseScroll: reverseScroll)
    }
    static func dismantleUIView(_ surface: Surface, coordinator: ()) { surface.send = nil }
}

final class Surface: UIView {
    var send: ((TrackpadInput) -> Void)?
    var preferences = TrackpadPreferences()
    private var contacts: Set<UITouch> = []
    private var gesture = TrackpadGesture()
    private let contactLight = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contactLight.type = .radial
        contactLight.bounds = CGRect(x: 0, y: 0, width: 98, height: 98)
        contactLight.startPoint = CGPoint(x: 0.5, y: 0.5)
        contactLight.endPoint = CGPoint(x: 1, y: 1)
        contactLight.colors = [UIColor.white.withAlphaComponent(0.15).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        contactLight.opacity = 0
        layer.addSublayer(contactLight)
    }
    required init?(coder: NSCoder) { nil }

    // 位置直接跟手，只在出现与消失时改变亮度；视觉反馈不参加手势判定。
    private func showContact(at point: CGPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if let point { contactLight.position = point }
        let target: Float = point == nil ? 0 : 1
        guard contactLight.opacity != target else { return }
        let from = contactLight.presentation()?.opacity ?? contactLight.opacity
        contactLight.opacity = target
        if UIAccessibility.isReduceMotionEnabled {
            contactLight.removeAnimation(forKey: "opacity")
        } else {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = from; fade.toValue = target
            fade.duration = point == nil ? 0.16 : 0.07
            contactLight.add(fade, forKey: "opacity")
        }
    }

    private var touchCenter: CGPoint {
        let sum = contacts.reduce(CGPoint.zero) { sum, touch in
            let point = touch.location(in: self)
            return CGPoint(x: sum.x + point.x, y: sum.y + point.y)
        }
        return CGPoint(x: sum.x / CGFloat(contacts.count), y: sum.y / CGFloat(contacts.count))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if contacts.isEmpty { gesture.preferences = preferences }
        contacts.formUnion(touches)
        let center = touchCenter
        gesture.began(count: contacts.count, center: center, time: event?.timestamp ?? systemUptime)
        showContact(at: gesture.tracking ? center : nil)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !contacts.isEmpty else { return }
        let center = touchCenter
        showContact(at: gesture.tracking ? center : nil)
        if let input = gesture.moved(center: center) { send?(input) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !contacts.isDisjoint(with: touches) else { return }
        let point = touchCenter
        contacts.subtract(touches)
        showContact(at: nil)
        if let input = gesture.ended(center: point, time: event?.timestamp ?? systemUptime,
                                     remaining: contacts.count, inside: bounds.contains(point)) { send?(input) }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        contacts.subtract(touches)
        showContact(at: nil)
        gesture.cancel(remaining: contacts.count)
    }
    private var systemUptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
#endif
