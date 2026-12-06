#if os(iOS)
import SwiftUI
import VoxPalmLinkNetwork

@MainActor public struct MobilePairingView: View {
    @ObservedObject private var model: ClientPairingModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var settingsOpen = false
    @State private var lastConnected: UUID?
    private enum FeedbackSource: Equatable {
        case none, attempt(UUID), session(UUID)
        var peer: UUID? {
            switch self {
            case .none: return nil
            case let .attempt(id), let .session(id): return id
            }
        }
    }
    @State private var feedbackSource: FeedbackSource = .none
    private enum ScanOrigin { case picker, settings }
    private struct ScanRequest: Identifiable {
        let id = UUID()
        let origin: ScanOrigin
    }
    @State private var scan: ScanRequest?
    @State private var cameraPermissionPending = false
    @State private var permissionGrace = PermissionGracePolicy()
    @State private var inactiveCheck: Task<Void, Never>?
    @State private var showPairingFeedback = false
    @StateObject private var voice: MobileVoiceModel

    public init(model: ClientPairingModel) {
        self.model = model
        _voice = StateObject(wrappedValue: MobileVoiceModel(link: model, microphone: PhoneMicrophone()))
    }

    public var body: some View {
        ZStack {
            MobileRemoteView(model: model, voice: voice, quickPeer: quickPeer,
                             reconnecting: reconnectTarget != nil, connectionNotice: connectionNotice,
                             connect: connect, settings: { settingsOpen = true },
                             requestMicrophone: { voice.requestPermission(onReply: permissionReplied) },
                             keepPickerDuringPrompt: scan?.origin == .picker || discoveringNewMac,
                             scan: { openScanner(.picker) }, showPairingFeedback: $showPairingFeedback)
        }
        .sheet(isPresented: $settingsOpen, onDismiss: {
            if scan?.origin == .settings { closeScanner() }
        }) {
            MobileSettingsView(model: model, voice: voice, status: settingsStatus,
                               statusPeer: showPairingFeedback ? nil : feedbackSource.peer,
                               scan: { openScanner(.settings) }, pair: submitPairing, connect: connect,
                               disconnect: { feedbackSource = .none; showPairingFeedback = false; model.stop() },
                               requestMicrophone: { voice.requestPermission(onReply: permissionReplied) },
                               remove: remove, done: { settingsOpen = false })
                .sheet(item: scannerBinding(for: .settings), content: scanSheet)
        }
        .sheet(item: scannerBinding(for: .picker), content: scanSheet)
        .onChange(of: model.connectedID) { id in
            if let id {
                lastConnected = id; feedbackSource = .session(id)
                voice.connected()
            } else if !model.busy, case .session = feedbackSource {
                // 原连接随后中断时，本轮断线信息优先于上一次无效配对码的提示。
                showPairingFeedback = false
            }
        }
        .tint(Color(red: 0.9, green: 0.31, blue: 0.28))
        .onChange(of: scenePhase) { phase in
            inactiveCheck?.cancel(); inactiveCheck = nil
            if phase == .active {
                voice.refreshPermission()
            } else {
                voice.cancel()
                if phase == .background {
                    stopConnection(); closeScanner(); settingsOpen = false; showPairingFeedback = false
                    permissionGrace.resetForBackground()
                } else {
                    switch permissionGrace.handleInactive(promptActive: permissionPromptActive) {
                    case .none: break
                    case .scheduleCheck: checkPermissionReturn()
                    case .disconnect: stopConnection()
                    }
                }
            }
        }
        .onDisappear { inactiveCheck?.cancel(); voice.cancel(); model.stop() }
    }

