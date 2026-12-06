import Foundation

/// 按 UTF-8 字节上限截断，避免多字节字符触发 `.prefix(maxBytes)` 后仍然超限。
enum PairingCodeInput {
    static func truncateUTF8(_ value: String, maxBytes: Int = 2048) -> String {
        guard value.utf8.count > maxBytes else { return value }
        var bytes = 0
        var end = value.startIndex
        for index in value.indices {
            let count = value[index].utf8.count
            guard bytes + count <= maxBytes else { break }
            bytes += count
            end = value.index(after: index)
        }
        return String(value[..<end])
    }
}

#if os(iOS)
import AVFoundation
import SwiftUI
import VoxPalmLinkNetwork

@MainActor struct MobileSettingsView: View {
    @ObservedObject var model: ClientPairingModel
    @ObservedObject var voice: MobileVoiceModel
    let status: String?
    let statusPeer: UUID?
    let scan: () -> Void
    let pair: (String) -> Void
    let connect: (UUID) -> Void
    let disconnect: () -> Void
    let requestMicrophone: () -> Void
    let remove: (UUID) -> Void
    let done: () -> Void

    private enum Page: Hashable { case device(UUID), trackpad, help }
    @State private var path: [Page] = []
    @State private var enteringCode = false
    @State private var removalFailed = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    deviceRows
                    pairingRows
                    feedbackRows(id: "settings.status")
                }
                Section {
                    NavigationLink(value: Page.trackpad) { Label("触控板", systemImage: "rectangle.and.hand.point.up.left") }
                    microphoneRow
                    NavigationLink(value: Page.help) { Label("连接帮助", systemImage: "questionmark.circle") }
                }
            }
            .scrollContentBackground(.hidden).background(Color.black)
            .navigationTitle("设置")
            .navigationDestination(for: Page.self) { page in
                switch page {
                case let .device(id): deviceDetails(id)
                case .trackpad: TrackpadPreferencesView()
                case .help: help
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成", action: done) } }
        }
        .preferredColorScheme(.dark)
        .tint(.white)
        .onChange(of: path) { _ in removalFailed = false }
        .onChange(of: model.devices) { devices in
            if case let .device(id) = path.last, !devices.contains(where: { $0.id == id }) { path.removeLast() }
        }
        .sheet(isPresented: $enteringCode) {
            ManualPairingCodeView(switchingFromMac: model.connectedID != nil) { value in
                enteringCode = false
                if let value { pair(value) }
            }
        }
    }

    private var deviceRows: some View {
        let rows = Array(model.devices.enumerated())
        let ordered = rows.filter { $0.element.id == model.connectedID } + rows.filter { $0.element.id != model.connectedID }
        return ForEach(ordered, id: \.element.id) { index, device in
            let selected = device.id == model.connectedID
            NavigationLink(value: Page.device(device.id)) {
                HStack(spacing: 12) {
                    Label {
                        Text("Mac \(index + 1)").fontWeight(selected ? .semibold : .regular)
                    } icon: {
                        Image(systemName: "laptopcomputer")
                    }
                    Spacer()
                    if selected {
                        Text("已连接").foregroundStyle(.green).font(.subheadline)
                    } else {
                        Text(device.state == .paired ? "未连接" : "待清理").font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, selected ? 5 : 1)
            }
            .accessibilityLabel("Mac \(index + 1)，" + (selected ? "已连接" : (device.state == .paired ? "未连接" : "待清理")))
            .accessibilityIdentifier("settings.device.\(index + 1)")
        }
    }

    private var pairingRows: some View {
        Group {
            Button(action: scan) {
                Label {
                    Text("扫码配对新 Mac").fontWeight(model.devices.isEmpty ? .semibold : .regular)
                } icon: {
                    Image(systemName: "qrcode.viewfinder")
                        .foregroundStyle(model.devices.isEmpty ? Color(red: 1, green: 0.47, blue: 0.40) : .primary)
                }
            }.accessibilityIdentifier("settings.scan")
            Button { enteringCode = true } label: {
                Label("使用配对码", systemImage: "character.cursor.ibeam").foregroundStyle(.secondary)
            }
        }.disabled(model.busy || voice.active)
    }

    @ViewBuilder private func feedbackRows(id: String) -> some View {
        if let status {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if model.busy { ProgressView().controlSize(.small) }
                Text(status).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier(id)
            }
        }
        if model.busy { Button("取消连接或配对", action: disconnect) }
    }

    private var microphoneDenied: Bool {
        if #available(iOS 17, *) { return AVAudioApplication.shared.recordPermission == .denied }
        return AVAudioSession.sharedInstance().recordPermission == .denied
    }
    @ViewBuilder private var microphoneRow: some View {
        if voice.microphoneAllowed {
            LabeledContent { Text("已允许") } label: { Label("手机麦克风", systemImage: "mic") }
        } else {
            Button {
                if microphoneDenied, let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                else { requestMicrophone() }
            } label: {
                HStack {
                    Label("手机麦克风", systemImage: "mic")
                    Spacer()
                    Text(microphoneDenied ? "已关闭 · 去设置" : "未授权 · 启用").font(.subheadline).foregroundStyle(.secondary)
                }
            }.disabled(voice.requestingPermission || voice.active)
        }
    }

    @ViewBuilder private func deviceDetails(_ id: UUID) -> some View {
        if let index = model.devices.firstIndex(where: { $0.id == id }) {
            let device = model.devices[index], current = model.connectedID == id
            List {
                Section("连接") {
                    LabeledContent("状态", value: current ? "已连接" : (device.state == .paired ? "未连接" : "待清理"))
                    if current {
                        Button(action: model.sendTest) {
                            Label("测试连接", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        .disabled(voice.active || model.connectionTest.waiting)
                        if let message = model.connectionTest.message {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                                .accessibilityIdentifier("settings.test.result")
                        }
                        Button("断开连接", action: disconnect)
                    } else if device.state == .paired {
                        Button("连接") { connect(id) }.disabled(model.busy)
                    } else { Text("上次配对未完成或移除未完成，可以重新清理。").font(.footnote).foregroundStyle(.secondary) }
                }
                if statusPeer == id && (model.busy || status != nil) {
                    Section { feedbackRows(id: "settings.detail.status") }
                }
                Section {
                    Button(device.state == .paired ? "移除配对" : "重试清理", role: .destructive) {
                        remove(id)
                        removalFailed = model.devices.contains { $0.id == id }
                    }.disabled(model.busy || voice.active)
                    if removalFailed { Text(model.message).font(.footnote).foregroundStyle(.secondary) }
                } footer: { Text("移除后，再次使用这台 Mac 需要重新配对。") }
            }
            .scrollContentBackground(.hidden).background(Color.black)
            .navigationTitle("Mac \(index + 1)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成", action: done) } }
        }
    }

    private var help: some View {
        List {
            Section("找不到 Mac") {
                Text("确认两端在同一局域网，例如连接同一 Wi-Fi。")
                Text("访客 Wi-Fi 可能隔离设备。若使用 VPN，请检查是否允许访问局域网。")
                Text("在 Mac 的掌声「设置 → 手机」中开启「允许手机连接和语音输入」。两端的系统设置也要允许掌声访问本地网络。")
            }
            Section("需要重新配对") {
                Text("在 Mac 上生成新的配对二维码。在手机上扫码，或选择「使用配对码」粘贴完整长码。配对码五分钟内有效。")
            }
            Section("连上后无法输入") {
                Text("触控与编辑键需要在 Mac 的「手机」设置中为当前手机开启，并允许掌声使用辅助功能。")
                Text("按住说话需要手机麦克风权限，并在 Mac 选择内置转写。移出说话键或退到后台会取消录音。")
            }
        }.scrollContentBackground(.hidden).background(Color.black)
            .navigationTitle("连接帮助").navigationBarTitleDisplayMode(.inline)
    }
}

