import Combine
import Foundation
@preconcurrency import Network
import VoxPalmLink

public extension SecureLinkError {
    var userMessage: String {
        switch self {
        case .expired: return "配对码已过期，请在 Mac 上生成新的二维码。"
        case .invalidCode, .invalidCredential: return "配对码无效，请重新扫码或完整粘贴。"
        case .storage: return "设备记录或钥匙串暂时不可用。待清理的记录可点击撤销重试；请勿删除原文件。"
        case .consumed: return "这个配对码已经使用，请在 Mac 上重新生成。"
        default: return "未能连接。请确认两端在同一局域网、Mac 已允许手机连接，并在系统设置中允许掌声访问本地网络。"
        }
    }
}

/// UI 只消费固定状态文本和数字，不记录配对码、密钥或远端消息正文。
@MainActor public final class HostPairingModel: ObservableObject {
    @Published public private(set) var devices: [LinkDeviceRecord]
    @Published public private(set) var enabled = false
    @Published public private(set) var code: String?
    @Published public private(set) var expiresAt: Date?
    @Published public private(set) var message = "开启后，已配对的手机可以连接这台 Mac。"
    @Published public private(set) var states: [UUID: String] = [:]
    @Published public private(set) var testCount = 0
    @Published public private(set) var trackpadClients: Set<UUID> = []
    @Published public private(set) var trackpadPeer: UUID?
    public var canUseTrackpad: () -> Bool = { false }
    public var onTrackpadInput: ((TrackpadInput) -> Void)?
    public var prepareEditingKey: ((RemoteEditingKey) -> (() -> Bool)?)?
    private var editingClients: Set<UUID> = []
    private var pendingKey: (key: RemoteEditingKey, post: (() -> Bool)?)?
    private var tapPending = false
    private let store: LinkDeviceStore
    private let loopbackOnly: Bool
    private var pairing: PairingHost?
    private var hosts: [UUID: SecureLinkHost] = [:]
    private var generation = UUID()
    public var onAudioMessage: ((UUID, LinkMessage) -> Void)?
    public var onPeerDisconnected: ((UUID) -> Void)?
    // 仅供回环测试选择动态端口，不经过 UI 或日志。
    var pairingPort: NWEndpoint.Port?
    var ports: [UUID: NWEndpoint.Port] = [:]

