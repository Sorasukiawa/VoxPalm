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
    func makeUIView(context: Context) -> RoundKeyControl { RoundKeyControl() }
    func updateUIView(_ view: RoundKeyControl, context: Context) {
        view.accessibilityLabel = title
        view.accessibilityHint = "双击开始录音，再次双击结束。也可使用取消按钮。"
        view.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        view.isEnabled = enabled; view.alpha = enabled ? 1 : 0.45
        view.begin = begin; view.release = release; view.cancel = cancel
        if !active { view.resetInteraction() }
    }
    static func dismantleUIView(_ view: RoundKeyControl, coordinator: ()) { view.abort() }
}
#endif
