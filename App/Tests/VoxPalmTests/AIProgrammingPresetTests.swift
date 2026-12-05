import Testing
import VoxPalmEngine
@testable import VoxPalm

@Test @MainActor func 跳过和离开引导后不写入排队的映射() async {
    let pending = PendingPresetBinding()
    var applied: [String] = []
    let skipped = pending.schedule { applied.append("跳过的键") }
    let next = pending.schedule(after: .zero) { applied.append("当前键") }
    await skipped.value
    await next.value
    let leaving = pending.schedule { applied.append("离开时的键") }
    pending.cancel()
    await leaving.value
    #expect(applied == ["当前键"])
}

@Test @MainActor func 引导能学未映射的键而设置页只应用已知键() {
    var resolved = AppModel.ResolvedDiagram(diagram: .footPedal, buttons: [:], isFixed: false, reportsRelease: false)
    let learn = AIProgrammingPreset.spotsToLearn(for: resolved)
    #expect(learn.contains("left") && learn.contains("right"))
    #expect(learn.count == Set(learn).count)
    #expect(AIProgrammingPreset.bindings(for: resolved).isEmpty)
    resolved.buttons["left"] = ButtonID("test:left")
    let bindings = AIProgrammingPreset.bindings(for: resolved)
    #expect(bindings.count == 1 && bindings.first?.action == .switchChat(.previous))
}
