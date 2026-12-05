import CoreGraphics
import Foundation
import Testing
import VoxPalmLink
@testable import VoxPalmLinkUI

@Test func 轻点与单指移动互斥且抬手的最后位移不会丢失() {
    var pad = TrackpadGesture()
    pad.began(count: 1, center: .zero, time: 0)
    #expect(pad.moved(center: CGPoint(x: 2, y: 1)) == nil)
    #expect(pad.ended(center: CGPoint(x: 2, y: 1), time: 0.2, remaining: 0, inside: true) == .click)
    pad.began(count: 1, center: .zero, time: 1)
    #expect(pad.moved(center: CGPoint(x: -6, y: 2)) == .move(x: -6, y: 2))
    #expect(pad.ended(center: CGPoint(x: -9, y: 3), time: 1.2, remaining: 0, inside: true) == .move(x: -3, y: 1))
    pad.began(count: 1, center: .zero, time: 2)
    #expect(pad.ended(center: .zero, time: 2.5, remaining: 0, inside: true) == nil)
    pad.began(count: 1, center: .zero, time: 3)
    #expect(pad.ended(center: .zero, time: 3.1, remaining: 0, inside: false) == nil)
}

@Test func 双指中心重新定位并累计小数且抬起后不点击() {
    var pad = TrackpadGesture()
    pad.began(count: 1, center: .zero, time: 0)
    pad.began(count: 2, center: CGPoint(x: 40, y: 60), time: 0.1)
    #expect(pad.moved(center: CGPoint(x: 40.5, y: 59.5)) == nil)
    #expect(pad.moved(center: CGPoint(x: 41.2, y: 58.6)) == .scroll(x: 1, y: -1))
    #expect(pad.ended(center: CGPoint(x: 41.2, y: 58.6), time: 0.2, remaining: 1, inside: true) == nil)
    #expect(pad.moved(center: .zero) == nil)
    #expect(pad.ended(center: .zero, time: 0.25, remaining: 0, inside: true) == nil)
}

@Test func 第三指及系统取消不会变成点击或迟到位移() {
    var pad = TrackpadGesture()
    pad.began(count: 3, center: .zero, time: 0)
    #expect(pad.moved(center: CGPoint(x: 90, y: 30)) == nil)
    pad.cancel(remaining: 1)
    #expect(pad.ended(center: .zero, time: 0.1, remaining: 0, inside: true) == nil)
    pad.began(count: 1, center: .zero, time: 1)
    pad.cancel(remaining: 0)
    #expect(pad.ended(center: .zero, time: 1.1, remaining: 0, inside: true) == nil)
}

@Test func 微光只跟随正在接收移动或滚动的手势() {
    var gesture = TrackpadGesture()
    #expect(!gesture.tracking)
    gesture.began(count: 1, center: .zero, time: 0)
    #expect(gesture.tracking)
    gesture.began(count: 2, center: .zero, time: 0.1)
    #expect(gesture.tracking)
    _ = gesture.ended(center: .zero, time: 0.2, remaining: 1, inside: true)
    #expect(!gesture.tracking)
    gesture.cancel(remaining: 0)
    #expect(!gesture.tracking)
}
