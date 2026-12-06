import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import VoxPalmLinkNetwork

@MainActor final class PhoneLinkStore: ObservableObject {
    let host: HostPairingModel?
    let problem: String?
    let preview: Bool
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    init(preview: Bool) {
        self.preview = preview
        if preview { host = nil; problem = nil; return }
        do {
            let url = AppConfig.fileURL.deletingLastPathComponent().appendingPathComponent("phone-devices.json")
            host = HostPairingModel(store: try LinkDeviceStore(url: url, credentials: MacLoginCredentialStore()))
            problem = nil
            for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
                let center = NSWorkspace.shared.notificationCenter
                let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak host] _ in
                    MainActor.assumeIsolated { host?.setEnabled(false) }
                }
                observers.append((center, token))
            }
        } catch { host = nil; problem = "手机设备记录无法读取，原文件未改动。请先备份记录并排查文件访问权限。" }
    }
    deinit { for (center, token) in observers { center.removeObserver(token) } }
}

struct PhonePairingPane: View {
    @ObservedObject var store: PhoneLinkStore
    var body: some View {
        PaneScaffold(title: "手机", subtitle: "让同一网络里的手机与这台 Mac 安全连接。") {
            if let host = store.host { PhonePairingContent(model: host) }
            else if let problem = store.problem { Text(problem).foregroundStyle(.orange) }
            else {
                GroupBox {
                    VStack(alignment: .leading, spacing: 16) {
                        Label("连接你的手机", systemImage: "iphone.and.arrow.forward").font(.headline)
                        Text("在手机上打开掌声，扫描这里生成的二维码。也可以使用一次性长配对码。")
                        Toggle("允许手机连接和语音输入", isOn: .constant(false)).disabled(true)
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                }
                Hint("界面预览不会生成真实配对码或开启连接。")
            }
        }
    }
}

private struct PhonePairingContent: View {
    @ObservedObject var model: HostPairingModel
    @State private var showCode = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("允许手机连接和语音输入", isOn: Binding(get: { model.enabled }, set: { model.setEnabled($0) }))
                    Text(model.message).font(.callout).foregroundStyle(.secondary)
                    if model.code == nil {
                        Button("配对新手机", systemImage: "qrcode") { showCode = false; model.beginPairing() }
                            .disabled(!model.enabled)
                    }
                    if let code = model.code {
                        HStack(alignment: .top, spacing: 20) {
                            PairingQRCode(code: code)
                            VStack(alignment: .leading, spacing: 12) {
                                Text("用手机里的掌声扫码").font(.headline)
                                Text("二维码只用于本次配对，请勿分享。")
                                if let expires = model.expiresAt {
                                    HStack { Text("有效期剩余"); Text(expires, style: .timer).monospacedDigit() }
                                }
                                Button(showCode ? "收起长码" : "改用一次性长码") { showCode.toggle() }
                                Button("取消配对") { model.cancelPairing(); showCode = false }
                            }.font(.callout)
                        }
                        if showCode {
                            Text(code).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                                .lineLimit(8).privacySensitive()
                            Text("选择并复制这段长码，到手机粘贴；五分钟后自动失效。").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox("已配对与待清理的设备") {
                VStack(alignment: .leading, spacing: 12) {
                    if model.devices.isEmpty { Text("还没有配对的手机。").foregroundStyle(.secondary) }
                    ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                        HStack {
                            Image(systemName: "iphone")
                            VStack(alignment: .leading) {
                                Text("手机 \(index + 1)")
                                Text(device.state == .paired ? (model.states[device.id] ?? "未连接") : "配对未完成或撤销待重试")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.trackpadClients.contains(device.id) {
                                Toggle("触控板与编辑键", isOn: Binding(
                                    get: { model.trackpadPeer == device.id },
                                    set: { model.setTrackpad($0, for: device.id) }
                                )).toggleStyle(.switch)
                            }
                            Button(device.state == .paired ? "撤销配对" : "重试清理", role: .destructive) { model.revoke(device.id) }
                        }
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("收到连接测试：\(model.testCount) 次").font(.callout).monospacedDigit()
            Hint("手机按住说话会使用手机麦克风，送到这台 Mac 内置转写并按输入目标检查贴字，不自动按回车。要移动鼠标或使用撤销、复制、粘贴、退格和回车，请为该手机打开「触控板与编辑键」，并允许掌声使用辅助功能。断开后需重新开启。每次打开掌声，手机连接默认关闭。")
        }
        .onDisappear { model.cancelPairing() }
        .background(WindowCloseObserver { model.cancelPairing() })
    }
}

/// 仅监听宿主设置窗口自身的关闭事件，避免菜单栏面板或提示气泡关闭时误取消正在展示的配对码。
struct WindowCloseObserver: NSViewRepresentable {
    let onClose: @MainActor () -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onClose = onClose
        return view
    }
    func updateNSView(_ view: ObserverView, context: Context) { view.onClose = onClose }
    static func dismantleNSView(_ view: ObserverView, coordinator: ()) { view.stop() }

    final class ObserverView: NSView {
        var onClose: (@MainActor () -> Void)?
        private var token: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onClose?() }
            }
        }
        func stop() {
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
        }
        deinit {
            if let token { NotificationCenter.default.removeObserver(token) }
        }
    }
}

private struct PairingQRCode: View {
    let code: String
    private var image: CGImage? { PairingCodeImage.make(code) }
    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit() }
            else { Text("二维码暂时不可用，请使用长码。") }
        }
        .frame(width: 232, height: 232).padding(16).background(.white).clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("一次性配对二维码").privacySensitive()
    }
}

enum PairingCodeImage {
    static func make(_ code: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8); filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 5, y: 5))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }
}
