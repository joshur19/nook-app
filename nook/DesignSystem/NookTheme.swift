import SwiftUI
import UIKit

enum NookTheme {
    static let cardCornerRadius: CGFloat = 24

    /// Bottom scroll-content margin that keeps the last row clear of the
    /// floating tab bar (bar ≈ 64pt tall + 8pt bottom padding).
    static let tabBarClearance: CGFloat = 88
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

extension Color {
    /// Supporting text (dates, labels, captions): a warm gray that stays
    /// readable on white and cream (4.5:1 or better), where the system's
    /// secondary and tertiary grays don't.
    static let nookMuted = Color(
        red: 0x73 / 255,
        green: 0x6C / 255,
        blue: 0x62 / 255
    )

    init?(hex: String) {
        var str = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if str.hasPrefix("#") { str.removeFirst() }
        guard str.count == 6, let rgb = UInt64(str, radix: 16) else { return nil }
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        // Wide-gamut colors can report components outside 0...1; clamp so the
        // output is always a well-formed, parseable hex string.
        func component(_ value: CGFloat) -> Int {
            Int((min(max(value, 0), 1) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", component(r), component(g), component(b))
    }
}

/// Nook's serif, always by text style rather than point size so names grow
/// with the user's text size like everything around them.
extension Font {
    static func nookConnectionTitle(_ style: Font.TextStyle = .largeTitle) -> Font {
        .system(style, design: .serif, weight: .semibold)
    }

    static func nookHeadline(_ style: Font.TextStyle = .headline, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }
}

