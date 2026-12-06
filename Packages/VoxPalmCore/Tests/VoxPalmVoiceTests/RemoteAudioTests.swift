import AVFoundation
import Foundation
import Testing
import VoxPalmEngine
@testable import VoxPalmVoice

@MainActor private final class RemoteTranscriber: Transcriber {
    let name = "合成转写"
    var samples: [Float] = []
    var waiting = false
    var continuation: CheckedContinuation<String, Never>?
    func transcribe(_ buffers: [AVAudioPCMBuffer], locale: Locale) async throws -> String {
        samples = buffers.flatMap { buffer in Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))) }
        if waiting { return await withCheckedContinuation { continuation = $0 } }
        return "合成测试文字"
    }
}
@MainActor private final class RemoteFixture {
    let transcriber = RemoteTranscriber()
    var inserted: [String] = []
    var returns = 0, deviceReads = 0
    var session: VoiceSession!
    init(limits: VoiceLimits = VoiceLimits()) {
        var settings = VoiceSession.Settings(); settings.minimumSeconds = 0.01; settings.transcriber = .appleSpeech
        var dependencies = VoiceSession.Dependencies(); dependencies.limits = limits
        dependencies.currentTarget = { nil }
        dependencies.makeTranscriber = { [transcriber] _, _ in transcriber }
        dependencies.makePreview = { _, _, _ in nil }
        dependencies.prepareDelivery = { _ in }
        dependencies.inputDevices = { [weak self] in self?.deviceReads += 1; return [] }
        dependencies.insertText = { [weak self] text, _, _ in self?.inserted.append(text); return (.inserted(appName: "假窗口"), nil) }
        dependencies.sendReturn = { [weak self] _ in self?.returns += 1; return "假回车" }
        session = VoiceSession(settings: settings, dependencies: dependencies)
        session.debugAudioFile = nil; session.debugTranscriptFile = nil
    }
}
@MainActor private func eventually(_ condition: () -> Bool) async throws {
    while !condition() { try await Task.sleep(for: .milliseconds(5)) }
}

@Test(.timeLimit(.minutes(1))) @MainActor func 手机PCM直接转写保持符号且不读本机麦或自动回车() async throws {
    let f = RemoteFixture(), id = UUID()
    #expect(f.session.beginRemoteAudio(id: id, sampleRate: 16_000))
    var bytes = Data()
    for _ in 0..<160 { bytes.append(contentsOf: [0, 128, 255, 127, 0, 0, 0, 64]) }
    #expect(f.session.appendRemoteAudio(id: id, pcm: bytes))
    f.session.inputDevicesChanged(); f.session.voiceEnd()
    #expect(f.session.state == .listening && f.deviceReads == 0)
    f.session.endRemoteAudio(id: id)
    try await eventually { f.session.state == .idle }
    #expect(f.transcriber.samples.count == 640)
    #expect(f.transcriber.samples.prefix(4) == [-1, Float(32767) / 32768, 0, 0.5])
    #expect(f.inserted == ["合成测试文字"] && f.returns == 0)
}

@Test(.timeLimit(.minutes(1))) @MainActor func 手机转写取消后迟到结果不投递() async throws {
    let f = RemoteFixture(), id = UUID(); f.transcriber.waiting = true
    #expect(f.session.beginRemoteAudio(id: id, sampleRate: 16_000))
    #expect(f.session.appendRemoteAudio(id: id, pcm: Data(count: 1280)))
    f.session.endRemoteAudio(id: id)
    try await eventually { f.transcriber.continuation != nil }
    f.session.cancelRemoteAudio(id: id)
    f.transcriber.continuation?.resume(returning: "迟到文字")
    await Task.yield()
    #expect(f.session.state == .idle && f.inserted.isEmpty && f.returns == 0)
    #expect(!f.session.appendRemoteAudio(id: id, pcm: Data(count: 1280)))
}

@Test @MainActor func 手机到限只取消且不抢已有会话或外部输入法() {
    var limits = VoiceLimits(); limits.recordingBytes = 1000
    let f = RemoteFixture(limits: limits), id = UUID()
    #expect(f.session.beginRemoteAudio(id: id, sampleRate: 16_000))
    #expect(!f.session.beginRemoteAudio(id: UUID(), sampleRate: 16_000))
    #expect(!f.session.appendRemoteAudio(id: id, pcm: Data(count: 1280)))
    #expect(f.session.state == .idle && f.inserted.isEmpty)
    f.session.settings.mode = .inputMethod
    #expect(!f.session.beginRemoteAudio(id: UUID(), sampleRate: 16_000))
    #expect(f.deviceReads == 0)
}

@Test(.timeLimit(.minutes(1))) @MainActor func 转写状态回调断线取消不能重建旧转写() async throws {
    let f = RemoteFixture(), id = UUID()
    #expect(f.session.beginRemoteAudio(id: id, sampleRate: 16_000))
    #expect(f.session.appendRemoteAudio(id: id, pcm: Data(count: 1280)))
    f.session.onStateChange = { state in if state == .transcribing { f.session.cancelRemoteAudio(id: id) } }
    f.session.endRemoteAudio(id: id)
    for _ in 0..<10 { await Task.yield() }
    #expect(f.session.state == .idle && f.transcriber.samples.isEmpty && f.inserted.isEmpty)
}

