import CoreGraphics
import Foundation
import Testing
import VoxPalmLink
@testable import VoxPalmLinkUI

@MainActor private final class Microphone: MobileAudioSource {
    var permissionGranted = true
    var starts = 0, cancels = 0
    var permissions: ((Bool) -> Void)?
    var pcm: ((Data) -> Void)?
    var failure: (() -> Void)?
    var finished: ((Bool) -> Void)?
    func requestPermission(_ completion: @escaping (Bool) -> Void) { permissions = completion }
    func start(onPCM: @escaping (Data) -> Void, onFailure: @escaping () -> Void) throws {
        starts += 1; pcm = onPCM; failure = onFailure
    }
    func finish(_ completion: @escaping (Bool) -> Void) { finished = completion }
    func cancel() { cancels += 1 }
}

@MainActor private final class Fixture {
    let mic = Microphone()
    var messages: [LinkMessage] = []
    var disconnects = 0
    var model: MobileVoiceModel!
    init() {
        model = MobileVoiceModel(microphone: mic, connection: .init(ready: { true }, send: { [weak self] in self?.messages.append($0) },
            disconnect: { [weak self] in self?.disconnects += 1 }))
    }
    func start() throws -> UUID {
        model.begin()
        guard case let .audioStart(id, _) = messages.last else { throw TestError.missingStart }
        return id
    }
    enum TestError: Error { case missingStart }
}

@Test @MainActor func 未获Mac接受不开麦且提前松开丢弃迟到接受() throws {
    let f = Fixture(), id = try f.start()
    #expect(f.mic.starts == 0)
    f.model.release()
    f.model.receive(VoiceFeedback(id: id, state: .accepted))
    #expect(f.mic.starts == 0 && f.model.phase == .idle)
    #expect(f.messages.last == .audioCancel(id: id))
}

@Test @MainActor func 录音尾块送完后才发结束且完成反馈不再发取消() throws {
    let f = Fixture(), id = try f.start()
    f.model.receive(VoiceFeedback(id: id, state: .accepted))
    f.mic.pcm?(Data(repeating: 1, count: 1280)); f.model.release()
    #expect(f.model.phase == .finishing)
    f.mic.pcm?(Data(repeating: 2, count: 320))
    #expect(f.messages.count == 3)
    f.mic.finished?(true)
    #expect(f.messages.last == .audioEnd(id: id, chunkCount: 2))
    #expect(f.model.phase == .transcribing)
    let count = f.messages.count
    f.model.receive(VoiceFeedback(id: id, state: .finished))
    #expect(f.model.phase == .idle && f.messages.count == count)
    #expect(f.model.message == "文字已输入到 Mac。")
}

@Test @MainActor func 取消和新一轮隔离旧PCM与收尾回调() throws {
    let f = Fixture(), first = try f.start()
    f.model.receive(VoiceFeedback(id: first, state: .accepted))
    let oldPCM = f.mic.pcm; f.model.release(); let oldFinish = f.mic.finished
    f.model.cancel()
    let second = try f.start(); f.model.receive(VoiceFeedback(id: second, state: .accepted))
    let count = f.messages.count
    oldPCM?(Data(repeating: 3, count: 1280)); oldFinish?(true)
    f.model.receive(VoiceFeedback(id: first, state: .failed))
    #expect(f.messages.count == count && f.model.phase == .recording)
    f.model.cancel(disconnected: true)
    #expect(f.messages.count == count && f.model.phase == .idle)
}

@Test @MainActor func 转写期间取消断开连接而不发送非法音频取消包() throws {
    let f = Fixture(), id = try f.start()
    f.model.receive(VoiceFeedback(id: id, state: .accepted))
    f.mic.pcm?(Data(repeating: 1, count: 1280)); f.model.release(); f.mic.finished?(true)
    let count = f.messages.count
    f.model.cancel()
    #expect(f.disconnects == 1 && f.messages.count == count && f.model.phase == .idle)
}

