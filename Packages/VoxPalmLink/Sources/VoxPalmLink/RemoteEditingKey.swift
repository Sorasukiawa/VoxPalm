import Foundation

/// 接收端只识别这五个编辑动作，不接收客户端指定的键码或修饰键。
public enum RemoteEditingKey: String, CaseIterable, Sendable {
    case undo = "edit-undo"
    case copy = "edit-copy"
    case paste = "edit-paste"
    case backspace = "edit-backspace"
    case enter = "edit-return"
}

public enum EditingKeyFeedback: UInt8, Sendable {
    case available = 1, posted, blocked
    public static let query = "edit-keys-status"
    static let type: UInt8 = 3

    public var message: String? {
        switch self {
        case .available, .posted: return nil
        case .blocked: return "请在 Mac 上选中可编辑的输入框，回车还需要框内已有文字。"
        }
    }

    public func frame(session: UUID) -> Data {
        ControlStatusFrame.encode(type: Self.type, value: rawValue, session: session)
    }
    public static func matches(_ body: Data) -> Bool { body.first == type }
    public static func decode(_ body: Data, session: UUID) throws -> Self {
        let code = try ControlStatusFrame.decode(body, type: type, session: session)
        guard let value = Self(rawValue: code) else { throw LinkError.invalidPayload }
        return value
    }
}
