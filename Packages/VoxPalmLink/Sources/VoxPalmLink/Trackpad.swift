import Foundation

/// 手机只生成这三种意图；完整轻点才会合成一次主键点击。
public enum TrackpadInput: Equatable, Sendable {
    case move(x: Double, y: Double)
    case scroll(x: Double, y: Double)
    case click
}

public enum TrackpadStatus {
    public static let query = "trackpad-status"
    public static let frameType: UInt8 = 2

    public static func frame(enabled: Bool, session: UUID) -> Data {
        ControlStatusFrame.encode(type: frameType, value: enabled ? 1 : 0, session: session)
    }

    public static func decode(_ body: Data, session: UUID) throws -> Bool {
        let value = try ControlStatusFrame.decode(body, type: frameType, session: session)
        guard value <= 1 else { throw LinkError.invalidPayload }
        return value == 1
    }
}

enum ControlStatusFrame {
    static func encode(type: UInt8, value: UInt8, session: UUID) -> Data {
        var data = Data([0, 0, 0, 38, type])
        data.append(contentsOf: session.uuidString.utf8)
        data.append(value)
        return data
    }

    static func decode(_ body: Data, type: UInt8, session: UUID) throws -> UInt8 {
        let bytes = Array(body)
        guard bytes.count == 38, bytes[0] == type,
              String(decoding: bytes[1..<37], as: UTF8.self) == session.uuidString else {
            throw LinkError.invalidPayload
        }
        return bytes[37]
    }
}
