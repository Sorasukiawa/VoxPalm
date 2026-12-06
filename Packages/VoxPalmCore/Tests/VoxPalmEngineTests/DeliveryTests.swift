import Testing
import AppKit
import ApplicationServices
@testable import VoxPalmEngine

// 出字、按回车前的目标检查（DeliveryRule）。

private let textArea = FieldFacts(role: "AXTextArea", valueSettable: true, text: "你好")
private let password = FieldFacts(role: "AXTextField", subrole: "AXSecureTextField", valueSettable: true)

@Test @MainActor func 连续粘贴两段后还原最初的多格式内容() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let original = NSPasteboardItem()
    original.setString("原内容", forType: .string)
    original.setData(Data([1, 2, 3]), forType: .rtf)
    board.writeObjects([original])
    let contents = TemporaryPasteboardContents(board)
    let first = try #require(contents.replace(with: "第一句"))
    let field = NSTextView()
    #expect(field.readSelection(from: board))
    let second = try #require(contents.replace(with: "第二句"))
    contents.restore(change: first)
    field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
    #expect(field.readSelection(from: board))
    #expect(field.string == "第一句第二句")
    contents.restore(change: second)
    #expect(board.string(forType: .string) == "原内容")
    #expect(board.data(forType: .rtf) == Data([1, 2, 3]))
}

@Test @MainActor func 用户在等待期间复制的内容优先() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let contents = TemporaryPasteboardContents(board)
    let first = try #require(contents.replace(with: "第一句"))
    board.clearContents()
    board.setString("用户新复制", forType: .string)
    let second = try #require(contents.replace(with: "第二句"))
    contents.restore(change: first)
    contents.restore(change: second)
    #expect(board.string(forType: .string) == "用户新复制")
    let third = try #require(contents.replace(with: "第三句"))
    board.clearContents()
    board.setString("再次复制", forType: .string)
    contents.restore(change: third)
    #expect(board.string(forType: .string) == "再次复制")
}

@Test func 密码框绝不贴也不按回车() {
    #expect(DeliveryRule.kind(password) == .secure)
    #expect(DeliveryRule.paste(trusted: true, field: password, changed: false) == .secureField)
    #expect(DeliveryRule.sendReturn(trusted: true, field: password, changed: false) == .secureField)
    // 标了受保护内容的输入框也算密码框
    let protected = FieldFacts(role: "AXTextArea", valueSettable: true, protected: true)
    #expect(DeliveryRule.paste(trusted: true, field: protected, changed: false) == .secureField)
    // 角色直接写成密码框的也算
    #expect(DeliveryRule.kind(FieldFacts(role: "AXSecureTextField", valueSettable: true)) == .secure)
    // 目标变了也照样报密码框
    #expect(DeliveryRule.paste(trusted: true, field: password, changed: true) == .secureField)
}

@Test func 只往能打字的输入框贴() {
    #expect(DeliveryRule.paste(trusted: true, field: textArea, changed: false) == nil)
    #expect(DeliveryRule.paste(trusted: true, field: FieldFacts(role: "AXTextField", valueSettable: true), changed: false) == nil)
    #expect(DeliveryRule.paste(trusted: true, field: FieldFacts(role: "AXComboBox", valueSettable: true), changed: false) == nil)
    // 系统「终端」的输入区：文字区域，但值不可写
    #expect(DeliveryRule.paste(trusted: true, field: FieldFacts(role: "AXTextArea", valueSettable: false), changed: false) == nil)
    // 只读的单行框、按钮、读不到焦点
    #expect(DeliveryRule.paste(trusted: true, field: FieldFacts(role: "AXTextField", valueSettable: false), changed: false) == .notEditable)
    #expect(DeliveryRule.paste(trusted: true, field: FieldFacts(role: "AXButton", valueSettable: true), changed: false) == .notEditable)
    #expect(DeliveryRule.paste(trusted: true, field: FieldFacts(role: nil, valueSettable: false), changed: false) == .notEditable)
    #expect(DeliveryRule.paste(trusted: true, field: nil, changed: false) == .notEditable)
}

