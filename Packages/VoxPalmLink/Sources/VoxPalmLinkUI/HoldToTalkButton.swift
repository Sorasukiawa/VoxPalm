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
        view.label.text = title; view.accessibilityLabel = title
        view.isEnabled = enabled; view.alpha = enabled ? 1 : 0.45
        view.begin = begin; view.release = release; view.cancel = cancel
        if !active { view.resetInteraction() }
    }
    static func dismantleUIView(_ view: HoldControl, coordinator: ()) { view.abort() }
}

final class HoldControl: UIControl {
    let label = UILabel()
    var begin: (() -> Void)?
    var release: (() -> Void)?
    var cancel: (() -> Void)?
    private var held = false
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.9, green: 0.31, blue: 0.28, alpha: 1)
        layer.cornerCurve = .continuous
        label.textAlignment = .center; label.font = .preferredFont(forTextStyle: .title2)
        label.textColor = .white; label.numberOfLines = 0; label.isUserInteractionEnabled = false
        let icon = UIImageView(image: UIImage(systemName: "mic.fill"))
        icon.tintColor = .white; icon.preferredSymbolConfiguration = .init(textStyle: .title2)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let content = UIStackView(arrangedSubviews: [icon, label])
        content.alignment = .center; content.spacing = 10; content.isUserInteractionEnabled = false
        addSubview(content); content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([content.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
                                     content.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
                                     content.centerXAnchor.constraint(equalTo: centerXAnchor),
                                     content.centerYAnchor.constraint(equalTo: centerYAnchor)])
        isAccessibilityElement = true; accessibilityTraits = .button
        accessibilityHint = "双击开始录音，再次双击结束。也可使用取消按钮。"
        addTarget(self, action: #selector(down), for: .touchDown)
        addTarget(self, action: #selector(up), for: .touchUpInside)
        addTarget(self, action: #selector(abort), for: [.touchUpOutside, .touchCancel, .touchDragExit])
    }
    override func layoutSubviews() { super.layoutSubviews(); layer.cornerRadius = bounds.height / 2 }
    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? UIColor(red: 0.73, green: 0.22, blue: 0.19, alpha: 1) : UIColor(red: 0.9, green: 0.31, blue: 0.28, alpha: 1) }
    }
    required init?(coder: NSCoder) { nil }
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
