#if os(iOS)
import SwiftUI
import VoxPalmLink
import VoxPalmLinkNetwork

/// 已连接时的手持遥控器。配对管理由外层呈现，语音模型在切换页面时保持同一份。
@MainActor struct MobileRemoteView: View {
    @ObservedObject var model: ClientPairingModel
    @ObservedObject var voice: MobileVoiceModel
    let deviceID: UUID
    let manage: () -> Void
    @State private var showingVoiceResult = true
    @Environment(\.dynamicTypeSize) private var typeSize
    private let face = Color(white: 0.115)
    private let keyFace = Color(white: 0.18)
    private let coral = Color(red: 1, green: 0.47, blue: 0.40)

    private var deviceName: String {
        model.devices.firstIndex(where: { $0.id == deviceID }).map { "Mac \($0 + 1)" } ?? "Mac"
    }
    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height && proxy.size.height < 530
            VStack(spacing: wide ? 10 : 20) {
                deviceButton
                if wide {
                    HStack(spacing: 20) {
                        pad
                        ScrollView { controls }.frame(maxWidth: 350)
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
            .padding(.horizontal, wide ? 16 : 20)
            .padding(.top, wide ? 2 : 8).padding(.bottom, wide ? 6 : 12)
            .frame(maxWidth: 740).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var deviceButton: some View {
        Button(action: manage) {
            HStack(spacing: 9) {
                Image(systemName: "laptopcomputer")
                Text(deviceName).fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).frame(minHeight: 44)
            .background(face, in: Capsule())
        }
        .buttonStyle(.plain).disabled(voice.active)
        .accessibilityLabel("连接管理，\(deviceName)").accessibilityIdentifier("remote.devices")
    }

    private var pad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous).fill(face)
            if model.trackpadEnabled == true && !voice.active {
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
        VStack(spacing: 18) {
            if voice.microphoneAllowed {
                HoldToTalkButton(title: voice.phase == .recording ? "松开后转写" : "按住说话",
                                 enabled: ![.finishing, .transcribing].contains(voice.phase), active: voice.active,
                                 begin: { showingVoiceResult = true; voice.begin() }, release: voice.release, cancel: { voice.cancel() })
                    .frame(height: typeSize.isAccessibilitySize ? 88 : 66)
            } else {
                Button { showingVoiceResult = true; voice.requestPermission() } label: {
                    Label("启用手机麦克风", systemImage: "mic.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 66)
                        .background(keyFace, in: Capsule())
                }
                .buttonStyle(.plain).disabled(voice.requestingPermission)
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(RemoteEditingKey.allCases, id: \.self) { key in
                    VStack(spacing: 7) {
                        Image(systemName: key.symbol)
                            .font(.system(size: 20, weight: .medium))
                            .frame(width: 47, height: 47).background(keyFace, in: Circle())
                        Text(key.title).font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                    .overlay {
                        EditingKeyControl(key: key, title: key.title,
                                          enabled: !voice.active && model.trackpadEnabled == true && model.editingFeedback != nil) { phase in
                            if phase == .down { showingVoiceResult = false }
                            model.sendEditingKey(key, phase: phase)
                        }
                    }
                }
            }
            .opacity(voice.active || model.trackpadEnabled != true || model.editingFeedback == nil ? 0.42 : 1)
            if voice.active {
                Button("取消本次语音") { voice.cancel() }
                    .foregroundStyle(coral).frame(minHeight: 44)
            } else {
                Text(footer).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }
    private var footer: String {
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
