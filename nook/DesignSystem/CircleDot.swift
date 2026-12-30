import SwiftUI

/// A circle's color at text size. Filled: as an outline the color was too thin
/// to tell apart at a glance.
struct CircleDot: View {
    let color: Color

    var body: some View {
        SwiftUI.Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }
}

/// The app icon's four interlocking rings, drawn from its geometry.
struct NookMark: View {
    /// Ring centers as fractions of the mark's width, back to front.
    private static let rings: [(x: CGFloat, y: CGFloat, color: Color)] = [
        (0.270, 0.513, .nookForestGreen),
        (0.731, 0.661, Color(red: 0xD4 / 255, green: 0xA5 / 255, blue: 0x74 / 255)),
        (0.406, 0.723, Color(red: 0x7A / 255, green: 0x9E / 255, blue: 0x6F / 255)),
        (0.492, 0.270, .nookTerracotta),
    ]

    var body: some View {
        Canvas { context, size in
            let radius = size.width * 0.257
            for ring in Self.rings {
                let rect = CGRect(
                    x: ring.x * size.width - radius, y: ring.y * size.width - radius,
                    width: radius * 2, height: radius * 2
                )
                context.stroke(Path(ellipseIn: rect), with: .color(ring.color), lineWidth: size.width * 0.026)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 24) {
        NookMark().frame(width: 160)
        CircleDot(color: .nookForestGreen)
    }
    .padding()
    .background(Color.nookCream)
}
