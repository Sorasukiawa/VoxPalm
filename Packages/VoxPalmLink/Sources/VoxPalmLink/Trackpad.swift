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
        var data = Data([0, 0, 0, 38, frameType])
        data.append(contentsOf: session.uuidString.utf8)
        data.append(enabled ? 1 : 0)
        return data
    }

    public static func decode(_ body: Data, session: UUID) throws -> Bool {
        let bytes = Array(body)
        guard bytes.count == 38, bytes[0] == frameType,
              String(decoding: bytes[1..<37], as: UTF8.self) == session.uuidString,
              bytes[37] <= 1 else { throw LinkError.invalidPayload }
        return bytes[37] == 1
    }
}
