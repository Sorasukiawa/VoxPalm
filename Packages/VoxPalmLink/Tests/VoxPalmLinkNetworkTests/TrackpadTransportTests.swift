import Foundation
import Network
import Testing
import VoxPalmLink
@testable import VoxPalmLinkNetwork

@Test(.timeLimit(.minutes(1))) @MainActor func 触控板仅接收已开启设备且撤销或断开后清空状态() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try LinkDeviceStore(url: directory.appendingPathComponent("host.json"), credentials: MemoryCredentials())
    func pairedClient() throws -> (ClientPairingModel, UUID) {
        let remote = try LinkDeviceStore(url: directory.appendingPathComponent(UUID().uuidString), credentials: MemoryCredentials())
        let key = try LinkCredential(hostID: store.identity, clientID: remote.identity)
        for side in [store, remote] { try side.save(key); try side.activate(id: key.id) }
        return (ClientPairingModel(store: remote), key.id)
    }
    let (first, firstID) = try pairedClient(), (second, secondID) = try pairedClient()
    let host = HostPairingModel(store: store, loopbackOnly: true)
    var allowed = false, inputs: [TrackpadInput] = []
    host.canUseTrackpad = { allowed }
    host.onTrackpadInput = { inputs.append($0) }
    host.setEnabled(true)
    defer { first.stop(); second.stop(); host.setEnabled(false) }
    try await waitFor { host.ports.count == 2 }
    func connect(_ client: ClientPairingModel, _ id: UUID) throws {
        client.connect(id, endpoint: .hostPort(host: "127.0.0.1", port: try #require(host.ports[id])))
    }
    try connect(first, firstID); try connect(second, secondID)
    try await waitFor { first.trackpadEnabled == false && second.trackpadEnabled == false }
    host.setTrackpad(true, for: firstID)
    #expect(host.trackpadPeer == nil)
    allowed = true
    host.setTrackpad(true, for: firstID)
    try await waitFor { first.trackpadEnabled == true }
    first.sendTrackpad(.move(x: 6, y: -1)); first.sendTrackpad(.scroll(x: 2, y: 3)); first.sendTrackpad(.click)
    first.sendTest()
    try await waitFor { host.testCount == 1 }
    #expect(inputs == [.move(x: 6, y: -1), .scroll(x: 2, y: 3), .click])
    host.setTrackpad(true, for: secondID)
    // 第一台尚未收到关闭回执，Mac 仍须拒绝已在途的点击。
    first.sendTrackpad(.click); first.sendTest()
    try await waitFor { first.trackpadEnabled == false && second.trackpadEnabled == true && host.testCount == 2 }
    allowed = false
    second.sendTrackpad(.click)
    try await waitFor { second.trackpadEnabled == false }
    #expect(inputs.count == 3)
    allowed = true; host.setTrackpad(true, for: secondID)
    try await waitFor { second.trackpadEnabled == true }
    second.stop()
    try await waitFor { !host.trackpadClients.contains(secondID) }
    try connect(second, secondID)
    try await waitFor { second.trackpadEnabled == false }
    #expect(host.trackpadPeer == nil)
    host.setTrackpad(true, for: secondID)
    host.revoke(secondID)
    try await waitFor { second.connectedID == nil }
    #expect(host.trackpadPeer == nil && !host.trackpadClients.contains(secondID))
}

@Test func 触控板状态拒绝其他会话和非法标志() throws {
    let session = UUID()
    let body = Data(TrackpadStatus.frame(enabled: true, session: session).dropFirst(4))
    #expect(try TrackpadStatus.decode(body, session: session))
    #expect(throws: LinkError.invalidPayload) { try TrackpadStatus.decode(body, session: UUID()) }
    var bad = body; bad[bad.count - 1] = 2
    #expect(throws: LinkError.invalidPayload) { try TrackpadStatus.decode(bad, session: session) }
}

@Test(.timeLimit(.minutes(1))) @MainActor func 暂停清理未完成轻点且另一实例撤销后旧连接不再投递() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("host.json"), keys = MemoryCredentials()
    let store = try LinkDeviceStore(url: url, credentials: keys)
    let key = try LinkCredential(hostID: store.identity, clientID: UUID())
    try store.save(key); try store.activate(id: key.id)
    let host = HostPairingModel(store: store, loopbackOnly: true)
    host.canUseTrackpad = { true }
    var inputs: [TrackpadInput] = []
    host.onTrackpadInput = { inputs.append($0) }
    host.setEnabled(true); defer { host.setEnabled(false) }
    try await waitFor { host.ports[key.id] != nil }
    let client = SecureLinkClient(credential: key, endpoint: .hostPort(host: "127.0.0.1", port: try #require(host.ports[key.id])))
    var ready = false, statuses: [Bool] = [], feedback: [VoiceFeedback] = []
    client.onReady = { ready = true }; client.onTrackpadStatus = { statuses.append($0) }
    client.onVoiceFeedback = { feedback.append($0) }
    client.start(); defer { client.stop() }
    try await waitFor { ready }
    func button(_ name: String) throws {
        try client.send(.button(RemoteButton(id: name, phase: .down)))
        try client.send(.button(RemoteButton(id: name, phase: .up)))
    }
    // 旧手机不查询能力，仍能得到语音反馈，新 Mac 不能主动给它发送新帧。
    let audio = UUID()
    host.onAudioMessage = { peer, message in
        if case .audioStart = message { host.sendVoiceFeedback(VoiceFeedback(id: audio, state: .accepted), to: peer) }
    }
    try client.send(.audioStart(id: audio, format: PCMFormat(sampleRate: 16_000)))
    try client.send(.audioCancel(id: audio))
    try await waitFor { feedback.map(\.state) == [.accepted] }
    #expect(statuses.isEmpty && host.trackpadClients.isEmpty)

    try button(TrackpadStatus.query)
    try await waitFor { statuses == [false] }
    host.setTrackpad(true, for: key.id)
    try await waitFor { statuses.last == true }
    try client.send(.pointer(.button(.primary, .down))); try button("connection-test")
    try await waitFor { host.testCount == 1 }
    host.suspendTrackpad()
    host.setTrackpad(true, for: key.id)
    try client.send(.pointer(.button(.primary, .up))); try button("connection-test")
    try await waitFor { host.testCount == 2 }
    #expect(inputs.isEmpty)
    let other = try LinkDeviceStore(url: url, credentials: keys)
    try other.remove(id: key.id)
    try client.send(.pointer(.move(x: 3, y: 1))); try button("connection-test")
    try await waitFor { host.testCount == 3 }
    #expect(inputs.isEmpty && host.trackpadPeer == nil)
}

@Test(.timeLimit(.minutes(1))) @MainActor func 旧Mac忽略能力查询时新手机仍可接收语音反馈() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try LinkDeviceStore(url: dir.appendingPathComponent("client.json"), credentials: MemoryCredentials())
    let key = try LinkCredential(hostID: UUID(), clientID: store.identity), keys = MemoryCredentials()
    try keys.save(key); try store.save(key); try store.activate(id: key.id)
    let host = try SecureLinkHost(credential: key, store: keys, loopbackOnly: true)
    var port: NWEndpoint.Port?, queried = false
    host.onReady = { port = $0 }
    host.onMessage = { message in
        if case let .button(value) = message, value.id == TrackpadStatus.query { queried = true }
        if case let .audioStart(id, _) = message { host.sendVoiceFeedback(VoiceFeedback(id: id, state: .accepted)) }
    }
    host.start(); defer { host.stop() }
    try await waitFor { port != nil }
    let client = ClientPairingModel(store: store)
    var feedback: VoiceFeedback?
    client.onVoiceFeedback = { feedback = $0 }
    client.connect(key.id, endpoint: .hostPort(host: "127.0.0.1", port: try #require(port)))
    defer { client.stop() }
    try await waitFor { queried }
    let id = UUID()
    try client.sendAudio(.audioStart(id: id, format: PCMFormat(sampleRate: 16_000)))
    try await waitFor { feedback == VoiceFeedback(id: id, state: .accepted) }
    #expect(client.trackpadEnabled == nil && client.connectedID == key.id)
}
