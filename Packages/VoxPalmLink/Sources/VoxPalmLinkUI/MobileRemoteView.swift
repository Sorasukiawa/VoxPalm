#if os(iOS)
import SwiftUI
import VoxPalmLink
import VoxPalmLinkNetwork

/// 遥控器始终是首页，连接状态只决定哪些操作可用。
@MainActor struct MobileRemoteView: View {
    @ObservedObject var model: ClientPairingModel
    @ObservedObject var voice: MobileVoiceModel
    let quickPeer: UUID?
    let reconnecting: Bool
    let connectionNotice: String?
    let connect: (UUID) -> Void
    let settings: () -> Void
    let requestMicrophone: () -> Void
    let keepPickerDuringPrompt: Bool
    let scan: () -> Void
    @Binding var showPairingFeedback: Bool
    private var pairingFeedback: String? { showPairingFeedback ? model.message : nil }
    @State private var showingVoiceResult = true
    @State private var editing = false
    @State private var picker = DevicePickerTransition()
    private var choosing: Bool { picker.expanded }
    private var inputBlocked: Bool { picker.blocksInput }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 54
    @Environment(\.dynamicTypeSize) private var typeSize
    private let coral = Color(red: 1, green: 0.47, blue: 0.40)

    private var deviceName: String {
        if choosing { return "选择 Mac" }
        if model.busy { return "连接中…" }
        if let id = model.connectedID {
            return model.devices.firstIndex(where: { $0.id == id }).map { "Mac \($0 + 1)" } ?? "Mac"
        }
        return "连接 Mac"
    }
    private var keysEnabled: Bool {
        !inputBlocked && model.connectedID != nil && !voice.active && model.trackpadEnabled == true && model.editingFeedback != nil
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
                        VStack(spacing: 0) {
                            choicesIfOpen(maxHeight: proxy.size.height * 0.31, edge: edge)
                            pad
                        }
                        buttons(width: min(282, width * 0.42))
                    }
                } else {
                    choicesIfOpen(maxHeight: proxy.size.height * 0.34, edge: edge)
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
        .modifier(PickerProgressObserver(progress: choosing ? 1 : 0) { [id = picker.id] in
            if #unavailable(iOS 17), let id { picker.finish(id) }
        })
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $editing) { editor }
        .onChange(of: model.connectedID) { _ in
            editing = false; showingVoiceResult = true
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background || (phase == .inactive && !keepPickerDuringPrompt) { resetPicker() }
        }
        .onDisappear { if !keepPickerDuringPrompt { resetPicker() } }
    }

    private func setChoosing(_ value: Bool) {
        guard choosing != value, !value || !voice.active else { return }
        let id = UUID()
        let change = { picker.begin(expanded: value, id: id) }
        if reduceMotion {
            change(); picker.finish(id)
        } else if #available(iOS 17, *) {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.91), completionCriteria: .logicallyComplete, change) {
                picker.finish(id)
            }
        } else {
            withAnimation(.easeInOut(duration: 0.25), change)
        }
    }
    private func resetPicker() { picker = DevicePickerTransition() }

    @ViewBuilder private func choicesIfOpen(maxHeight: CGFloat, edge: CGFloat) -> some View {
        if choosing {
            deviceRows(maxHeight: maxHeight, edge: edge)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -8)))
        }
    }

    private func deviceRows(maxHeight: CGFloat, edge: CGFloat) -> some View {
        let rows = model.devices.enumerated().filter { $0.element.state == .paired }
        let height = CGFloat(rows.count + 1) * rowHeight
        let leading = rows.isEmpty ? edge * 1.2 : edge * (typeSize.isAccessibilitySize ? 0.7 : 3.7)
        return ScrollView(.vertical, showsIndicators: height > maxHeight) {
            VStack(spacing: 0) {
                ForEach(rows, id: \.element.id) { index, device in
                    let current = model.connectedID == device.id
                    Button {
                        setChoosing(false)
                        if !current { connect(device.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "laptopcomputer").font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.black).frame(width: 23, height: 23)
                                .background(.white, in: RoundedRectangle(cornerRadius: 5))
                            Text("Mac \(index + 1)").font(.body.weight(.medium))
                            Spacer(minLength: 6)
                            Text(current ? "已连接" : "连接").font(.subheadline)
                                .padding(.horizontal, 13).padding(.vertical, 6)
                                .background(Color(white: 0.16), in: Capsule())
                        }.frame(height: rowHeight).contentShape(Rectangle())
                    }
                    .disabled(model.busy)
                    .accessibilityLabel("Mac \(index + 1)，" + (current ? "已连接" : "连接"))
                    .accessibilityIdentifier("remote.peer.\(index + 1)")
                }
                scanRow(primary: rows.isEmpty)
            }
            .padding(.leading, leading).padding(.trailing, edge * 1.2)
        }
        .frame(height: min(height, maxHeight))
        .scrollDisabled(height <= maxHeight)
        .buttonStyle(RemoteToolbarPress())
        .padding(.bottom, min(18, rowHeight * 0.26))
        .accessibilityAction(.escape) { setChoosing(false) }
    }

    private func scanRow(primary: Bool) -> some View {
        Button(action: scan) {
            Label("扫码配对新 Mac", systemImage: "qrcode.viewfinder")
                .font(primary ? .headline : .subheadline)
                .foregroundStyle(primary ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: primary ? .center : .leading)
                .frame(minHeight: rowHeight - 8)
                .background {
                    if primary { RemoteGlass(shape: Capsule()) }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .disabled(model.busy || voice.active)
        .accessibilityIdentifier("remote.pair")
    }

    private func header(side: CGFloat) -> some View {
        HStack(spacing: max(10, side * 0.26)) {
            Button { editing = true } label: {
                Image(systemName: "pencil").font(.system(size: side * 0.44, weight: .medium))
                    .frame(width: side, height: side).background { RemoteGlass(shape: Circle()) }
                    .contentShape(Circle())
            }
            .accessibilityLabel("编辑工具").accessibilityIdentifier("remote.edit")
            .opacity(choosing ? 0 : 1).allowsHitTesting(!inputBlocked).accessibilityHidden(inputBlocked)
            Button { setChoosing(!choosing) } label: {
                HStack(spacing: 9) {
                    if !choosing { Image(systemName: "laptopcomputer").transition(.opacity) }
                    Text(deviceName).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.75)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(choosing ? 90 : 0))
                }
                .frame(maxWidth: .infinity).frame(height: side)
                .background { RemoteGlass(shape: Capsule()) }.contentShape(Capsule())
            }
            .accessibilityLabel(deviceName).accessibilityValue(choosing ? "已展开" : "已收起")
            .accessibilityIdentifier("remote.devices")
            Button(action: settings) {
                Image(systemName: "gearshape").font(.system(size: side * 0.44, weight: .medium))
                    .frame(width: side, height: side).background { RemoteGlass(shape: Circle()) }
                    .contentShape(Circle())
            }
            .accessibilityLabel("设置").accessibilityIdentifier("remote.settings")
            .opacity(choosing ? 0 : 1).allowsHitTesting(!inputBlocked).accessibilityHidden(inputBlocked)
        }
        .buttonStyle(RemoteToolbarPress()).disabled(voice.active)
    }

    private var pad: some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        return ZStack {
            RemoteGlass(shape: shape, isPad: true)
            TrackpadDots().opacity(choosing ? 0.35 : 1)
            if choosing {
                Button { setChoosing(false) } label: {
                    ZStack {
                        Color.clear
                        if let pairingFeedback { hint(pairingFeedback) }
                    }.contentShape(Rectangle())
                }
                    .buttonStyle(.plain).accessibilityLabel("收起设备列表").accessibilityValue(pairingFeedback ?? "")
            } else if inputBlocked {
                Color.clear.accessibilityHidden(true)
            } else if model.connectedID == nil {
                VStack(spacing: 10) {
                    hint(model.busy ? "正在连接 Mac…" : "连接 Mac 后即可控制")
                        .accessibilityIdentifier("remote.offline")
                    if let quickPeer, !model.busy {
                        Button { connect(quickPeer) } label: {
                            Text(reconnecting ? "重新连接" : "连接已配对的 Mac")
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background { RemoteGlass(shape: Capsule()) }
                        }.buttonStyle(RemoteToolbarPress()).accessibilityIdentifier("remote.reconnect")
                    }
                }
            } else if voice.active {
                VStack(spacing: 12) {
                    hint(voice.message)
                    Button { voice.cancel() } label: {
                        Text("取消本次语音").padding(.horizontal, 18).frame(minHeight: 48)
                            .background { RemoteGlass(shape: Capsule()) }
                    }.buttonStyle(.plain)
                }
            } else if model.trackpadEnabled == true {
                TrackpadSurface { input in
                    guard !inputBlocked, !voice.active else { return }
                    model.sendTrackpad(input)
                }
                    .id(model.connectedID).transition(.identity)
                    .accessibilityIdentifier("remote.pad")
            } else {
                hint(model.trackpadEnabled == nil ? "触控板需要支持此功能的 Mac 版掌声" : "在 Mac 的「手机」设置中为这台手机开启触控板")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if !choosing, !voice.active, !editing, let message = notice {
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
        .id(model.connectedID)
        .opacity(choosing ? 0.48 : 1)
        .allowsHitTesting(!inputBlocked)
    }

    private func editKey(_ key: RemoteEditingKey, diameter: CGFloat) -> some View {
        Image(systemName: key.symbol)
            .font(.system(size: diameter * 0.34, weight: .medium))
            .foregroundStyle(.white.opacity(choosing || keysEnabled ? 1 : 0.48))
            .frame(width: diameter, height: diameter)
            .background { RemoteGlass(shape: Circle()) }.accessibilityHidden(true)
            .overlay {
                if !inputBlocked {
                    EditingKeyControl(key: key, title: key.title, enabled: keysEnabled) { phase in
                        if phase == .down {
                            guard keysEnabled else { return }
                            showPairingFeedback = false; showingVoiceResult = false
                        }
                        model.sendEditingKey(key, phase: phase == .up && !keysEnabled ? .cancel : phase)
                    }
                }
            }
    }

    private func voiceKey(diameter: CGFloat) -> some View {
        let online = model.connectedID != nil && !inputBlocked
        let recording = voice.phase == .recording
        let title = recording ? "松开后转写" : "按住说话"
        return Image(systemName: recording ? "waveform" : "mic.fill")
            .font(.system(size: diameter * 0.38, weight: .medium))
            .foregroundStyle(recording ? coral : .white.opacity(choosing || online ? 1 : 0.58))
            .frame(width: diameter, height: diameter)
            .background { RemoteGlass(shape: Circle()) }.accessibilityHidden(true)
            .overlay {
                if inputBlocked {
                    Color.clear.accessibilityHidden(true)
                } else if voice.microphoneAllowed {
                    HoldToTalkButton(title: title, enabled: online && ![.finishing, .transcribing].contains(voice.phase),
                                     active: voice.active, begin: {
                                         guard !inputBlocked else { return }
                                         showPairingFeedback = false; showingVoiceResult = true; voice.begin()
                                     },
                                     release: voice.release, cancel: { voice.cancel() })
                } else {
                    Button { showPairingFeedback = false; showingVoiceResult = true; requestMicrophone() } label: {
                        Circle().fill(Color.clear).contentShape(Circle())
                    }
                    .disabled(!online || voice.requestingPermission).accessibilityLabel(online ? "启用手机麦克风" : title)
                }
            }
    }

    private var notice: String? {
        if let pairingFeedback { return pairingFeedback }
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
