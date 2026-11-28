import SwiftUI

struct SpeedChart: View {
    @Environment(\.colorScheme) private var scheme
    let down: [Double]
    let up: [Double]

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let maxV = max(1, (down + up).max() ?? 1)
            drawLine(&context, values: down, color: TFTheme.accent(scheme), w: w, h: h, maxV: maxV)
            drawLine(&context, values: up, color: .tfSuccess, w: w, h: h, maxV: maxV)
        }
        .frame(height: 110)
    }

    private func drawLine(_ context: inout GraphicsContext, values: [Double], color: Color,
                          w: CGFloat, h: CGFloat, maxV: Double) {
        guard values.count > 1 else { return }
        var path = Path()
        for (i, v) in values.enumerated() {
            let x = CGFloat(i) / CGFloat(values.count - 1) * w
            let y = h - CGFloat(min(v / maxV, 1)) * h
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
            else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        context.stroke(path, with: .color(color), lineWidth: 2)
    }
}
