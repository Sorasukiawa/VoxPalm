#if os(iOS)
import SwiftUI
import UIKit
import VoxPalmLink

struct MobileTrackpad: View {
    let send: (TrackpadInput) -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TrackpadSurface(send: send)
                    .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 22))
                    .overlay(alignment: .center) {
                        Image(systemName: "hand.draw").font(.largeTitle).foregroundStyle(.tertiary)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                Text("单指移动光标，轻点点击，双指滚动。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("触控板").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成", action: close) } }
        }
    }
}

private struct TrackpadSurface: UIViewRepresentable {
    let send: (TrackpadInput) -> Void
    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.isMultipleTouchEnabled = true
        surface.isAccessibilityElement = true
        surface.accessibilityLabel = "Mac 触控板"
        surface.accessibilityTraits = .allowsDirectInteraction
        return surface
    }
    func updateUIView(_ surface: Surface, context: Context) { surface.send = send }
    static func dismantleUIView(_ surface: Surface, coordinator: ()) { surface.send = nil }
}

private final class Surface: UIView {
    var send: ((TrackpadInput) -> Void)?
    private var contacts: Set<UITouch> = []
    private var gesture = TrackpadGesture()

    private var touchCenter: CGPoint {
        let sum = contacts.reduce(CGPoint.zero) { sum, touch in
            let point = touch.location(in: self)
            return CGPoint(x: sum.x + point.x, y: sum.y + point.y)
        }
        return CGPoint(x: sum.x / CGFloat(contacts.count), y: sum.y / CGFloat(contacts.count))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        contacts.formUnion(touches)
        gesture.began(count: contacts.count, center: touchCenter, time: event?.timestamp ?? systemUptime)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !contacts.isEmpty else { return }
        if let input = gesture.moved(center: touchCenter) { send?(input) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !contacts.isDisjoint(with: touches) else { return }
        let point = touchCenter
        contacts.subtract(touches)
        if let input = gesture.ended(center: point, time: event?.timestamp ?? systemUptime,
                                     remaining: contacts.count, inside: bounds.contains(point)) { send?(input) }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        contacts.subtract(touches)
        gesture.cancel(remaining: contacts.count)
    }
    private var systemUptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
#endif