@Test @MainActor func 麦克风授权晚到不自动开麦且异常块取消() throws {
    let f = Fixture(); f.mic.permissionGranted = false; f.model.refreshPermission()
    var replies = 0
    f.model.requestPermission { replies += 1 }; f.model.begin()
    #expect(f.messages.isEmpty && f.mic.starts == 0)
    f.mic.permissionGranted = true; f.mic.permissions?(true)
    #expect(replies == 1 && !f.model.requestingPermission)
    #expect(f.messages.isEmpty && f.mic.starts == 0)
    let id = try f.start(); f.model.receive(VoiceFeedback(id: id, state: .accepted))
    f.mic.pcm?(Data(count: 1282))
    #expect(f.model.phase == .idle && f.messages.last == .audioCancel(id: id))
}

private final class Counter: @unchecked Sendable { var value = 0 }
@Test func PCM交付积压有界且只排一个通知() {
    let calls = Counter(), queue = PCMDeliveryQueue(maximumBytes: 8) { calls.value += 1 }
    queue.append(Data(count: 4)); queue.append(Data(count: 4)); queue.append(Data(count: 2))
    #expect(calls.value == 1)
    let batch = queue.drain()
    #expect(batch.failed && batch.buffers.isEmpty)
    queue.close(); queue.append(Data(count: 4))
    #expect(queue.drain().buffers.isEmpty && calls.value == 1)
}

private final class GateProbe: @unchecked Sendable {
    let lock = NSLock()
    private var values: [String] = []
    func append(_ value: String) { lock.lock(); values.append(value); lock.unlock() }
    var snapshot: [String] { lock.lock(); defer { lock.unlock() }; return values }
}

@Test(.timeLimit(.minutes(1))) func 松手先等正在入队完成再停止且旧回调不再入队() async throws {
    let gate = AudioEnqueueGate(), probe = GateProbe(), release = DispatchSemaphore(value: 0)
    defer { release.signal() }
    let callback = Task.detached {
        gate.enqueue {
            probe.append("入队开始")
            let unblocked = release.wait(timeout: .now() + 20) == .success
            probe.append("入队完成"); return unblocked
        }
    }
    while !probe.snapshot.contains("入队开始") { try await Task.sleep(for: .milliseconds(5)) }
    let stopping = Task.detached {
        probe.append("请求停止")
        gate.close()
        probe.append("调用Stop")
    }
    while !probe.snapshot.contains("请求停止") { try await Task.sleep(for: .milliseconds(5)) }
    release.signal()
    #expect(await callback.value == true); await stopping.value
    #expect(probe.snapshot == ["入队开始", "请求停止", "入队完成", "调用Stop"])
    var lateEnqueued = false
    #expect(gate.enqueue { lateEnqueued = true; return true } == nil)
    #expect(!lateEnqueued)
}

@Test @MainActor func 新连接清除上台Mac的结果并保留麦克风提示() throws {
    let f = Fixture(), id = try f.start()
    f.model.receive(VoiceFeedback(id: id, state: .busy))
    #expect(f.model.message.contains("另一轮"))
    f.model.connected()
    #expect(f.model.message == MobileVoiceModel.idleMessage)
    f.mic.permissionGranted = false
    f.model.connected()
    #expect(!f.model.microphoneAllowed && f.model.message.contains("系统设置"))
}

@Test func 圆形说话键只接受可见圆内的触点() {
    let bounds = CGRect(x: 0, y: 0, width: 88, height: 88)
    #expect(RoundKeyBounds.contains(CGPoint(x: 44, y: 44), in: bounds))
    #expect(RoundKeyBounds.contains(CGPoint(x: 88, y: 44), in: bounds))
    #expect(!RoundKeyBounds.contains(CGPoint(x: 82, y: 82), in: bounds))
    #expect(!RoundKeyBounds.contains(CGPoint(x: 5, y: 5), in: bounds))
    #expect(!RoundKeyBounds.contains(.zero, in: .zero))
}

