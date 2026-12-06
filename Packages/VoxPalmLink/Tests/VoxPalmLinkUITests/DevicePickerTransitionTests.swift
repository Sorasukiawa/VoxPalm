import Foundation
import Testing
@testable import VoxPalmLinkUI

@Test func 列表收起期间保持输入禁用且忽略被打断的完成回调() {
    var picker = DevicePickerTransition()
    let opening = UUID(), closing = UUID(), reopened = UUID(), final = UUID()
    picker.begin(expanded: true, id: opening)
    picker.finish(opening)
    #expect(picker.expanded && picker.blocksInput)
    picker.begin(expanded: false, id: closing)
    #expect(!picker.expanded && picker.blocksInput)
    picker.begin(expanded: true, id: reopened)
    picker.finish(closing)
    #expect(picker.expanded && picker.blocksInput)
    picker.begin(expanded: false, id: final)
    picker.finish(reopened)
    #expect(picker.blocksInput)
    picker.finish(final)
    #expect(!picker.blocksInput && picker.id == nil)
}

@Test func 列表快速收起再展开时旧完成回调不得放行输入() {
    var picker = DevicePickerTransition()
    let open1 = UUID(), close1 = UUID(), open2 = UUID(), close2 = UUID()
    picker.begin(expanded: true, id: open1)
    picker.finish(open1)
    picker.begin(expanded: false, id: close1)
    #expect(!picker.expanded && picker.blocksInput)
    // 收起动画尚未结束就立刻再次展开：旧收起的逻辑完成回调到达时必须保持输入禁用。
    picker.begin(expanded: true, id: open2)
    picker.finish(close1)
    #expect(picker.expanded && picker.blocksInput)
    // 即使新展开完成，也继续禁用触控板和编辑键，直到最终收起完成才放行。
    picker.finish(open2)
    #expect(picker.expanded && picker.blocksInput)
    picker.begin(expanded: false, id: close2)
    picker.finish(close1)
    #expect(!picker.expanded && picker.blocksInput)
    picker.finish(close2)
    #expect(!picker.expanded && !picker.blocksInput && picker.id == nil)
}
