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
    @Environment(\.dynamicTypeSize) private var typeSize
    private let face = Color(white: 0.115)
    private let keyFace = Color(white: 0.18)
    private let coral = Color(red: 1, green: 0.47, blue: 0.40)

    private var deviceName: String {
        if model.busy { return "连接中…" }
        if let id = model.connectedID {
            return model.devices.firstIndex(where: { $0.id == id }).map { "Mac \($0 + 1)" } ?? "Mac"
        }
        return reconnecting ? "重新连接" : "连接 Mac"
    }
    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height && proxy.size.height < 530
            VStack(spacing: wide ? 10 : 20) {
                header
                if wide {
                    HStack(spacing: 20) {
                        pad
                        ScrollView { controls }.frame(maxWidth: 320)
                    }
                } else if typeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        pad.frame(height: max(120, proxy.size.height * 0.30))
                        ScrollView { controls }
                    }
                } else {
                    pad
                    controls
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, wide ? 2 : 8).padding(.bottom, wide ? 6 : 12)
            .frame(maxWidth: 740).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        ZStack(alignment: .trailing) {
            Button(action: choose) {
                HStack(spacing: 10) {
                    Image(systemName: "laptopcomputer")
                    Text(deviceName).fontWeight(.semibold)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.padding(.horizontal, 12).frame(maxWidth: 240, minHeight: 48)
                    .background(face, in: Capsule()).overlay { Capsule().strokeBorder(.white.opacity(0.09)) }
            }
            .buttonStyle(.plain).disabled(voice.active)
            .frame(maxWidth: .infinity).padding(.horizontal, 54)
            .accessibilityLabel(deviceName).accessibilityIdentifier("remote.devices")
            Button(action: settings) {
                Image(systemName: "gearshape.fill").font(.system(size: 20))
                    .frame(width: 48, height: 48).background(keyFace, in: Circle())
                    .overlay { Circle().strokeBorder(.white.opacity(0.10)) }
            }
            .buttonStyle(.plain).disabled(voice.active)
            .accessibilityLabel("设置").accessibilityIdentifier("remote.settings")
        }
    }

    private var pad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous).fill(face)
            if model.connectedID == nil {
                Text(model.busy ? "正在连接 Mac…" : "连接 Mac 后即可控制")
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("remote.offline")
            } else if model.trackpadEnabled == true && !voice.active {
                Image(systemName: "circle.grid.3x3.fill")
                    .font(.system(size: 24)).foregroundStyle(.white.opacity(0.14))
                    .accessibilityHidden(true)
                TrackpadSurface(send: model.sendTrackpad)
                    .accessibilityIdentifier("remote.pad")
            } else {
                VStack(spacing: 10) {
                    Image(systemName: voice.active ? "waveform" : "hand.point.up.left")
                        .font(.title2).foregroundStyle(voice.active ? coral : .secondary)
                    Text(padHint).font(.callout).multilineTextAlignment(.center)
                }.foregroundStyle(.secondary).padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
    private var padHint: String {
        if voice.active { return voice.message }
        if model.trackpadEnabled == nil { return "触控板需要支持此功能的 Mac 版掌声" }
        return "在 Mac 的「手机」设置中为这台手机开启触控板"
    }

    @ViewBuilder private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                ForEach([RemoteEditingKey.undo, .copy, .paste], id: \.self) { key in
                    editingButton(key, diameter: 44)
                }
            }
            HStack(alignment: .center, spacing: 12) {
                editingButton(.backspace, diameter: 62)
                voiceButton
                editingButton(.enter, diameter: 62)
            }.frame(maxWidth: 420)
            if voice.active {
                Button("取消本次语音") { voice.cancel() }.foregroundStyle(coral).frame(minHeight: 44)
            } else if !footer.isEmpty {
                Text(footer).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(minHeight: 44)
            }
        }
    }

    private func editingButton(_ key: RemoteEditingKey, diameter: CGFloat) -> some View {
        let enabled = model.connectedID != nil && !voice.active && model.trackpadEnabled == true && model.editingFeedback != nil
        return VStack(spacing: 5) {
            Image(systemName: key.symbol).font(.system(size: diameter > 44 ? 23 : 17, weight: .medium))
                .frame(width: diameter, height: diameter).background(keyFace, in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.10)) }
            Text(key.title).font(.caption2)
        }
        .frame(minWidth: 48)
        .opacity(enabled ? 1 : 0.55).accessibilityHidden(true)
        .overlay {
            EditingKeyControl(key: key, title: key.title, enabled: enabled) { phase in
                if phase == .down { showingVoiceResult = false }
                model.sendEditingKey(key, phase: phase)
            }
        }
    }

    private var voiceButton: some View {
        let online = model.connectedID != nil
        let title = voice.phase == .recording ? "松开后转写" : "按住说话"
        return VStack(spacing: 5) {
            ZStack {
                Circle().fill(keyFace)
                Circle().strokeBorder(.white.opacity(0.16))
                Image(systemName: voice.phase == .recording ? "waveform" : "mic.fill")
                    .font(.system(size: 34, weight: .medium)).foregroundStyle(coral)
            }
            .frame(width: 88, height: 88)
            .accessibilityHidden(true)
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
            Text(online && !voice.microphoneAllowed ? "启用麦克风" : title).font(.caption)
                .accessibilityHidden(true)
        }.frame(minWidth: 100).opacity(online ? 1 : 0.7)
    }
    private var footer: String {
        if model.connectedID == nil { return connectionNotice ?? "" }
        if !showingVoiceResult, let message = model.editingFeedback?.message { return message }
        if showingVoiceResult && voice.message != MobileVoiceModel.idleMessage { return voice.message }
        if model.trackpadEnabled == true && model.editingFeedback == nil { return "编辑键需要新版 Mac 端。" }
        return "单指移动　·　轻点点击　·　双指滚动"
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
