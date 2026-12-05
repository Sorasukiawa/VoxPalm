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