    public init(store: LinkDeviceStore, loopbackOnly: Bool = false) {
        self.store = store; self.loopbackOnly = loopbackOnly; devices = store.devices
    }
    public func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        if value {
            message = "等待已配对的手机连接。"
            for device in devices where device.state == .paired { startHost(device.id) }
        } else {
            generation = UUID(); cancelPairing()
            editingClients.removeAll(); pendingKey = nil
            trackpadClients.removeAll(); trackpadPeer = nil; tapPending = false
            for id in Array(hosts.keys) { onPeerDisconnected?(id) }
            let old = Array(hosts.values); hosts.removeAll(); states.removeAll(); ports.removeAll()
            old.forEach { $0.stop() }; message = "手机连接已关闭。"
        }
    }
    public func beginPairing() {
        guard enabled else { return }
        cancelPairing()
        guard devices.count < 32 else { message = "设备记录已满，请先撤销不用的设备。"; return }
        do {
            let invitation = try PairingInvitation(hostID: store.identity)
            let host = try PairingHost(invitation: invitation, store: store, loopbackOnly: loopbackOnly)
            pairing = host; let token = generation
            message = "正在准备配对…"
            host.onReady = { [weak self, weak host] port in
                guard let self, let host, self.generation == token, self.pairing === host else { return }
                self.pairingPort = port; self.code = try? invitation.pairingCode(); self.expiresAt = invitation.expiresAt
                self.message = "用手机里的掌声扫描二维码。"
            }
            host.onPaired = { [weak self, weak host] credential in
                guard let self, let host, self.generation == token, self.pairing === host else { return }
                self.clearInvitation()
                do {
                    try self.store.activate(id: credential.id); self.devices = self.store.devices
                    self.message = "手机已配对，可在手机上点击连接。"; self.startHost(credential.id)
                } catch { self.rollback(credential.id) }
            }
            host.onFailure = { [weak self, weak host] error in
                guard let self, let host, self.pairing === host else { return }
                self.clearInvitation(); self.devices = self.store.devices; self.message = error.userMessage
            }
            host.start()
        } catch { message = SecureLinkError.connection.userMessage }
    }
    private func clearInvitation() { pairing = nil; code = nil; expiresAt = nil; pairingPort = nil }
    public func cancelPairing() {
        let old = pairing; clearInvitation(); old?.cancel(); devices = store.devices
        if old != nil { message = "本次配对已取消。需要连接新手机时，可重新生成配对码。" }
    }
    private func rollback(_ id: UUID) {
        do { try store.remove(id: id) } catch { /* 目录保留待清理记录，用户可重试。 */ }
        devices = store.devices; message = SecureLinkError.storage.userMessage
    }
    private func startHost(_ id: UUID) {
        guard enabled, hosts[id] == nil else { return }
        do {
            guard let credential = try store.load(id: id), credential.hostID == store.identity else { throw SecureLinkError.storage }
            let host = try SecureLinkHost(credential: credential, store: store, loopbackOnly: loopbackOnly)
            hosts[id] = host; states[id] = "正在开启"; let token = generation
            host.onReady = { [weak self, weak host] port in
                guard let self, let host, self.generation == token, self.hosts[id] === host else { return }
                self.ports[id] = port; self.states[id] = "等待连接"
            }
            host.onConnected = { [weak self, weak host] in
                guard let self, let host, self.hosts[id] === host else { return }; self.states[id] = "已连接"
            }
            host.onDisconnected = { [weak self, weak host] in
                guard let self, let host, self.hosts[id] === host else { return }
                self.forgetTrackpad(id)
                self.onPeerDisconnected?(id); self.states[id] = "等待连接"
            }
            host.onUnavailable = { [weak self, weak host] in
                guard let self, let host, self.hosts[id] === host else { return }
                self.forgetTrackpad(id)
                self.onPeerDisconnected?(id)
                self.hosts.removeValue(forKey: id); self.ports.removeValue(forKey: id)
                self.states[id] = "连接不可用"; self.message = SecureLinkError.connection.userMessage
            }
            host.onMessage = { [weak self, weak host] value in
                guard let self, let host, self.hosts[id] === host else { return }
                if case let .button(button) = value, button.id == "connection-test", button.phase == .up {
                    self.testCount += 1
                }
                switch value {
                case let .button(button) where button.id == TrackpadStatus.query && button.phase == .up:
                    self.trackpadClients.insert(id)
                    host.sendTrackpadStatus(self.trackpadPeer == id)
                case let .button(button) where button.id == EditingKeyFeedback.query && button.phase == .up:
                    self.editingClients.insert(id)
                    host.sendEditingKeyFeedback(.available)
                case let .button(button):
                    if button.phase == .up, let receipt = ConnectionTestReceipt(buttonID: button.id) {
                        host.sendTestReceipt(receipt)
                    } else if let key = RemoteEditingKey(rawValue: button.id) {
                        self.receiveEditingKey(key, phase: button.phase, from: id)
                    }
                case let .pointer(pointer): self.receivePointer(pointer, from: id)
                case .audioStart, .audioChunk, .audioEnd, .audioCancel: self.onAudioMessage?(id, value)
                default: break
                }
            }
            host.start()
        } catch { states[id] = "凭据不可用，请撤销后重新配对"; message = SecureLinkError.storage.userMessage }
    }
    public func setTrackpad(_ enabled: Bool, for peer: UUID) {
        guard trackpadClients.contains(peer) else { return }
        if enabled {
            guard store.stillPaired(peer) else {
                message = "设备目录已变化，请重开掌声以读取最新配对。"
                return
            }
            guard canUseTrackpad() else {
                message = "请开启掌声的辅助功能权限，并确认监听已恢复且未在更新固件。"
                return
            }
            if let previous = trackpadPeer, previous != peer {
                hosts[previous]?.sendTrackpadStatus(false)
            }
            trackpadPeer = peer
            message = "已允许所选手机使用触控板与编辑键。"
        } else {
            guard trackpadPeer == peer else { return }
            trackpadPeer = nil
            message = "手机触控板已关闭。"
        }
        pendingKey = nil; tapPending = false
        hosts[peer]?.sendTrackpadStatus(enabled)
    }
    public func suspendTrackpad() {
        if let peer = trackpadPeer { setTrackpad(false, for: peer) }
    }
    private func forgetTrackpad(_ peer: UUID) {
        editingClients.remove(peer)
        trackpadClients.remove(peer)
        if trackpadPeer == peer {
            trackpadPeer = nil; pendingKey = nil; tapPending = false; message = "手机已断开，触控板已关闭。"
        }
    }
    private func acceptsControl(from peer: UUID) -> Bool {
        guard trackpadPeer == peer else { return false }
        guard canUseTrackpad(), store.stillPaired(peer) else { suspendTrackpad(); return false }
        return true
    }
    private func receiveEditingKey(_ key: RemoteEditingKey, phase: ButtonPhase, from peer: UUID) {
        guard editingClients.contains(peer), acceptsControl(from: peer) else { return }
        switch phase {
        case .down: pendingKey = (key, prepareEditingKey?(key))
        case .cancel: pendingKey = nil
        case .up:
            let pending = pendingKey
            pendingKey = nil
            guard let pending, pending.key == key else { return }
            let posted = pending.post?() == true
            hosts[peer]?.sendEditingKeyFeedback(posted ? .posted : .blocked)
        }
    }
    private func receivePointer(_ pointer: PointerMessage, from peer: UUID) {
        guard acceptsControl(from: peer) else { return }
        switch pointer {
        case let .move(x, y):
            tapPending = false; onTrackpadInput?(.move(x: x, y: y))
        case let .scroll(x, y):
            tapPending = false; onTrackpadInput?(.scroll(x: x, y: y))
        case .button(.primary, .down): tapPending = true
        case .button(.primary, .up):
            if tapPending { tapPending = false; onTrackpadInput?(.click) }
        default: tapPending = false
        }
    }
    public func revoke(_ id: UUID) {
        forgetTrackpad(id)
        onPeerDisconnected?(id)
        let host = hosts.removeValue(forKey: id); host?.stop(); ports.removeValue(forKey: id); states.removeValue(forKey: id)
        do { try store.remove(id: id); message = "已撤销。再次使用需要重新配对。" }
        catch { message = SecureLinkError.storage.userMessage }
        devices = store.devices
    }
    public func sendVoiceFeedback(_ feedback: VoiceFeedback, to peer: UUID) { hosts[peer]?.sendVoiceFeedback(feedback) }
}

