#if os(iOS)
import SwiftUI
import UIKit
import VoxPalmLink

struct EditingKeyControl: UIViewRepresentable {
    let key: RemoteEditingKey
    let title: String
    let enabled: Bool
    let send: (ButtonPhase) -> Void

    func makeUIView(context: Context) -> RoundKeyControl {
        let view = RoundKeyControl()
        view.accessibilityHolds = false
        return view
    }
    func updateUIView(_ view: RoundKeyControl, context: Context) {
        if !enabled { view.abort() }
        view.begin = { send(.down) }
        view.release = { send(.up) }
        view.cancel = { send(.cancel) }
        view.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        view.isEnabled = enabled
        view.accessibilityIdentifier = key.rawValue
        view.accessibilityLabel = title
    }
    static func dismantleUIView(_ view: RoundKeyControl, coordinator: ()) { view.abort() }
}
#endif
