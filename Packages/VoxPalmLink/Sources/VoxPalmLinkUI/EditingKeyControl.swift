#if os(iOS)
import SwiftUI
import UIKit
import VoxPalmLink

struct EditingKeyControl: UIViewRepresentable {
    let key: RemoteEditingKey
    let title: String
    let enabled: Bool
    let send: (ButtonPhase) -> Void

    func makeUIView(context: Context) -> KeySurface { KeySurface() }
    func updateUIView(_ view: KeySurface, context: Context) {
        view.send = send
        if !enabled { view.cancelPress() }
        view.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        view.isEnabled = enabled
        view.accessibilityIdentifier = key.rawValue
        view.accessibilityLabel = title
    }
    static func dismantleUIView(_ view: KeySurface, coordinator: ()) { view.cancelPress() }

    final class KeySurface: UIControl {
        var send: ((ButtonPhase) -> Void)?
        private var held = false
        override init(frame: CGRect) {
            super.init(frame: frame)
            isExclusiveTouch = true; isAccessibilityElement = true; accessibilityTraits = .button
            layer.cornerRadius = 16
            addTarget(self, action: #selector(begin), for: .touchDown)
            addTarget(self, action: #selector(finish), for: .touchUpInside)
            addTarget(self, action: #selector(cancelPress), for: [.touchCancel, .touchDragExit, .touchUpOutside])
        }
        required init?(coder: NSCoder) { nil }
        @objc private func begin() {
            guard isEnabled, !held else { return }
            held = true; backgroundColor = UIColor.white.withAlphaComponent(0.12); send?(.down)
        }
        @objc private func finish() { end(.up) }
        @objc func cancelPress() { end(.cancel) }
        private func end(_ phase: ButtonPhase) {
            guard held else { return }
            held = false; backgroundColor = .clear; send?(phase)
        }
        override func accessibilityActivate() -> Bool {
            guard isEnabled, !held else { return false }
            begin(); finish(); return true
        }
    }
}
#endif
