import Foundation
import Testing
@testable import VoxPalm

@Test @MainActor func 最近转写按实际投递结果显示() {
    let now = Date()
    let inserted = AppModel.TranscriptRecord(text: "你好", destination: .app("TextEdit"), at: now)
    let copied = AppModel.TranscriptRecord(text: "你好", destination: .clipboard, at: now)
    let retained = AppModel.TranscriptRecord(text: "你好", destination: .recentOnly, at: now)
    #expect(retained.deliveryTitle == "可从最近出字拷贝")
    #expect(inserted.deliveryTitle == "已输入 2 字 → TextEdit")
    #expect(copied.deliveryTitle == "已复制到剪贴板")
}