@Test func 目标变了就不贴不按回车() {
    // 换了 App
    #expect(DeliveryRule.targetChanged(capturedPID: 10, currentPID: 11, sameElement: true))
    #expect(DeliveryRule.targetChanged(capturedPID: 10, currentPID: nil, sameElement: nil))
    // 同一个 App 换了输入框
    #expect(DeliveryRule.targetChanged(capturedPID: 10, currentPID: 10, sameElement: false))
    #expect(!DeliveryRule.targetChanged(capturedPID: 10, currentPID: 10, sameElement: true))
    // 按键那一刻没读到输入框：只比 App
    #expect(!DeliveryRule.targetChanged(capturedPID: 10, currentPID: 10, sameElement: nil))
    // 没记下目标（直接按「发送」键）：只看现在
    #expect(!DeliveryRule.targetChanged(capturedPID: nil, currentPID: 11, sameElement: nil))

    #expect(DeliveryRule.paste(trusted: true, field: textArea, changed: true) == .targetChanged)
    #expect(DeliveryRule.sendReturn(trusted: true, field: textArea, changed: true) == .targetChanged)
}

@Test func 缺辅助功能权限就只放剪贴板() {
    #expect(DeliveryRule.paste(trusted: false, field: textArea, changed: false) == .noPermission)
    #expect(DeliveryRule.paste(trusted: false, field: nil, changed: true) == .noPermission)
    #expect(DeliveryRule.sendReturn(trusted: false, field: textArea, changed: false) == .noPermission)
}

@Test func 回车只在有字的输入框里按() {
    #expect(DeliveryRule.sendReturn(trusted: true, field: textArea, changed: false) == nil)
    #expect(DeliveryRule.sendReturn(trusted: true, field: FieldFacts(role: "AXTextArea", valueSettable: true, text: ""), changed: false) == .emptyField)
    #expect(DeliveryRule.sendReturn(trusted: true, field: FieldFacts(role: "AXTextArea", valueSettable: true, text: " \n"), changed: false) == .emptyField)
    // 读不到字的不拦
    #expect(DeliveryRule.sendReturn(trusted: true, field: FieldFacts(role: "AXTextArea", valueSettable: true, text: nil), changed: false) == nil)
    #expect(DeliveryRule.sendReturn(trusted: true, field: FieldFacts(role: "AXButton", valueSettable: false, text: "确定"), changed: false) == .notEditable)
}

@Test func 焦点那一块里只有一个输入框才放光标进去() {
    let region = FieldFacts(role: "AXGroup", subrole: "AXLandmarkRegion", valueSettable: false)
    let composer = FieldFacts(role: "AXTextArea", valueSettable: true)
    let search = FieldFacts(role: "AXTextField", valueSettable: true)
    let readOnly = FieldFacts(role: "AXTextField", valueSettable: false)
    // 聊天 App：焦点在对话区，里面只有一个输入框
    #expect(DeliveryRule.soleEditable([composer]) == 0)
    #expect(DeliveryRule.soleEditable([readOnly, composer]) == 1)
    // 不止一个能打字的、一个都没有：不猜
    #expect(DeliveryRule.soleEditable([composer, search]) == nil)
    #expect(DeliveryRule.soleEditable([readOnly, region]) == nil)
    #expect(DeliveryRule.soleEditable([]) == nil)
    // 有密码框（像登录表单）：不猜
    #expect(DeliveryRule.soleEditable([search, password]) == nil)
    // 遇到读取失败、层数或数量上限，尚未查看的部分仍可能有密码框或其他输入框。
    #expect(DeliveryRule.soleEditable([composer], searchComplete: false) == nil)
}