public enum ConnectionTestStatus: Equatable, Sendable {
    case idle, waiting(UUID), confirmed, unconfirmed

    public var waiting: Bool { if case .waiting = self { return true }; return false }
    public var message: String? {
        switch self {
        case .idle: return nil
        case .waiting: return "正在等待 Mac 回执…"
        case .confirmed: return "Mac 已确认收到测试。"
        case .unconfirmed: return "未收到回执。如果 Mac 使用旧版掌声，请在 Mac 的「手机」页查看接收次数。"
        }
    }
}

@MainActor public final class ClientPairingModel: ObservableObject {
    @Published public private(set) var devices: [LinkDeviceRecord]
    @Published public private(set) var message = "在 Mac 的掌声设置中打开「手机」，再扫描二维码。"
    @Published public private(set) var busy = false
    @Published public private(set) var connectedID: UUID?
    @Published public private(set) var connectionTest: ConnectionTestStatus = .idle
    private var testDeadline: Task<Void, Never>?
    /// nil 包括尚未收到状态及只支持语音的旧版 Mac。
    @Published public private(set) var trackpadEnabled: Bool?
    @Published public private(set) var editingFeedback: EditingKeyFeedback?
    private let store: LinkDeviceStore
    private var discovery: LinkDiscovery?
    private var pairing: PairingClient?
    private var client: SecureLinkClient?
    private var deadline: Task<Void, Never>?
    private var generation = UUID()
    private var pressedEditingKeys: Set<RemoteEditingKey> = []
    public var onConnectionEnded: (() -> Void)?
    public var onVoiceFeedback: ((VoiceFeedback) -> Void)?
    public init(store: LinkDeviceStore) { self.store = store; devices = store.devices }

