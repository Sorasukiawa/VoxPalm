// 在仓库根目录运行 swift brand/tools/export_mobile_icon.swift，使用已有品牌图层生成 iOS 图标。
import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("icon")
let size = 1024
let bounds = CGRect(x: 0, y: 0, width: size, height: size)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
for name in ["background", "foreground"] {
    let file = root.appendingPathComponent("layers/\(name).svg")
    guard let image = NSImage(contentsOf: file) else { throw CocoaError(.fileReadCorruptFile) }
    image.draw(in: bounds)
}
NSGraphicsContext.restoreGraphicsState()
guard let image = context.makeImage(),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
}
try png.write(to: root.appendingPathComponent("Mobile.xcassets/AppIcon.appiconset/AppIcon.png"), options: .atomic)
