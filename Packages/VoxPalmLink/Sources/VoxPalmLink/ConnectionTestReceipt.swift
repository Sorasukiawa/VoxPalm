import Foundation

/// 只有支持回执的手机才在原连接测试消息后请求回执，旧客户端不会收到新类型帧。
public struct ConnectionTestReceipt: Equatable, Sendable {
    public let id: UUID
    public init(id: UUID = UUID()) { self.id = id }
    private static let prefix = "connection-test-receipt."
    private static let type: UInt8 = 4

    public var buttonID: String { Self.prefix + id.uuidString }
    public init?(buttonID: String) {
        guard buttonID.hasPrefix(Self.prefix),
              let id = UUID(uuidString: String(buttonID.dropFirst(Self.prefix.count))) else { return nil }
        self.init(id: id)
        guard self.buttonID == buttonID else { return nil }
    }

    public func frame(session: UUID) -> Data {
        var data = Data([0, 0, 0, 73, Self.type])
        data.append(contentsOf: session.uuidString.utf8)
        data.append(contentsOf: id.uuidString.utf8)
        return data
    }
    public static func matches(_ body: Data) -> Bool { body.first == type }
    public static func decode(_ body: Data, session: UUID) throws -> Self {
        let bytes = Array(body)
        guard bytes.count == 73, bytes[0] == type,
              String(decoding: bytes[1..<37], as: UTF8.self) == session.uuidString,
              let id = UUID(uuidString: String(decoding: bytes[37..<73], as: UTF8.self)) else {
            throw LinkError.invalidPayload
        }
        return Self(id: id)
    }
}
