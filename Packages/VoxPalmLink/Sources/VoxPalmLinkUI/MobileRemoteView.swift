#if os(iOS)
import SwiftUI
import VoxPalmLink
import VoxPalmLinkNetwork

/// 遥控器始终是首页，连接状态只决定哪些操作可用。
@MainActor struct MobileRemoteView: View {
    @ObservedObject var model: ClientPairingModel
    @ObservedObject var voice: MobileVoiceModel
    let reconnecting: Bool
    let connectionNotice: String?
    let choose: () -> Void
    let settings: () -> Void
    @State private var showingVoiceResult = true
    @State private var editing = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private let coral = Color(red: 1, green: 0.47, blue: 0.40)

    private var deviceName: String {
        if model.busy { return "连接中…" }
        if let id = model.connectedID {
            return model.devices.firstIndex(where: { $0.id == id }).map { "Mac \($0 + 1)" } ?? "Mac"
        }
        return reconnecting ? "重新连接" : "连接 Mac"
    }
    private var keysEnabled: Bool {
        model.connectedID != nil && !voice.active && model.trackpadEnabled == true && model.editingFeedback != nil
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height && proxy.size.height < 540
            let width = min(700, proxy.size.width)
            let edge = max(12, min(22, width * 0.038))
            let headerSide = wide ? 44 : min(66, max(48, width * 0.132))
            VStack(spacing: 0) {
                header(side: headerSide)
                    .padding(.bottom, wide ? 10 : min(30, proxy.size.height * 0.036))
                if wide {
                    HStack(spacing: 16) {
                        pad
                        buttons(width: min(282, width * 0.42))
                    }
                } else {
                    pad
                    buttons(width: width - 2 * edge)
                        .padding(.top, min(44, max(18, proxy.size.height * 0.047)))
                }
            }
            .padding(.horizontal, edge)
            .padding(.top, wide ? 2 : 8)
            .padding(.bottom, wide ? 6 : min(26, proxy.size.height * 0.027))
            .frame(maxWidth: 700).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $editing) { editor }
    }

    private func header(side: CGFloat) -> some View {
        HStack(spacing: max(10, side * 0.26)) {
            Button { editing = true } label: {
                Image(systemName: "pencil").font(.system(size: side * 0.44, weight: .medium))
                    .frame(width: side, height: side).background { RemoteGlass(shape: Circle()) }
                    .contentShape(Circle())
            }
            .accessibilityLabel("编辑工具").accessibilityIdentifier("remote.edit")
            Button(action: choose) {
                HStack(spacing: 9) {
                    Image(systemName: "laptopcomputer")
                    Text(deviceName).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.75)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).frame(height: side)
                .background { RemoteGlass(shape: Capsule()) }.contentShape(Capsule())
            }
            .accessibilityLabel(deviceName).accessibilityIdentifier("remote.devices")
            Button(action: settings) {
                Image(systemName: "gearshape").font(.system(size: side * 0.44, weight: .medium))
                    .frame(width: side, height: side).background { RemoteGlass(shape: Circle()) }
                    .contentShape(Circle())
            }
            .accessibilityLabel("设置").accessibilityIdentifier("remote.settings")
        }
        .buttonStyle(.plain).disabled(voice.active)
    }

    private var pad: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        return ZStack {
            RemoteGlass(shape: shape, isPad: true)
            TrackpadDots()
            if model.connectedID == nil {
                hint(model.busy ? "正在连接 Mac…" : "连接 Mac 后即可控制")
                    .accessibilityIdentifier("remote.offline")
            } else if voice.active {
                VStack(spacing: 12) {
                    hint(voice.message)
                    Button { voice.cancel() } label: {
                        Text("取消本次语音").padding(.horizontal, 18).frame(minHeight: 48)
                            .background { RemoteGlass(shape: Capsule()) }
                    }.buttonStyle(.plain)
                }
            } else if model.trackpadEnabled == true {
                TrackpadSurface(send: model.sendTrackpad)
                    .accessibilityIdentifier("remote.pad")
            } else {
                hint(model.trackpadEnabled == nil ? "触控板需要支持此功能的 Mac 版掌声" : "在 Mac 的「手机」设置中为这台手机开启触控板")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if !voice.active, !editing, let message = notice {
                hint(message).padding(.bottom, 12).allowsHitTesting(false)
            }
        }
        .clipShape(shape)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.footnote).multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 8)
    }

    private func buttons(width: CGFloat) -> some View {
        let outer = min(100, max(54, width * 0.212))
        let middle = min(136, max(74, width * 0.282))
        return HStack(spacing: 0) {
            editKey(.backspace, diameter: outer)
            Spacer(minLength: 5)
            voiceKey(diameter: middle)
            Spacer(minLength: 5)
            editKey(.enter, diameter: outer)
        }
        .padding(.horizontal, width * 0.036)
        .frame(width: width)
    }

    private func editKey(_ key: RemoteEditingKey, diameter: CGFloat) -> some View {
        Image(systemName: key.symbol)
            .font(.system(size: diameter * 0.34, weight: .medium))
            .foregroundStyle(.white.opacity(keysEnabled ? 1 : 0.48))
            .frame(width: diameter, height: diameter)
            .background { RemoteGlass(shape: Circle()) }.accessibilityHidden(true)
            .overlay {
                EditingKeyControl(key: key, title: key.title, enabled: keysEnabled) { phase in
                    if phase == .down { showingVoiceResult = false }
                    model.sendEditingKey(key, phase: phase)
                }
            }
    }

    private func voiceKey(diameter: CGFloat) -> some View {
        let online = model.connectedID != nil
        let recording = voice.phase == .recording
        let title = recording ? "松开后转写" : "按住说话"
        return Image(systemName: recording ? "waveform" : "mic.fill")
            .font(.system(size: diameter * 0.38, weight: .medium))
            .foregroundStyle(recording ? coral : .white.opacity(online ? 1 : 0.58))
            .frame(width: diameter, height: diameter)
            .background { RemoteGlass(shape: Circle()) }.accessibilityHidden(true)
            .overlay {
                if voice.microphoneAllowed {
                    HoldToTalkButton(title: title, enabled: online && ![.finishing, .transcribing].contains(voice.phase),
                                     active: voice.active, begin: { showingVoiceResult = true; voice.begin() },
                                     release: voice.release, cancel: { voice.cancel() })
                } else {
                    Button { showingVoiceResult = true; voice.requestPermission() } label: {
                        Circle().fill(Color.clear).contentShape(Circle())
                    }
                    .disabled(!online || voice.requestingPermission).accessibilityLabel(online ? "启用手机麦克风" : title)
                }
            }
    }

    private var notice: String? {
        if model.connectedID == nil { return connectionNotice }
        if !showingVoiceResult, let message = model.editingFeedback?.message { return message }
        if showingVoiceResult && voice.message != MobileVoiceModel.idleMessage { return voice.message }
        if model.trackpadEnabled == true && model.editingFeedback == nil { return "编辑键需要新版 Mac 端。" }
        return nil
    }

    private var editingHint: String {
        if model.connectedID == nil { return "连接 Mac 后即可编辑" }
        if model.editingFeedback == nil { return "编辑键需要新版 Mac 端。" }
        return "请在 Mac 的「手机」设置中开启「触控板与编辑键」"
    }

    private var editor: some View {
        NavigationStack {
            GeometryReader { proxy in
                let size = min(88, max(52, (proxy.size.width - 68) / 3))
                ScrollView {
                    VStack(spacing: 18) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach([RemoteEditingKey.undo, .copy, .paste], id: \.self) { key in
                                VStack(spacing: 8) {
                                    editKey(key, diameter: size)
                                    Text(key.title).font(.caption).accessibilityHidden(true)
                                }
                            }
                        }
                        if !keysEnabled {
                            Text(editingHint)
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if let message = model.editingFeedback?.message {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("编辑工具").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { editing = false } } }
        }
        .preferredColorScheme(.dark)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(245), .large])
    }
}

private extension RemoteEditingKey {
    var title: String {
        switch self {
        case .undo: return "撤销"
        case .copy: return "复制"
        case .paste: return "粘贴"
        case .backspace: return "退格"
        case .enter: return "回车"
        }
    }
    var symbol: String {
        switch self {
        case .undo: return "arrow.uturn.backward"
        case .copy: return "doc.on.doc"
        case .paste: return "clipboard"
        case .backspace: return "delete.left"
        case .enter: return "return"
        }
    }
}
#endif
