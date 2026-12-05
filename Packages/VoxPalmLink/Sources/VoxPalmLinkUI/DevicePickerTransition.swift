import Foundation

/// 展开和收起动画共用输入门禁。被新动作打断的旧动画不能放行鼠标或按键。
struct DevicePickerTransition {
    private(set) var expanded = false
    private(set) var blocksInput = false
    private(set) var id: UUID?

    mutating func begin(expanded: Bool, id: UUID) {
        self.id = id; self.expanded = expanded; blocksInput = true
    }
    mutating func finish(_ id: UUID) {
        guard self.id == id, !expanded else { return }
        blocksInput = false; self.id = nil
    }
}

#if os(iOS)
import SwiftUI

/// iOS 16 没有 withAnimation 的完成回调，观察同一过渡的收起进度。
struct PickerProgressObserver: AnimatableModifier {
    var progress: Double
    let completed: () -> Void
    var animatableData: Double {
        get { progress }
        set {
            progress = newValue
            if newValue == 0 { DispatchQueue.main.async(execute: completed) }
        }
    }
    func body(content: Content) -> some View { content }
}
#endif
