import AppKit
import Carbon.HIToolbox
import VoxPalmEngine
import VoxPalmLink

@MainActor enum PhoneEditingKeys {
    static func combination(_ key: RemoteEditingKey, layout: TISInputSource? = nil) -> KeyCombo? {
        let letter: String
        switch key {
        case .undo: letter = "z"
        case .copy: letter = "c"
        case .paste: letter = "v"
        case .backspace: return KeyCombo(keyCode: UInt16(kVK_Delete), display: "⌫")
        case .enter: return .returnKey
        }
        guard let source = layout ?? TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        // Command 在部分布局下会切回另一组键位，必须带上修饰键查询。
        return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { keyboard in
            for code: UInt16 in 0..<128 {
                var dead: UInt32 = 0, length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(keyboard, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8),
                                            UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                            &dead, chars.count, &length, &chars)
                if status == noErr, length == 1, String(decoding: chars.prefix(length), as: UTF16.self).lowercased() == letter {
                    return KeyCombo(keyCode: code, modifiers: CGEventFlags.maskCommand.rawValue, display: "⌘" + letter.uppercased())
                }
            }
            return nil
        }
    }

    static func allows(_ key: RemoteEditingKey, field: FieldFacts?, trusted: Bool) -> Bool {
        if key == .enter { return DeliveryRule.sendReturn(trusted: trusted, field: field, changed: false) == nil }
        return DeliveryRule.paste(trusted: trusted, field: field, changed: false) == nil
    }

    static func prepare(_ key: RemoteEditingKey) -> (() -> Bool)? {
        guard let captured = TextTarget.current(), DeliveryRule.kind(captured.field) == .editable else { return nil }
        return { post(key, captured: captured) }
    }

    private static func post(_ key: RemoteEditingKey, captured: TextTarget) -> Bool {
        guard let target = TextTarget.current(readText: key == .enter),
              captured.pid == target.pid, captured.sameElement(as: target) == true,
              allows(key, field: target.field, trusted: KeyPoster.canPost) else { return false }
        guard let combo = combination(key) else { return false }
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: false),
              target.isStillFocused() && KeyPoster.canPost else { return false }
        for event in [down, up] {
            event.flags = CGEventFlags(rawValue: combo.modifiers)
            event.setIntegerValueField(.eventSourceUserData, value: KeyPoster.marker)
            event.postToPid(target.pid)
        }
        return true
    }
}
