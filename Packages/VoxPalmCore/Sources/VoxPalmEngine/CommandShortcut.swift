import AppKit
import Carbon.HIToolbox

extension KeyCombo {
    /// 解析当前布局下实际产生指定 Command 字母的虚拟键，兼容 Dvorak 和法式布局。
    @MainActor public static func command(_ letter: String, layout: TISInputSource? = nil) -> KeyCombo? {
        guard let source = layout ?? TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        defer { withExtendedLifetime(source) {} }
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
}
