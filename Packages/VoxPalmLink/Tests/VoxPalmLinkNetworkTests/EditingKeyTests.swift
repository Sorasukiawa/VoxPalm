import Foundation
import Network
import Testing
import VoxPalmLink
@testable import VoxPalmLinkNetwork

@Test(.timeLimit(.minutes(1))) @MainActor func 编辑键只执行授权后的完整点击并回报结果() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try LinkDeviceStore(url: dir.appendingPathComponent("host.json"), credentials: MemoryCredentials())
    let key = try LinkCredential(hostID: store.identity, clientID: UUID())
    try store.save(key); try store.activate(id: key.id)
    let host = HostPairingModel(store: store, loopbackOnly: true)
    var posted: [RemoteEditingKey] = [], port: NWEndpoint.Port?, ready = false
    var replies: [EditingKeyFeedback] = []
    host.canUseTrackpad = { true }
    host.prepareEditingKey = { key in
        guard key != .enter else { return nil }
        return { posted.append(key); return true }
    }
    host.setEnabled(true); defer { host.setEnabled(false) }
    try await waitFor { port = host.ports[key.id]; return port != nil }
    let client = SecureLinkClient(credential: key, endpoint: .hostPort(host: "127.0.0.1", port: try #require(port)))
    client.onReady = { ready = true }; client.onEditingKeyFeedback = { replies.append($0) }
    client.start(); defer { client.stop() }
    try await waitFor { ready }
    func send(_ name: String, _ phases: [ButtonPhase] = [.down, .up]) throws {
        for phase in phases { try client.send(.button(RemoteButton(id: name, phase: phase))) }
    }
    try send(TrackpadStatus.query); try send(EditingKeyFeedback.query)
    try send(RemoteEditingKey.copy.rawValue); try send("connection-test")
    try await waitFor { host.testCount == 1 && replies == [.available] }
    #expect(posted.isEmpty && replies == [.available])
    host.setTrackpad(true, for: key.id)
    try send("edit-unknown"); try send(RemoteEditingKey.paste.rawValue, [.down, .cancel])
    try send(RemoteEditingKey.copy.rawValue, [.down]); try send("connection-test")
    try await waitFor { host.testCount == 2 }
    host.suspendTrackpad(); host.setTrackpad(true, for: key.id)
    try send(RemoteEditingKey.copy.rawValue, [.up]); try send(RemoteEditingKey.enter.rawValue)
    try send(RemoteEditingKey.undo.rawValue); try send("connection-test")
    try await waitFor { host.testCount == 3 && replies.last == .posted }
    #expect(posted == [.undo] && replies == [.available, .blocked, .posted])
}

@Test func 编辑键反馈拒绝未知值及旧会话() throws {
    let id = UUID()
    let body = Data(EditingKeyFeedback.available.frame(session: id).dropFirst(4))
    #expect(try EditingKeyFeedback.decode(body, session: id) == .available)
    #expect(throws: LinkError.invalidPayload) { try EditingKeyFeedback.decode(body, session: UUID()) }
    var invalid = body; invalid[invalid.count - 1] = 30
    #expect(throws: LinkError.invalidPayload) { try EditingKeyFeedback.decode(invalid, session: id) }
}