    public func pair(code: String) { pair(code: code, endpoint: nil) }
    // 测试注入回环端口；正常界面只允许按邀请标识发现。
    func pair(code: String, endpoint: NWEndpoint?) {
        do {
            let invitation = try PairingInvitation(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
            guard let id = UUID(uuidString: invitation.serviceName) else { throw SecureLinkError.invalidCode }
            // 在旧会话仍可用时先校验邀请，错误或过期的二维码不应断开当前 Mac。
            stop()
            busy = true; message = "正在寻找这台 Mac…"
            let token = generation
            find(id, pairing: true, endpoint: endpoint) { [weak self] endpoint in
                guard let self, self.generation == token else { return }
                do {
                    let exchange = try PairingClient(invitation: invitation, endpoint: endpoint, store: self.store)
                    self.pairing = exchange; self.message = "正在安全配对…"
                    exchange.onPaired = { [weak self] credential in
                        guard let self, self.generation == token else { return }
                        self.finishSearch(); self.pairing = nil; self.busy = false
                        do { try self.store.activate(id: credential.id); self.message = "配对成功，点击连接开始测试。" }
                        catch {
                            do { try self.store.remove(id: credential.id) } catch { /* 留给撤销重试。 */ }
                            self.message = SecureLinkError.storage.userMessage
                        }
                        self.devices = self.store.devices
                    }
                    exchange.onFailure = { [weak self] error in
                        guard let self, self.generation == token else { return }; self.fail(error)
                    }
                    exchange.start()
                } catch { self.fail((error as? SecureLinkError) ?? .connection) }
            }
        } catch {
            if busy { stop() }
            message = ((error as? SecureLinkError) ?? .invalidCode).userMessage
        }
    }
    public func connect(_ id: UUID) { connect(id, endpoint: nil) }
    func connect(_ id: UUID, endpoint: NWEndpoint?) {
        stop()
        do {
            guard let credential = try store.load(id: id) else { throw SecureLinkError.storage }
            busy = true; message = "正在寻找已配对的 Mac…"; let token = generation
            find(id, pairing: false, endpoint: endpoint) { [weak self] endpoint in
                guard let self, self.generation == token else { return }
                let client = SecureLinkClient(credential: credential, endpoint: endpoint); self.client = client
                client.onTestReceipt = { [weak self] receipt in
                    guard let self, self.generation == token, self.connectedID == id,
                          self.connectionTest == .waiting(receipt.id) else { return }
                    self.finishTest(.confirmed)
                }
                client.onEditingKeyFeedback = { [weak self] feedback in
                    guard let self, self.generation == token else { return }
                    self.editingFeedback = feedback
                }
                client.onTrackpadStatus = { [weak self] enabled in
                    guard let self, self.generation == token else { return }
                    if !enabled { self.cancelEditingKeys() }
                    self.trackpadEnabled = enabled
                }
                client.onVoiceFeedback = { [weak self] value in
                    guard let self, self.generation == token else { return }; self.onVoiceFeedback?(value)
                }
                client.onReady = { [weak self] in
                    guard let self, self.generation == token else { return }
                    self.finishSearch(); self.busy = false; self.connectedID = id
                    self.message = "已连接。可以使用手机麦克风，在 Mac 上转写。"
                    self.sendButton(TrackpadStatus.query)
                    self.sendButton(EditingKeyFeedback.query)
                }
                client.onDisconnected = { [weak self] _ in
                    guard let self, self.generation == token else { return }; self.fail(.connection)
                }
                client.start()
            }
        } catch { fail(.storage) }
    }
    private func find(_ id: UUID, pairing: Bool, endpoint: NWEndpoint?, found: @escaping (NWEndpoint) -> Void) {
        let token = generation
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(25)) } catch { return }
            guard let self, self.generation == token else { return }; self.fail(.timeout)
        }
        if let endpoint { found(endpoint); return }
        let browser = LinkDiscovery(); discovery = browser
        browser.onResults = { [weak self, weak browser] endpoints in
            guard let self, let browser, self.generation == token, self.discovery === browser,
                  let endpoint = endpoints.first else { return }
            browser.stop(); self.discovery = nil; found(endpoint)
        }
        browser.onUnavailable = { [weak self] in
            guard let self, self.generation == token else { return }; self.fail(.connection)
        }
        browser.start(serviceID: id, pairing: pairing)
    }
    private func finishSearch() { discovery?.stop(); discovery = nil; deadline?.cancel(); deadline = nil }
    public func stop() {
        // 先清除旧通道再回调，收音取消不能向下一条连接补发旧音频。
        generation = UUID(); finishSearch()
        let exchange = pairing; pairing = nil; exchange?.cancel()
        let old = client; client = nil; old?.stop()
        finishTest(.idle)
        pressedEditingKeys.removeAll()
        busy = false; connectedID = nil; trackpadEnabled = nil; editingFeedback = nil; devices = store.devices; message = "连接已停止，可点击连接重试。"
        onConnectionEnded?()
    }
    private func fail(_ error: SecureLinkError) { stop(); message = error.userMessage }
    public func sendTrackpad(_ input: TrackpadInput) {
        guard trackpadEnabled == true, connectedID != nil, let client else { return }
        do {
            switch input {
            case let .move(x, y): try client.send(.pointer(.move(x: x, y: y)))
            case let .scroll(x, y): try client.send(.pointer(.scroll(x: x, y: y)))
            case .click:
                try client.send(.pointer(.button(.primary, .down)))
                try client.send(.pointer(.button(.primary, .up)))
            }
        } catch { fail(.connection) }
    }
    public func sendEditingKey(_ key: RemoteEditingKey, phase: ButtonPhase) {
        guard let client, connectedID != nil else { return }
        switch phase {
        case .down:
            guard trackpadEnabled == true, editingFeedback != nil, pressedEditingKeys.insert(key).inserted else { return }
        case .up, .cancel:
            guard pressedEditingKeys.remove(key) != nil else { return }
        }
        do { try client.send(.button(RemoteButton(id: key.rawValue, phase: phase))) }
        catch { fail(.connection) }
    }
    private func cancelEditingKeys() {
        for key in Array(pressedEditingKeys) { sendEditingKey(key, phase: .cancel) }
    }
    public func sendTest() {
        guard connectedID != nil else { return }
        let receipt = ConnectionTestReceipt()
        finishTest(.waiting(receipt.id))
        testDeadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            guard let self, self.connectionTest == .waiting(receipt.id) else { return }
            self.finishTest(.unconfirmed)
        }
        // 顺序传输。旧 Mac 处理第一条并忽略第二条，新 Mac 处理到第二条才回执。
        sendButton("connection-test")
        sendButton(receipt.buttonID)
    }
    private func finishTest(_ status: ConnectionTestStatus) {
        testDeadline?.cancel(); testDeadline = nil
        connectionTest = status
    }
    private func sendButton(_ id: String) {
        guard connectedID != nil, let client else { return }
        do {
            try client.send(.button(RemoteButton(id: id, phase: .down)))
            try client.send(.button(RemoteButton(id: id, phase: .up)))
        } catch { fail(.connection) }
    }
    public func sendAudio(_ value: LinkMessage) throws {
        guard connectedID != nil, let client else { throw SecureLinkError.connection }
        switch value {
        case .audioStart, .audioChunk, .audioEnd, .audioCancel: try client.send(value)
        default: throw SecureLinkError.protocolViolation
        }
    }
    public func revoke(_ id: UUID) {
        // 清理活动会话或尚未完成的交换；移除其他闲置配对时保留当前 Mac。
        if busy || connectedID == id { stop() }
        do { try store.remove(id: id); message = "已移除 Mac。再次使用需要重新配对。" }
        catch { message = SecureLinkError.storage.userMessage }
        devices = store.devices
    }
}
