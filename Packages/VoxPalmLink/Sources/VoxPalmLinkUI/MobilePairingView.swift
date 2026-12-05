#if os(iOS)
import SwiftUI
import VoxPalmLinkNetwork

@MainActor public struct MobilePairingView: View {
    private enum Panel: String, Identifiable {
        case settings, devices
        var id: Self { self }
    }
    @ObservedObject private var model: ClientPairingModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var panel: Panel?
    @State private var lastConnected: UUID?
    private enum FeedbackSource { case none, attempt, session }
    @State private var feedbackSource: FeedbackSource = .none
    @State private var scanning = false
    @State private var manual = false
    @State private var code = ""
    @StateObject private var voice: MobileVoiceModel

    public init(model: ClientPairingModel) {
        self.model = model
        _voice = StateObject(wrappedValue: MobileVoiceModel(link: model, microphone: PhoneMicrophone()))
    }

    public var body: some View {
        ZStack {
            MobileRemoteView(model: model, voice: voice, reconnecting: reconnectTarget != nil,
                             connectionNotice: connectionNotice,
                             choose: chooseMac, settings: { panel = .settings })
                .id(model.connectedID)
        }
        .sheet(item: $panel, onDismiss: clearEntry) { current in
            if current == .settings { settingsPanel } else { devicePicker }
        }
        .onChange(of: model.connectedID) { id in
            if let id {
                lastConnected = id; feedbackSource = .session
                voice.connected()
            }
        }
        .tint(Color(red: 0.9, green: 0.31, blue: 0.28))
        .onChange(of: scenePhase) { phase in
            if phase != .active { voice.cancel() } else { voice.refreshPermission() }
            if phase == .background || (phase == .inactive && !voice.requestingPermission) { model.stop(); feedbackSource = .none }
            if phase == .background { clearEntry(); panel = nil }
        }
        .onDisappear { voice.cancel(); model.stop() }
    }

    private var connectionNotice: String? {
        guard model.connectedID == nil, !model.busy, feedbackSource != .none else { return nil }
        return feedbackSource == .session && voice.message == MobileVoiceModel.disconnectedMessage ? voice.message : model.message
    }
    private var paired: [LinkDeviceRecord] { model.devices.filter { $0.state == .paired } }
    private var reconnectTarget: UUID? {
        guard model.connectedID == nil, let lastConnected, paired.contains(where: { $0.id == lastConnected }) else { return nil }
        return lastConnected
    }
    private func chooseMac() {
        if model.busy { panel = .settings }
        else if model.connectedID != nil { panel = .devices }
        else if let id = reconnectTarget { connect(id) }
        else if paired.count == 1, let device = paired.first { connect(device.id) }
        else { panel = paired.isEmpty ? .settings : .devices }
    }
    private func connect(_ id: UUID) {
        panel = nil; feedbackSource = .attempt
        model.connect(id)
    }
    private func clearEntry() { scanning = false; manual = false; code = "" }

    private var devicePicker: some View {
        NavigationStack {
            List {
                ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                    if device.state == .paired {
                        Button {
                            if model.connectedID == device.id { panel = nil } else { connect(device.id) }
                        } label: {
                            HStack {
                                Label("Mac \(index + 1)", systemImage: "laptopcomputer")
                                Spacer()
                                if model.connectedID == device.id { Image(systemName: "checkmark").accessibilityLabel("已连接") }
                            }
                        }.buttonStyle(.borderless)
                    }
                }
            }.navigationTitle("选择 Mac").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { panel = nil } } }
        }.presentationDetents([.medium, .large])
    }

    private var settingsPanel: some View {
        NavigationStack {
            List {
                Section("配对新 Mac") {
                    Button { scanning = true } label: { Label("扫描 Mac 上的二维码", systemImage: "qrcode.viewfinder") }
                        .disabled(model.busy || model.connectedID != nil)
                    Button("使用一次性长码") { manual = true }.disabled(model.busy || model.connectedID != nil)
                }
                Section {
                    Text(model.message).font(.callout).foregroundStyle(.secondary)
                    if model.busy { Button("取消连接或配对") { feedbackSource = .none; model.stop() } }
                }
                deviceRows
                if !voice.microphoneAllowed {
                    Section("语音") {
                        Button("启用手机麦克风") { voice.requestPermission() }.disabled(voice.requestingPermission)
                        if voice.message != MobileVoiceModel.idleMessage { Text(voice.message).font(.footnote) }
                    }
                }
                Section {
                    Text("两端需要在同一网络。在 Mac 的掌声设置中允许手机连接，并为这台手机开启触控板与编辑键。")
                    Text("按住说话使用 Mac 的内置转写。移出按钮或离开前台会取消录音。")
                }.font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { panel = nil } } }
            .sheet(isPresented: $scanning) {
                ScannerSheet { result in
                    guard scanning, panel == .settings, scenePhase == .active else { return }
                    scanning = false
                    if let result { model.pair(code: result) }
                }
            }
            .sheet(isPresented: $manual, onDismiss: { code = "" }) {
                NavigationStack {
                    Form {
                        Section("粘贴 Mac 显示的完整长码") {
                            TextEditor(text: $code).frame(minHeight: 160).font(.system(.caption, design: .monospaced))
                                .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                                .onChange(of: code) { value in
                                    if value.utf8.count > 2048 { code = String(value.prefix(2048)) }
                                }
                            Text("一次性长码五分钟有效，请勿分享。").font(.footnote)
                        }
                        Button("开始配对") { let submitted = code; code = ""; manual = false; model.pair(code: submitted) }
                            .disabled(code.isEmpty)
                    }
                    .navigationTitle("长码配对").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { manual = false; code = "" } } }
                }
            }
        }
    }

    @ViewBuilder private var deviceRows: some View {
        Section("我的 Mac") {
            if model.devices.isEmpty { Text("还没有配对的 Mac").foregroundStyle(.secondary) }
            ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                VStack(alignment: .leading, spacing: 10) {
                    Label("Mac \(index + 1)", systemImage: "laptopcomputer")
                    if device.state == .paired {
                        if model.connectedID == device.id {
                            Text("已连接").foregroundStyle(.green)
                            Button("发送连接测试") { model.sendTest() }.buttonStyle(.borderedProminent).disabled(voice.active)
                            Text("在 Mac「手机」页查看次数。此按钮不会录音或操作其他 App。")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("断开连接") { feedbackSource = .none; model.stop(); panel = nil }
                        } else { Button("连接") { connect(device.id) }.disabled(model.busy) }
                    } else { Text("上次配对未完成或仍需清理").font(.caption).foregroundStyle(.secondary) }
                    Button(device.state == .paired ? "移除配对" : "重试清理", role: .destructive) { model.revoke(device.id) }
                }
                // List 的默认按钮响应整行，连接和移除必须分别命中。
                .buttonStyle(.borderless)
                .padding(.vertical, 6)
            }
        }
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
