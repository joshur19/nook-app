import SwiftUI

enum NookTheme {
    static let cardCornerRadius: CGFloat = 24
}

extension Color {
    static let nookForestGreen = Color(
        red: 0x2D / 255,
        green: 0x4F / 255,
        blue: 0x1E / 255
    )

    static let nookCream = Color(
        red: 0xF9 / 255,
        green: 0xF5 / 255,
        blue: 0xF0 / 255
    )

    static let nookTerracotta = Color(
        red: 0xC3 / 255,
        green: 0x6B / 255,
        blue: 0x4D / 255
    )
}

extension Font {
    static func nookConnectionTitle(size: CGFloat = 34) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }

    static func nookHeadline(size: CGFloat = 17) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }

    static func nookLabel(size: CGFloat = 13) -> Font {
        .system(size: size, weight: .medium, design: .serif)
    }
}

