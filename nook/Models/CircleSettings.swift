import SwiftUI

@Observable
final class CircleSettings {

    // MARK: - Labels

    var innerLabel: String       { didSet { persist(innerLabel,        key: Keys.innerLabel) } }
    var frequentLabel: String    { didSet { persist(frequentLabel,     key: Keys.frequentLabel) } }
    var distantLabel: String     { didSet { persist(distantLabel,      key: Keys.distantLabel) } }
    var acquaintanceLabel: String { didSet { persist(acquaintanceLabel, key: Keys.acquaintanceLabel) } }

    // MARK: - Colors (stored as hex strings)

    var innerColorHex: String        { didSet { persist(innerColorHex,        key: Keys.innerColorHex) } }
    var frequentColorHex: String     { didSet { persist(frequentColorHex,     key: Keys.frequentColorHex) } }
    var distantColorHex: String      { didSet { persist(distantColorHex,      key: Keys.distantColorHex) } }
    var acquaintanceColorHex: String { didSet { persist(acquaintanceColorHex, key: Keys.acquaintanceColorHex) } }

    // MARK: - Convenience

    func label(for circle: Circle) -> String {
        switch circle {
        case .inner:        return innerLabel
        case .frequent:     return frequentLabel
        case .distant:      return distantLabel
        case .acquaintance: return acquaintanceLabel
        }
    }

    func color(for circle: Circle) -> Color {
        let hex: String
        switch circle {
        case .inner:        hex = innerColorHex
        case .frequent:     hex = frequentColorHex
        case .distant:      hex = distantColorHex
        case .acquaintance: hex = acquaintanceColorHex
        }
        return Color(hex: hex) ?? .nookTerracotta
    }

    // MARK: - Init

    init() {
        let d = UserDefaults.standard
        innerLabel        = d.string(forKey: Keys.innerLabel)        ?? "Inner"
        frequentLabel     = d.string(forKey: Keys.frequentLabel)     ?? "Frequent"
        distantLabel      = d.string(forKey: Keys.distantLabel)      ?? "Distant"
        acquaintanceLabel = d.string(forKey: Keys.acquaintanceLabel) ?? "Acquaintance"
        innerColorHex        = d.string(forKey: Keys.innerColorHex)        ?? "#C36B4D"
        frequentColorHex     = d.string(forKey: Keys.frequentColorHex)     ?? "#4A7C59"
        distantColorHex      = d.string(forKey: Keys.distantColorHex)      ?? "#6B8EA8"
        acquaintanceColorHex = d.string(forKey: Keys.acquaintanceColorHex) ?? "#A89070"
    }

    // MARK: - Persistence

    private enum Keys {
        static let innerLabel        = "nook.circle.label.inner"
        static let frequentLabel     = "nook.circle.label.frequent"
        static let distantLabel      = "nook.circle.label.distant"
        static let acquaintanceLabel = "nook.circle.label.acquaintance"
        static let innerColorHex        = "nook.circle.color.inner"
        static let frequentColorHex     = "nook.circle.color.frequent"
        static let distantColorHex      = "nook.circle.color.distant"
        static let acquaintanceColorHex = "nook.circle.color.acquaintance"
    }

    private func persist(_ value: String, key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