    private var permissionPromptActive: Bool {
        voice.requestingPermission || cameraPermissionPending || discoveringNewMac
    }
    private func stopConnection() { model.stop(); feedbackSource = .none }
    private func permissionReplied() {
        if permissionGrace.recordReply(isInactive: scenePhase == .inactive, isBackground: scenePhase == .background) == .scheduleCheck {
            checkPermissionReturn()
        }
    }
    private func checkPermissionReturn() {
        // 系统可能先回报授权，再短暂发送 inactive/active。持续失活仍须断开。
        inactiveCheck?.cancel()
        inactiveCheck = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard permissionGrace.shouldDisconnectAfterDelay(isInactive: scenePhase == .inactive,
                                                             promptActive: permissionPromptActive) else { return }
            stopConnection()
        }
    }

    private var discoveringNewMac: Bool { showPairingFeedback && model.busy && model.connectedID == nil }

    private var connectionNotice: String? {
        guard model.connectedID == nil, !model.busy, feedbackSource != .none else { return nil }
        if case .session = feedbackSource, voice.message == MobileVoiceModel.disconnectedMessage { return voice.message }
        return model.message
    }
    private var paired: [LinkDeviceRecord] { model.devices.filter { $0.state == .paired } }
    private var reconnectTarget: UUID? {
        guard model.connectedID == nil, let lastConnected, paired.contains(where: { $0.id == lastConnected }) else { return nil }
        return lastConnected
    }
    private var quickPeer: UUID? { reconnectTarget ?? (paired.count == 1 ? paired.first?.id : nil) }
    private func connect(_ id: UUID) {
        showPairingFeedback = false; feedbackSource = .attempt(id)
        model.connect(id)
    }
    private func remove(_ id: UUID) {
        showPairingFeedback = false
        model.revoke(id)
        feedbackSource = model.connectedID.map(FeedbackSource.session) ?? .none
    }
    private var settingsStatus: String? {
        if model.busy || showPairingFeedback { return model.message }
        return connectionNotice
    }

    private func openScanner(_ origin: ScanOrigin) {
        guard scenePhase == .active, scan == nil, !model.busy, !voice.active else { return }
        showPairingFeedback = false
        scan = ScanRequest(origin: origin)
    }
    private func closeScanner() { scan = nil; cameraPermissionPending = false }

    // 两个入口各自在当前页面上呈现同一个扫码流程，取消会回到打开它的位置。
    private func scannerBinding(for origin: ScanOrigin) -> Binding<ScanRequest?> {
        Binding(get: { scan?.origin == origin ? scan : nil }, set: { next in
            if next == nil, scan?.origin == origin { closeScanner() }
        })
    }
    private func scanSheet(_ request: ScanRequest) -> some View {
        ScannerSheet(switchingFromMac: model.connectedID != nil, permissionPending: { pending in
            guard scan?.id == request.id else { return }
            if cameraPermissionPending && !pending { permissionReplied() }
            cameraPermissionPending = pending
        }) { result in
            guard scan?.id == request.id else { return }
            closeScanner()
            if let result, request.origin != .settings || settingsOpen { submitPairing(result) }
        }
    }
    private func submitPairing(_ result: String) {
        guard scenePhase == .active, !model.busy, !voice.active else { return }
        showPairingFeedback = true
        model.pair(code: result)
        feedbackSource = model.connectedID.map(FeedbackSource.session) ?? .none
    }

}
#if DEBUG
/// 本地界面检查入口：只读空的临时目录，不实例化钥匙串，不开启网络或相机。
public struct MobilePairingPreview: View {
    public init() {}
    public var body: some View {
        if let store = try? LinkDeviceStore(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                            credentials: PreviewCredentials()) {
            MobilePairingView(model: ClientPairingModel(store: store)).disabled(true)
        } else { Text("预览初始化失败") }
    }
}
@MainActor private final class PreviewCredentials: LinkCredentialStore {
    func save(_ credential: LinkCredential) throws { throw SecureLinkError.storage }
    func load(id: UUID) throws -> LinkCredential? { nil }
    func remove(id: UUID) throws { throw SecureLinkError.storage }
}
#endif
#endif

/// 系统授权弹窗（麦克风/相机/局域网）与 scenePhase 失活之间的短暂宽限判定。
/// 抽离为跨平台纯状态机以便在 macOS 单元测试直接覆盖。
struct PermissionGracePolicy {
    enum Action: Equatable { case none, scheduleCheck, disconnect }
    static let replyWindow: Duration = .seconds(1)
    private(set) var lastReply: ContinuousClock.Instant?

    mutating func recordReply(isInactive: Bool, isBackground: Bool = false, now: ContinuousClock.Instant = .now) -> Action {
        guard !isBackground else { return .none }
        lastReply = now
        return isInactive ? .scheduleCheck : .none
    }

    mutating func handleInactive(promptActive: Bool, now: ContinuousClock.Instant = .now) -> Action {
        guard !promptActive else { return .none }
        if let reply = lastReply, reply.duration(to: now) < Self.replyWindow {
            return .scheduleCheck
        }
        return .disconnect
    }

    mutating func resetForBackground() {
        lastReply = nil
    }

    func shouldDisconnectAfterDelay(isInactive: Bool, promptActive: Bool) -> Bool {
        isInactive && !promptActive
    }
}
