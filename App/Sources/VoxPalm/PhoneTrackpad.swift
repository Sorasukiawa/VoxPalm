import AppKit
import VoxPalmEngine
import VoxPalmLink

@MainActor enum PhoneTrackpad {
    /// 使用 Quartz 全局坐标，屏幕可位于主显示器的左侧或上方。
    static func destination(_ point: CGPoint, screens: [CGRect]) -> CGPoint? {
        if screens.contains(where: { $0.contains(point) }) { return point }
        return screens.filter { !$0.isEmpty }.map { screen in
            CGPoint(x: min(max(point.x, screen.minX), screen.maxX - 1),
                    y: min(max(point.y, screen.minY), screen.maxY - 1))
        }.min { lhs, rhs in
            hypot(lhs.x - point.x, lhs.y - point.y) < hypot(rhs.x - point.x, rhs.y - point.y)
        }
    }

    static func events(for input: TrackpadInput, at cursor: CGPoint, screens: [CGRect],
                       source: CGEventSource?) -> [CGEvent] {
        switch input {
        case let .move(x, y):
            guard let target = destination(CGPoint(x: cursor.x + x, y: cursor.y + y), screens: screens),
                  let event = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: target,
                                      mouseButton: .left) else { return [] }
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(target.x - cursor.x))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(target.y - cursor.y))
            return [event]
        case let .scroll(x, y):
            guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                      wheel1: Int32(y), wheel2: Int32(x), wheel3: 0) else { return [] }
            event.location = cursor
            return [event]
        case .click:
            guard let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: cursor, mouseButton: .left),
                  let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: cursor, mouseButton: .left)
            else { return [] }
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            up.setIntegerValueField(.mouseEventClickState, value: 1)
            return [down, up]
        }
    }

    static func post(_ input: TrackpadInput) {
        guard let cursor = CGEvent(source: nil)?.location else { return }
        var screens: [CGRect] = []
        if case .move = input {
            screens = NSScreen.screens.compactMap { screen in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
                return CGDisplayBounds(id.uint32Value)
            }
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for event in events(for: input, at: cursor, screens: screens, source: source) {
            event.setIntegerValueField(.eventSourceUserData, value: KeyPoster.marker)
            event.post(tap: .cghidEventTap)
        }
    }
}