private struct TrackpadPreferencesView: View {
    @AppStorage(TrackpadPreferences.pointerKey) private var pointer = TrackpadSpeed.standard
    @AppStorage(TrackpadPreferences.scrollKey) private var scroll = TrackpadSpeed.standard
    @AppStorage(TrackpadPreferences.reverseKey) private var reverse = false

    var body: some View {
        Form {
            Section {
                speedPicker("指针速度", selection: $pointer)
                speedPicker("滚动速度", selection: $scroll)
                Toggle("反转滚动方向", isOn: $reverse)
                    .tint(.green)
            } footer: { Text("仅影响这台手机或平板。新的手势使用新的设置。") }
        }
        .scrollContentBackground(.hidden).background(Color.black)
        .navigationTitle("触控板").navigationBarTitleDisplayMode(.inline)
    }

    private func speedPicker(_ title: String, selection: Binding<TrackpadSpeed>) -> some View {
        Picker(title, selection: selection) {
            ForEach(TrackpadSpeed.allCases, id: \.self) { speed in Text(speed.title).tag(speed) }
        }
    }
}

private struct ManualPairingCodeView: View {
    let switchingFromMac: Bool
    let finish: (String?) -> Void
    @State private var code = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $code).frame(minHeight: 150).font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                        .onChange(of: code) { value in
                            let clamped = PairingCodeInput.truncateUTF8(value, maxBytes: 2048)
                            if clamped != value { code = clamped }
                        }
                } header: { Text("粘贴 Mac 显示的完整长码") } footer: {
                    Text(switchingFromMac ? "有效配对码会结束当前连接并开始新配对。" : "配对码五分钟内有效，请勿分享。")
                }
                Button("开始配对") { let submitted = code; code = ""; finish(submitted) }
                    .disabled(code.isEmpty || code.utf8.count > 2048)
            }
            .scrollContentBackground(.hidden).background(Color.black)
            .navigationTitle("使用配对码").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { code = ""; finish(nil) } } }
        }
    }
}
#endif
