#if os(iOS)
import SwiftUI

/// 玻璃只负责绘制。触摸由上面的原生控件处理，纹理不参与命中。
struct RemoteGlass<S: InsettableShape>: View {
    let shape: S
    var isPad = false
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if opaque {
                shape.fill(Color(white: isPad ? 0.12 : 0.18))
            } else if #available(iOS 26, *) {
                shape.fill(Color(white: isPad ? 0.06 : 0.095))
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
                    .overlay { shape.fill(Color(white: 0.12).opacity(isPad ? 0.82 : 0.55)) }
            }
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(contrast == .increased ? 0.55 : 0.21),
                                        .white.opacity(0.025), .white.opacity(0.03), .white.opacity(0.11)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: isPad ? 0.65 : 1
            )
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct RemoteToolbarPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.76 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: configuration.isPressed ? 0.08 : 0.16),
                       value: configuration.isPressed)
    }
}

/// 从面板中心对齐整张点阵；绘制一次路径，不为每个点创建视图。
struct TrackpadDots: View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Canvas { context, size in
            let pitch: CGFloat = 10
            let radius: CGFloat = 0.68
            let margin: CGFloat = 5
            let xStart = (size.width / 2 - margin).truncatingRemainder(dividingBy: pitch) + margin
            let yStart = (size.height / 2 - margin).truncatingRemainder(dividingBy: pitch) + margin
            var dots = Path()
            for y in stride(from: yStart, through: size.height - margin, by: pitch) {
                for x in stride(from: xStart, through: size.width - margin, by: pitch) {
                    dots.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
                }
            }
            context.fill(dots, with: .color(.white.opacity(contrast == .increased ? 0.30 : 0.13)))
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}
#endif