@Test func 放好光标后必须还是选中的同一个输入框() {
    #expect(DeliveryRule.confirmsRefocus(expectedPID: 10, currentPID: 10, sameElement: true, field: textArea))
    #expect(!DeliveryRule.confirmsRefocus(expectedPID: 10, currentPID: 11, sameElement: true, field: textArea))
    #expect(!DeliveryRule.confirmsRefocus(expectedPID: 10, currentPID: 10, sameElement: false, field: textArea))
    #expect(!DeliveryRule.confirmsRefocus(expectedPID: 10, currentPID: 10, sameElement: nil, field: textArea))
    #expect(!DeliveryRule.confirmsRefocus(expectedPID: 10, currentPID: 10, sameElement: true, field: password))
}

@Test func 逐字输入分块不会拆开边界上的表情() {
    let prefix = String(repeating: "中", count: 15)
    let text = prefix + "😸尾"
    let chunks = TextInserter.unicodeChunks(text)
    #expect(chunks.map { String(decoding: $0, as: UTF16.self) } == [prefix, "😸尾"])
    #expect(chunks.flatMap { $0 } == Array(text.utf16))
    // 代理对刚好完整落在块尾时，不必拆到下一块。
    let exact = String(repeating: "文", count: 14) + "😸尾"
    #expect(TextInserter.unicodeChunks(exact).map(\.count) == [16, 1])
}

@Test func 逐字输入分块保留中文和空串() {
    #expect(TextInserter.unicodeChunks("").isEmpty)
    #expect(TextInserter.unicodeChunks("中文输入") == [Array("中文输入".utf16)])
    let text = String(repeating: "字", count: 33)
    let chunks = TextInserter.unicodeChunks(text)
    #expect(chunks.map(\.count) == [16, 16, 1])
    #expect(chunks.flatMap { $0 } == Array(text.utf16))
}

@Test func 没有焦点时请求辅助功能树并重新读取() {
    var reads = 0, requests = 0
    let result: (AXError, FieldFacts?) = FocusReader.read(patient: true, copy: { _ in
        reads += 1
        return reads == 1 ? (.noValue, nil) : (.success, textArea)
    }, requestAccessibility: { requests += 1; return .success })
    #expect(reads == 2 && requests == 1)
    #expect(result.0 == .success)
    #expect(DeliveryRule.paste(trusted: true, field: result.1, changed: false) == nil)
}

@Test func 目标拒绝辅助功能请求时仍不投递() {
    var reads = 0, requests = 0
    let result: (AXError, FieldFacts?) = FocusReader.read(patient: true, copy: { _ in
        reads += 1; return (.noValue, nil)
    }, requestAccessibility: { requests += 1; return .attributeUnsupported })
    #expect(reads == 1 && requests == 1 && result.0 == .noValue)
    #expect(DeliveryRule.paste(trusted: true, field: result.1, changed: false) == .notEditable)
}

