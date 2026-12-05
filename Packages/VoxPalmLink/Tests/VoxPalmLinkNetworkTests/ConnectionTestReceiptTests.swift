import Foundation
import Network
import Testing
import VoxPalmLink
@testable import VoxPalmLinkNetwork

@Test func 连接回执只接受对应会话和固定格式() throws {
    let session = UUID(), receipt = ConnectionTestReceipt()
    let body = Data(receipt.frame(session: session).dropFirst(4))
    #expect(try ConnectionTestReceipt.decode(body, session: session) == receipt)
    #expect(ConnectionTestReceipt(buttonID: receipt.buttonID) == receipt)
    #expect(ConnectionTestReceipt(buttonID: "connection-test") == nil)
    #expect(ConnectionTestReceipt(buttonID: receipt.buttonID + "-x") == nil)
    #expect(throws: LinkError.invalidPayload) { try ConnectionTestReceipt.decode(body, session: UUID()) }
    #expect(throws: LinkError.invalidPayload) { try ConnectionTestReceipt.decode(Data(body.dropLast()), session: session) }
}

@Test(.timeLimit(.minutes(1))) @MainActor func 旧主机仍收到测试且迟到或不对应的回执不报成功() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try LinkDeviceStore(url: dir.appendingPathComponent("client.json"), credentials: MemoryCredentials())
    let key = try LinkCredential(hostID: UUID(), clientID: store.identity), keys = MemoryCredentials()
    try keys.save(key); try store.save(key); try store.activate(id: key.id)
    let host = try SecureLinkHost(credential: key, store: keys, loopbackOnly: true)
    var port: NWEndpoint.Port?, count = 0, requests: [ConnectionTestReceipt] = []
    host.onReady = { port = $0 }
    host.onMessage = { value in
        guard case let .button(button) = value, button.phase == .up else { return }
        if button.id == "connection-test" { count += 1 }
        if let receipt = ConnectionTestReceipt(buttonID: button.id) { requests.append(receipt) }
    }
    host.start(); defer { host.stop() }
    try await waitFor { port != nil }
    let client = ClientPairingModel(store: store)
    client.connect(key.id, endpoint: .hostPort(host: "127.0.0.1", port: try #require(port)))
    defer { client.stop() }
    try await waitFor { client.connectedID == key.id }

    client.sendTest(); try await waitFor { requests.count == 1 }
    let first = requests[0]
    #expect(client.connectionTest == .waiting(first.id) && count == 1)
    try await waitFor { client.connectionTest == .unconfirmed }
    client.sendTest(); try await waitFor { requests.count == 2 }
    let second = requests[1]
    host.sendTestReceipt(first)
    // 同一 TLS 流后发语音反馈，读到它时上一帧也已处理。
    var barrier = false
    client.onVoiceFeedback = { _ in barrier = true }
    host.sendVoiceFeedback(VoiceFeedback(id: UUID(), state: .unavailable))
    try await waitFor { barrier }
    #expect(client.connectionTest == .waiting(second.id) && count == 2)
    host.sendTestReceipt(second)
    try await waitFor { client.connectionTest == .confirmed }
    client.sendTest(); client.stop()
    #expect(client.connectionTest == .idle)
}
