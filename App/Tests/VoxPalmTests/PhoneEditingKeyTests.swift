import AppKit
import Carbon.HIToolbox
import Testing
import VoxPalmEngine
import VoxPalmLink
@testable import VoxPalm

@Test @MainActor func 手机编辑键必须有权限和可编辑焦点且回车检查空白() {
    let secure = FieldFacts(role: "AXTextField", valueSettable: true, protected: true)
    let empty = FieldFacts(role: "AXTextArea", valueSettable: true, text: " ")
    let full = FieldFacts(role: "AXTextArea", valueSettable: true, text: "字")
    for key in RemoteEditingKey.allCases {
        #expect(!PhoneEditingKeys.allows(key, field: nil, trusted: true))
        #expect(!PhoneEditingKeys.allows(key, field: secure, trusted: true))
        #expect(!PhoneEditingKeys.allows(key, field: full, trusted: false))
        #expect(PhoneEditingKeys.allows(key, field: full, trusted: true))
    }
    #expect(!PhoneEditingKeys.allows(.enter, field: empty, trusted: true))
    #expect(PhoneEditingKeys.allows(.paste, field: empty, trusted: true))
    #expect(PhoneEditingKeys.combination(.backspace)?.keyCode == 51)
    #expect(PhoneEditingKeys.combination(.enter) == .returnKey)
}

@Test @MainActor func 编辑快捷键遵守美式及法式键盘的Command映射() throws {
    func code(_ identifier: String, _ key: RemoteEditingKey = .undo) throws -> UInt16? {
        let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
        let sources = TISCreateInputSourceList(filter, true).takeRetainedValue() as NSArray
        let value = try #require(sources.firstObject)
        let layout = value as! TISInputSource
        return PhoneEditingKeys.combination(key, layout: layout)?.keyCode
    }
    #expect(try code("com.apple.keylayout.US") == 6)
    #expect(try code("com.apple.keylayout.French") == 13)
    #expect(try code("com.apple.keylayout.US", .paste) == 9)
    #expect(try code("com.apple.keylayout.Dvorak", .paste) == 47)
}
