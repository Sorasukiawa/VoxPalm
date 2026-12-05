import AppKit

/// 把文字放到光标所在的地方。默认走剪贴板粘贴（中文、表情都稳），粘贴完把剪贴板原来的内容放回去。
public enum TextInserter {
    public enum Method: String, Codable, CaseIterable, Sendable {
        case paste
        case type

        public var title: String {
            switch self {
            case .paste: return "粘贴（推荐）"
            case .type: return "逐字输入"
            }
        }
    }

    @MainActor
    public static func insert(_ text: String, method: Method = .paste) {
        _ = dispatch(text, method: method)
    }

    @MainActor static func dispatch(_ text: String, method: Method, validate: () -> Bool = { true }) -> Bool {
        guard !text.isEmpty else { return false }
        switch method {
        case .paste: return paste(text, validate: validate)
        case .type: return validate() && type(text)
        }
    }

    @MainActor
    private static let clipboard = TemporaryPasteboardContents(.general)

    @MainActor
    private static func paste(_ text: String, validate: () -> Bool) -> Bool {
        guard let shortcut = KeyCombo.command("v"), let change = clipboard.replace(with: text) else { return false }
        guard clipboard.dispatch(change: change, validate: validate, post: { KeyPoster.dispatch(shortcut) }) else {
            return false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { clipboard.restore(change: change) }
        return true
    }

    @MainActor public static func copyToClipboard(_ text: String) -> Bool { clipboard.keep(text) }

    private static func type(_ text: String) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        for chunk in unicodeChunks(text) {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { return false }
            for event in [down, up] {
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event.setIntegerValueField(.eventSourceUserData, value: KeyPoster.marker)
                event.post(tap: .cghidEventTap)
            }
        }
        return true
    }

    /// 每次最多发 16 个 UTF-16 单元；跨边界的表情等字符必须连同代理对一起发送。
    static func unicodeChunks(_ text: String) -> [[UniChar]] {
        let units = Array(text.utf16)
        var chunks: [[UniChar]] = []
        var index = 0
        while index < units.count {
            var end = min(index + 16, units.count)
            if end < units.count, (0xD800...0xDBFF).contains(units[end - 1]), (0xDC00...0xDFFF).contains(units[end]) {
                end -= 1
            }
            chunks.append(Array(units[index..<end]))
            index = end
        }
        return chunks
    }
}

/// 两次粘贴可能共用一个等待还原的时间段。只有剪贴板换了主人，才重新记下要还原的内容。
@MainActor
final class TemporaryPasteboardContents {
    private let board: NSPasteboard
    private var pendingChange: Int?
    private var saved: [NSPasteboardItem] = []

    init(_ board: NSPasteboard) { self.board = board }

    func replace(with text: String, options: NSPasteboard.ContentsOptions = .currentHostOnly,
                 write: (NSPasteboard, String) -> Bool = { $0.setString($1, forType: .string) }) -> Int? {
        if pendingChange != board.changeCount {
            saved = board.pasteboardItems?.map { item in
                let copy = NSPasteboardItem()
                for type in item.types {
                    if let data = item.data(forType: type) { copy.setData(data, forType: type) }
                }
                return copy
            } ?? []
        }
        let change = board.prepareForNewContents(with: options)
        pendingChange = change
        guard write(board, text), board.changeCount == change else {
            restore(change: change)
            return nil
        }
        return change
    }

    /// 焦点读取可能等待其他进程。读完再确认剪贴板仍是本轮写入的内容，然后立即发键。
    func dispatch(change: Int, validate: () -> Bool, post: () -> Bool) -> Bool {
        guard validate(), pendingChange == change, board.changeCount == change, post() else {
            restore(change: change)
            return false
        }
        return true
    }

    func keep(_ text: String) -> Bool {
        guard replace(with: text, options: []) != nil else { return false }
        pendingChange = nil; saved = []
        return true
    }

    func restore(change: Int) {
        guard pendingChange == change else { return }
        defer { pendingChange = nil; saved = [] }
        guard board.changeCount == change else { return }
        board.prepareForNewContents(with: .currentHostOnly)
        if !saved.isEmpty { board.writeObjects(saved) }
    }
}