@Test func 圆键滑出或失效后不会在松手时触发编辑() {
    var press = RoundKeyPress()
    let phases: [ButtonPhase] = [.down, .down, .cancel, .up, .cancel, .down, .up, .up]
    let accepted = phases.map { press.accepts($0) }
    #expect(accepted == [true, false, true, false, false, true, true, false])
}

@Test func 辅助功能单次激活编辑键而分两次激活说话键() {
    var press = RoundKeyPress()
    #expect(press.accessibilityPhases(hold: false) == [.down, .up])
    #expect(press.accessibilityPhases(hold: true) == [.down])
    let down = press.accepts(.down)
    #expect(down)
    #expect(press.accessibilityPhases(hold: false).isEmpty)
    #expect(press.accessibilityPhases(hold: true) == [.up])
    let up = press.accepts(.up)
    #expect(up)
}

@Test func 手动配对码按UTF8字节安全截断多字节文本() {
    let ascii = String(repeating: "A", count: 2100)
    let clampedASCII = PairingCodeInput.truncateUTF8(ascii, maxBytes: 2048)
    #expect(clampedASCII.utf8.count == 2048 && clampedASCII.count == 2048)

    let chinese = String(repeating: "测", count: 800) // 2400 UTF-8 字节
    let clampedChinese = PairingCodeInput.truncateUTF8(chinese, maxBytes: 2048)
    #expect(clampedChinese.utf8.count == 2046 && clampedChinese.count == 682)

    let fourByte = String(repeating: "𝄞", count: 520) // 每个 4 字节，共 2080 字节
    let clampedFourByte = PairingCodeInput.truncateUTF8(fourByte, maxBytes: 2048)
    #expect(clampedFourByte.utf8.count == 2048 && clampedFourByte.count == 512)

    #expect(PairingCodeInput.truncateUTF8("VOXPALM1:abc", maxBytes: 2048) == "VOXPALM1:abc")
}

@Test @MainActor func 授权回调早于或晚于失活都保留宽限且持续失活仍断开() {
    let f = Fixture()
    f.mic.permissionGranted = false
    f.model.refreshPermission()
    var policy = PermissionGracePolicy()
    let t0 = ContinuousClock.now

    // 场景 1：授权回调晚于 .inactive（弹窗期间进入 .inactive，再收到回复）
    var replyAction: PermissionGracePolicy.Action = .none
    f.model.requestPermission { replyAction = policy.recordReply(isInactive: true, now: t0) }
    #expect(f.model.requestingPermission)
    #expect(policy.handleInactive(promptActive: f.model.requestingPermission, now: t0) == .none)
    f.mic.permissionGranted = true
    f.mic.permissions?(true)
    #expect(!f.model.requestingPermission)
    #expect(replyAction == .scheduleCheck)
    // 200ms 后若已回到 .active 则保持连接，若仍停在 .inactive 则断开。
    #expect(!policy.shouldDisconnectAfterDelay(isInactive: false, promptActive: false))
    #expect(policy.shouldDisconnectAfterDelay(isInactive: true, promptActive: false))

    // 场景 2：授权回调早于 .inactive（在 1 秒窗口内短时失活）
    var early = PermissionGracePolicy()
    #expect(early.recordReply(isInactive: false, now: t0) == .none)
    #expect(early.handleInactive(promptActive: false, now: t0.advanced(by: .milliseconds(300))) == .scheduleCheck)
    // 超出 1 秒宽限窗口或进入后台重置后，再次失活必须立刻断开。
    #expect(early.handleInactive(promptActive: false, now: t0.advanced(by: .milliseconds(1100))) == .disconnect)
    early.resetForBackground()
    // 后台迟到的授权回调不得重新写入已重置的宽限时间戳。
    #expect(early.recordReply(isInactive: false, isBackground: true, now: t0.advanced(by: .milliseconds(50))) == .none)
    #expect(early.handleInactive(promptActive: false, now: t0.advanced(by: .milliseconds(100))) == .disconnect)
}
