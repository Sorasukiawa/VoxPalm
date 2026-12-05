import AppKit
import Testing
@testable import VoxPalm

@Test @MainActor func 鼠标移动支持负坐标及显示器边界() throws {
    let screens = [CGRect(x: -500, y: -50, width: 500, height: 400), CGRect(x: 0, y: 0, width: 600, height: 450)]
    let events = PhoneTrackpad.events(for: .move(x: -15, y: -10), at: CGPoint(x: 5, y: 3), screens: screens, source: nil)
    let event = try #require(events.first)
    #expect(event.type == .mouseMoved && event.location == CGPoint(x: -10, y: -7))
    #expect(event.getIntegerValueField(.mouseEventDeltaX) == -15)
    #expect(PhoneTrackpad.destination(CGPoint(x: 710, y: 700), screens: screens) == CGPoint(x: 599, y: 449))
}

@Test @MainActor func 轻点只产生一对主键且双轴滚动保留方向() {
    let point = CGPoint(x: 50, y: 80)
    let click = PhoneTrackpad.events(for: .click, at: point, screens: [], source: nil)
    #expect(click.map(\.type) == [.leftMouseDown, .leftMouseUp])
    #expect(click.allSatisfy { $0.location == point && $0.getIntegerValueField(.mouseEventClickState) == 1 })
    let scroll = PhoneTrackpad.events(for: .scroll(x: -3, y: 8), at: point, screens: [], source: nil)
    #expect(scroll.count == 1 && scroll.first?.type == .scrollWheel)
    #expect(scroll.first?.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 8)
    #expect(scroll.first?.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -3)
}