@Test func 接受辅助功能请求也必须实际读到安全输入框() {
    for field in [nil, password, textArea] as [FieldFacts?] {
        var reads = 0
        let result: (AXError, FieldFacts?) = FocusReader.read(patient: false, copy: { _ in
            reads += 1; return reads == 1 ? (.noValue, nil) : (.success, field)
        }, requestAccessibility: { .success })
        if field == nil { #expect(DeliveryRule.paste(trusted: true, field: result.1, changed: false) == .notEditable) }
        if field == password { #expect(DeliveryRule.paste(trusted: true, field: result.1, changed: false) == .secureField) }
        #expect(DeliveryRule.paste(trusted: true, field: result.1, changed: true) != nil)
    }
}

@Test func 已有焦点或超时不启用额外辅助功能() {
    var timeouts: [Float] = [], requests = 0
    let result: (AXError, FieldFacts?) = FocusReader.read(patient: true, copy: { timeout in
        timeouts.append(timeout)
        return timeouts.count == 1 ? (.cannotComplete, nil) : (.success, textArea)
    }, requestAccessibility: { requests += 1; return .success })
    #expect(timeouts == [0.5, 1.5] && requests == 0 && result.0 == .success)
    let _: (AXError, FieldFacts?) = FocusReader.read(patient: false, copy: { _ in (.success, textArea) },
                                                    requestAccessibility: { requests += 1; return .success })
    #expect(requests == 0)
}

@Test func 延迟开放辅助功能时请求不会反复重置计时() {
    var activation = AccessibilityActivation(), clock: TimeInterval = 10, requests = 0
    let app = AccessibilityActivation.Application(pid: 10, launchedAt: Date(timeIntervalSince1970: 1))
    let first = activation.request(for: app, now: { clock }, activate: { requests += 1; return .success })
    #expect(first == .success)
    clock = 11
    let second = activation.request(for: app, now: { clock }, activate: { requests += 1; return .success })
    #expect(second == .success && requests == 1)
    #expect(activation.remaining(for: app, now: clock) == 1.25)
    #expect(activation.remaining(for: app, now: 13) == 0)
    let relaunched = AccessibilityActivation.Application(pid: 10, launchedAt: Date(timeIntervalSince1970: 2))
    #expect(activation.remaining(for: relaunched, now: clock) == 0)
    let fresh = activation.request(for: relaunched, now: { clock }, activate: { requests += 1; return .success })
    #expect(fresh == .success && requests == 2)
}

@Test func 请求不被支持时不引入等待且换前台立即拦截() {
    var activation = AccessibilityActivation()
    let app = AccessibilityActivation.Application(pid: 10, launchedAt: nil)
    let result = activation.request(for: app, now: { 10 }, activate: { .attributeUnsupported })
    #expect(result == .attributeUnsupported)
    #expect(activation.remaining(for: app, now: 10) == 0)
    #expect(!DeliveryRule.stillForeground(expectedPID: 10, currentPID: 11))
    #expect(!DeliveryRule.stillForeground(expectedPID: nil, currentPID: 10))
    #expect(!DeliveryRule.stillForeground(expectedPID: 10, currentPID: nil))
    #expect(DeliveryRule.stillForeground(expectedPID: 10, currentPID: 10))
}

@Test func 初次读取中换App也保留原目标基线() {
    let original = TextTarget(pid: 10, appName: "原目标", field: textArea, element: NSObject())
    let captured = original.confirmingForeground(11)
    #expect(captured.pid == 10 && captured.field == nil)
    #expect(captured.sameElement(as: original) == nil)
    let changed = DeliveryRule.targetChanged(capturedPID: captured.pid, currentPID: 11, sameElement: nil)
    #expect(changed)
    #expect(DeliveryRule.paste(trusted: true, field: textArea, changed: changed) == .targetChanged)
    #expect(original.confirmingForeground(10).field == textArea)
    #expect(original.confirmingForeground(nil).pid == 10)
}

@Test func 发键前最后重读拒绝同应用切框和读取时切换应用() {
    let first = NSObject(), second = NSObject()
    let captured = TextTarget(pid: 42, appName: nil, field: textArea, element: first)
    #expect(captured.isStillFocused(frontmost: { 42 }, focus: { first }))
    #expect(!captured.isStillFocused(frontmost: { 42 }, focus: { second }))
    #expect(!captured.isStillFocused(frontmost: { 42 }, focus: { nil }))
    var pid: Int32 = 42
    #expect(!captured.isStillFocused(frontmost: { pid }, focus: { pid = 43; return first }))
}

@Test @MainActor func 写入失败不发送粘贴并还原仍归自己的剪贴板() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("原内容", forType: .string)
    let contents = TemporaryPasteboardContents(board)
    let failed = contents.replace(with: "新内容", write: { _, _ in false })
    #expect(failed == nil)
    #expect(board.string(forType: .string) == "原内容")
    let changed = contents.replace(with: "新内容", write: { board, _ in
        board.clearContents(); board.setString("用户新复制", forType: .string)
        return false
    })
    #expect(changed == nil)
    #expect(board.string(forType: .string) == "用户新复制")
}

@Test @MainActor func 焦点检查期间剪贴板换了主人则不发键不覆盖() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let contents = TemporaryPasteboardContents(board)
    let change = try #require(contents.replace(with: "转写"))
    var posted = false
    let result = contents.dispatch(change: change, validate: {
        board.clearContents()
        board.setString("新复制", forType: .string)
        return true
    }, post: { posted = true; return true })
    #expect(!result && !posted)
    #expect(board.string(forType: .string) == "新复制")
}

