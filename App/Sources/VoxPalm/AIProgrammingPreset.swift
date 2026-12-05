import VoxPalmEngine
import Foundation

/// 引导短暂点亮已知键后才写入映射。跳过、改选其他方案或离开时撤销尚未写入的那一步。
@MainActor
final class PendingPresetBinding {
    private var task: Task<Void, Never>?

    @discardableResult
    func schedule(after delay: Duration = .milliseconds(550), apply: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        cancel()
        let next = Task { @MainActor in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            apply()
        }
        task = next
        return next
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

/// 「AI 编程」预设：上下键直接切对话；确认键长按按住说话、单击回车发送。只设已经对上的键。
enum AIProgrammingPreset {
    private struct Item {
        let spot: String
        let gesture: GestureKind
        let action: Action
    }

    /// 按键位名字设：哪台设备有这个键就设，没有就跳过。
    private static let items: [Item] = [
        // 遥控器：上下切对话，确认键长按说话、单击发送，返回 / 主页 / TV 打开 AI 工具
        Item(spot: "up", gesture: .single, action: .switchChat(.previous)),
        Item(spot: "down", gesture: .single, action: .switchChat(.next)),
        Item(spot: "ok", gesture: .long, action: .pushToTalk),
        Item(spot: "ok", gesture: .single, action: .sendReturn),
        Item(spot: "voice", gesture: .single, action: .toggleDictation),
        Item(spot: "back", gesture: .single, action: .menuCommand(AIToolProfile.claude.open)),
        Item(spot: "home", gesture: .single, action: .menuCommand(AIToolProfile.codex.open)),
        Item(spot: "tv", gesture: .single, action: .menuCommand(AIToolProfile.codex.open)),
        // 翻页笔、媒体键：上一个 / 下一个切对话
        Item(spot: "previous", gesture: .single, action: .switchChat(.previous)),
        Item(spot: "next", gesture: .single, action: .switchChat(.next)),
        Item(spot: "screen", gesture: .single, action: .sendReturn),
        Item(spot: "laser", gesture: .long, action: .pushToTalk),
        Item(spot: "playPause", gesture: .long, action: .pushToTalk),
        Item(spot: "playPause", gesture: .single, action: .sendReturn),
        // 脚踏板
        Item(spot: "left", gesture: .single, action: .switchChat(.previous)),
        Item(spot: "middle", gesture: .long, action: .pushToTalk),
        Item(spot: "middle", gesture: .single, action: .sendReturn),
        Item(spot: "right", gesture: .single, action: .switchChat(.next)),
        // 无线麦：录制键开始 / 结束说话，连接键发送
        Item(spot: "record", gesture: .single, action: .toggleDictation),
        Item(spot: "link", gesture: .single, action: .sendReturn),
        // 手柄：右肩键按住说话，叉键发送；方向上下沿用切对话。
        Item(spot: "r1", gesture: .long, action: .pushToTalk),
        Item(spot: "cross", gesture: .single, action: .sendReturn),
        Item(spot: "siri", gesture: .long, action: .pushToTalk),
    ]

    private static func supportedItems(for resolved: AppModel.ResolvedDiagram) -> [Item] {
        let spots = Set(resolved.diagram.spots.map(\.id))
        let isPedal = resolved.diagram.id == DeviceDiagram.footPedal.id
        return items.filter { item in
            spots.contains(item.spot) && resolved.allows(item.gesture)
                && (isPedal || !["left", "right"].contains(item.spot))
        }
    }

    /// 引导要先学还没对上的键，顺序与设置页应用预设时一致。
    static func spotsToLearn(for resolved: AppModel.ResolvedDiagram) -> [String] {
        var seen = Set<String>()
        return supportedItems(for: resolved).map(\.spot).filter { seen.insert($0).inserted }
    }

    static func bindings(for resolved: AppModel.ResolvedDiagram) -> [KeyBinding] {
        supportedItems(for: resolved).compactMap { item in
            guard let button = resolved.buttons[item.spot],
                  let spot = resolved.diagram.spots.first(where: { $0.id == item.spot }) else { return nil }
            return KeyBinding(button: button, buttonLabel: spot.name, gesture: item.gesture, action: item.action)
        }
    }

    static func description(for resolved: AppModel.ResolvedDiagram) -> String {
        let lines = bindings(for: resolved).map { "\($0.buttonLabel) \($0.gesture.title)：\($0.summary)" }
        return "会覆盖这些键现在的设置：\n" + lines.joined(separator: "\n")
    }
}