@Test(.timeLimit(.minutes(1))) @MainActor func 手机录音开始时预热Whisper并在结束后恢复预录状态() async throws {
    var prepared = 0, inputReads = 0
    let transcriber = RemoteTranscriber()
    var settings = VoiceSession.Settings()
    settings.minimumSeconds = 0.01
    settings.transcriber = .whisper
    var dependencies = VoiceSession.Dependencies()
    dependencies.currentTarget = { nil }
    dependencies.makeTranscriber = { _, _ in transcriber }
    dependencies.prepareWhisper = { _ in prepared += 1 }
    dependencies.makePreview = { _, _, _ in nil }
    dependencies.prepareDelivery = { _ in }
    dependencies.inputDevices = { inputReads += 1; return [] }
    dependencies.insertText = { _, _, _ in (.inserted(appName: "假窗口"), nil) }
    let emptyWav = FileManager.default.temporaryDirectory.appendingPathComponent("voxpalm-empty-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: emptyWav) }
    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false))
    _ = try AVAudioFile(forWriting: emptyWav, settings: format.settings)
    let session = VoiceSession(settings: settings, dependencies: dependencies)
    session.debugAudioFile = emptyWav
    session.debugTranscriptFile = nil
    // 先挂好调试音频再打开预热，确保测试期间绝不触碰真实麦克风或系统授权弹窗。
    session.settings.keepMicWarm = true
    let id = UUID()
    #expect(session.beginRemoteAudio(id: id, sampleRate: 16_000))
    #expect(prepared == 1)
    #expect(session.appendRemoteAudio(id: id, pcm: Data(count: 1280)))
    session.cancelRemoteAudio(id: id)
    #expect(session.state == .idle)
    // 手机语音结束后恢复预录：空闲期间收到的声音能重新进入预录环，并在下一次本机按键时被转写。
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600))
    buffer.frameLength = 1600
    for index in 0..<1600 { buffer.floatChannelData![0][index] = 0.25 }
    session.received(buffer)
    session.voiceArm(VoiceRequest())
    session.voiceBegin(VoiceRequest())
    session.voiceEnd()
    try await eventually { session.state == .idle }
    #expect(transcriber.samples.count == 1600)
    #expect(prepared == 2)
    #expect(inputReads == 0)
}

@Test(.timeLimit(.minutes(1))) @MainActor func 本机预热因到限停用后手机语音取消不恢复预录() async throws {
    var inputReads = 0
    let transcriber = RemoteTranscriber()
    var settings = VoiceSession.Settings()
    settings.minimumSeconds = 0.01
    var dependencies = VoiceSession.Dependencies()
    dependencies.limits.recordingBuffers = 1
    dependencies.currentTarget = { nil }
    dependencies.makeTranscriber = { _, _ in transcriber }
    dependencies.makePreview = { _, _, _ in nil }
    dependencies.prepareDelivery = { _ in }
    dependencies.inputDevices = { inputReads += 1; return [] }
    dependencies.insertText = { _, _, _ in (.inserted(appName: "假窗口"), nil) }
    let emptyWav = FileManager.default.temporaryDirectory.appendingPathComponent("voxpalm-limit-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: emptyWav) }
    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false))
    _ = try AVAudioFile(forWriting: emptyWav, settings: format.settings)
    let session = VoiceSession(settings: settings, dependencies: dependencies)
    session.debugAudioFile = emptyWav
    session.debugTranscriptFile = nil
    session.settings.keepMicWarm = true

    let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800))
    chunk.frameLength = 800
    for index in 0..<800 { chunk.floatChannelData![0][index] = 0.2 }

    // 本机录音触发缓冲上限后，预热应保持停用。
    session.voiceBegin(VoiceRequest())
    session.received(chunk)
    session.received(chunk)
    try await eventually { session.state == .idle }
    transcriber.samples.removeAll()

    // 随后手机语音开始并取消，不应清除到限导致的预热停用状态。
    let remoteID = UUID()
    #expect(session.beginRemoteAudio(id: remoteID, sampleRate: 16_000))
    session.cancelRemoteAudio(id: remoteID)
    #expect(session.state == .idle)

    session.received(chunk)
    session.voiceArm(VoiceRequest())
    session.voiceBegin(VoiceRequest())
    session.voiceEnd()
    try await eventually { session.state == .idle }
    #expect(transcriber.samples.isEmpty)
    #expect(inputReads == 0)
}

@Test(.timeLimit(.minutes(1))) @MainActor func 本机预热开麦失败后手机语音结束不再尝试开麦() {
    var inputReads = 0
    var settings = VoiceSession.Settings()
    settings.micUID = "AppleUSBAudioEngine:Sony Interactive Entertainment:DualSense Edge Wireless Controller:missing-test-port:2"
    settings.keepMicWarm = true
    var dependencies = VoiceSession.Dependencies()
    dependencies.currentTarget = { nil }
    dependencies.makeTranscriber = { _, _ in RemoteTranscriber() }
    dependencies.makePreview = { _, _, _ in nil }
    dependencies.prepareDelivery = { _ in }
    dependencies.inputDevices = { inputReads += 1; return [] }
    dependencies.insertText = { _, _, _ in (.inserted(appName: "假窗口"), nil) }
    // 选定的手柄麦未连接时，初始化预热在权限检查前即因缺麦失败，不应留下待恢复预热状态。
    let session = VoiceSession(settings: settings, dependencies: dependencies)
    session.debugAudioFile = nil
    #expect(inputReads == 1)

    let remoteID = UUID()
    #expect(session.beginRemoteAudio(id: remoteID, sampleRate: 16_000))
    session.cancelRemoteAudio(id: remoteID)
    #expect(session.state == .idle)
    // 手机语音结束后不得再次触发本机开麦路径。
    #expect(inputReads == 1)
}