@Test @MainActor func 临时粘贴和还原原子带瞬态标记并保留原隐私标记() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let original = NSPasteboardItem()
    original.setString("原文字", forType: .string)
    original.setData(Data([9, 8, 7]), forType: .rtf)
    board.writeObjects([original])
    let contents = TemporaryPasteboardContents(board)
    var publishedTypes: [NSPasteboard.PasteboardType] = []
    let change = try #require(contents.replace(with: "临时转写", write: { pasteboard, item in
        publishedTypes = item.types
        return pasteboard.writeObjects([item])
    }))
    #expect(board.changeCount == change)
    // 写入剪贴板前，瞬态与自动生成标记已和文本打包在同一项中一次发布。
    #expect(publishedTypes.contains(.string))
    #expect(publishedTypes.contains(TemporaryPasteboardContents.transientType))
    #expect(publishedTypes.contains(TemporaryPasteboardContents.autoGeneratedType))
    let field = NSTextView()
    #expect(field.readSelection(from: board))
    #expect(field.string == "临时转写")
    contents.restore(change: change)
    #expect(board.string(forType: .string) == "原文字")
    #expect(board.data(forType: .rtf) == Data([9, 8, 7]))
    #expect(board.types?.contains(TemporaryPasteboardContents.transientType) == true)
    #expect(board.types?.contains(TemporaryPasteboardContents.autoGeneratedType) != true)

    // 原剪贴板本身带有隐私/自动生成标记时，还原后不得丢弃。
    let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    let secret = NSPasteboardItem()
    secret.setString("一次性口令", forType: .string)
    secret.setData(Data(), forType: concealed)
    secret.setData(Data(), forType: TemporaryPasteboardContents.autoGeneratedType)
    board.clearContents()
    board.writeObjects([secret])
    let secondChange = try #require(contents.replace(with: "再次转写"))
    contents.restore(change: secondChange)
    #expect(board.string(forType: .string) == "一次性口令")
    #expect(board.types?.contains(concealed) == true)
    #expect(board.types?.contains(TemporaryPasteboardContents.autoGeneratedType) == true)
    #expect(board.types?.contains(TemporaryPasteboardContents.transientType) == true)

    #expect(contents.keep("留在剪贴板的字"))
    #expect(board.string(forType: .string) == "留在剪贴板的字")
    #expect(board.types?.contains(TemporaryPasteboardContents.transientType) != true)
    #expect(board.types?.contains(TemporaryPasteboardContents.autoGeneratedType) != true)

    // 多个独立剪贴板项（如图片项 + 富文本项）一起保存和还原时，各自数据都必须完整保留。
    let imageItem = NSPasteboardItem()
    let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    imageItem.setData(pngBytes, forType: .png)
    let rtfItem = NSPasteboardItem()
    let rtfBytes = Data("{\\rtf1 hi}".utf8)
    rtfItem.setData(rtfBytes, forType: .rtf)
    board.clearContents()
    #expect(board.writeObjects([imageItem, rtfItem]))
    let multiChange = try #require(contents.replace(with: "多项目临时转写"))
    contents.restore(change: multiChange)
    let restoredItems = try #require(board.pasteboardItems)
    #expect(restoredItems.count == 2)
    #expect(restoredItems[0].data(forType: .png) == pngBytes)
    #expect(restoredItems[1].data(forType: .rtf) == rtfBytes)
    #expect(board.types?.contains(TemporaryPasteboardContents.transientType) == true)
}
