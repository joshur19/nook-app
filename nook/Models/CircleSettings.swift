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

    // MARK: - Nudge intervals (days between heartbeats; nil = manual only)

    var innerIntervalDays: Int?        { didSet { persistInterval(innerIntervalDays,        key: Keys.innerInterval) } }
    var frequentIntervalDays: Int?     { didSet { persistInterval(frequentIntervalDays,     key: Keys.frequentInterval) } }
    var distantIntervalDays: Int?      { didSet { persistInterval(distantIntervalDays,      key: Keys.distantInterval) } }
    var acquaintanceIntervalDays: Int? { didSet { persistInterval(acquaintanceIntervalDays, key: Keys.acquaintanceInterval) } }

    // MARK: - App-wide switch

    /// Master switch for check-in heartbeats. Off silences every circle at
    /// once while keeping their cadences for when it's turned back on;
    /// birthdays and follow-ups fire either way.
    var checkInNudgesEnabled: Bool {
        didSet {
            defaults.set(checkInNudgesEnabled, forKey: Keys.checkInNudgesEnabled)
            NotificationCenter.default.post(name: .nookReminderInputsDidChange, object: nil)
        }
    }

    // MARK: - Convenience

    /// The heartbeat cadence chosen for a circle, `nil` when set to Off.
    func heartbeatDays(for circle: Circle) -> Int? {
        switch circle {
        case .inner:        return innerIntervalDays
        case .frequent:     return frequentIntervalDays
        case .distant:      return distantIntervalDays
        case .acquaintance: return acquaintanceIntervalDays
        }
    }

    /// The cadence the scheduler actually uses: the circle's, or `nil` for
    /// every circle while check-in nudges are off app-wide. (Settings binds to
    /// `heartbeatDays(for:)`, so the pickers keep showing the stored choice.)
    func effectiveHeartbeatDays(for circle: Circle) -> Int? {
        checkInNudgesEnabled ? heartbeatDays(for: circle) : nil
    }

    /// What putting someone in this circle means, for people choosing one:
    /// "Nook nudges you about once a month", or "No check-in nudges".
    func nudgeSummary(for circle: Circle) -> String {
        Self.nudgeSummary(days: effectiveHeartbeatDays(for: circle))
    }

    /// Phrases every cadence Settings offers (`SettingsView.intervalOptions`).
    static func nudgeSummary(days: Int?) -> String {
        guard let days else { return "No check-in nudges" }
        let rhythm = switch days {
        case 7: "every week"
        case 14: "every 2 weeks"
        case 30: "once a month"
        case 60: "every 2 months"
        case 90: "every 3 months"
        case 180: "every 6 months"
        case 365: "once a year"
        default: "every \(days) days"
        }
        return "Nook nudges you about \(rhythm)"
    }

    /// Display label for a circle, falling back to the built-in name
    /// when the custom label has been cleared out.
    func label(for circle: Circle) -> String {
        let stored: String
        switch circle {
        case .inner:        stored = innerLabel
        case .frequent:     stored = frequentLabel
        case .distant:      stored = distantLabel
        case .acquaintance: stored = acquaintanceLabel
        }
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? circle.displayName : trimmed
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

    /// Storage is injectable so tests can use an isolated suite.
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        innerLabel        = defaults.string(forKey: Keys.innerLabel)        ?? Circle.inner.displayName
        frequentLabel     = defaults.string(forKey: Keys.frequentLabel)     ?? Circle.frequent.displayName
        distantLabel      = defaults.string(forKey: Keys.distantLabel)      ?? Circle.distant.displayName
        acquaintanceLabel = defaults.string(forKey: Keys.acquaintanceLabel) ?? Circle.acquaintance.displayName
        // Defaults run warm → cool with the rhythm of contact (honey, sage,
        // teal, dusty blue) — temperature, not verdict. No reds: terracotta on
        // "Everyday" read as an avoidance signal.
        innerColorHex        = defaults.string(forKey: Keys.innerColorHex)        ?? "#C9913D"
        frequentColorHex     = defaults.string(forKey: Keys.frequentColorHex)     ?? "#4A7C59"
        distantColorHex      = defaults.string(forKey: Keys.distantColorHex)      ?? "#4F8688"
        acquaintanceColorHex = defaults.string(forKey: Keys.acquaintanceColorHex) ?? "#6B8EA8"
        innerIntervalDays        = Self.loadInterval(defaults, key: Keys.innerInterval,        fallback: Circle.inner.baseDaysBetweenHeartbeats)
        frequentIntervalDays     = Self.loadInterval(defaults, key: Keys.frequentInterval,     fallback: Circle.frequent.baseDaysBetweenHeartbeats)
        distantIntervalDays      = Self.loadInterval(defaults, key: Keys.distantInterval,      fallback: Circle.distant.baseDaysBetweenHeartbeats)
        acquaintanceIntervalDays = Self.loadInterval(defaults, key: Keys.acquaintanceInterval, fallback: Circle.acquaintance.baseDaysBetweenHeartbeats)
        checkInNudgesEnabled = defaults.object(forKey: Keys.checkInNudgesEnabled) as? Bool ?? true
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
        static let innerInterval        = "nook.circle.intervalDays.inner"
        static let frequentInterval     = "nook.circle.intervalDays.frequent"
        static let distantInterval      = "nook.circle.intervalDays.distant"
        static let acquaintanceInterval = "nook.circle.intervalDays.acquaintance"
        static let checkInNudgesEnabled = "nook.nudges.checkInsEnabled"
    }

    private func persist(_ value: String, key: String) {
        defaults.set(value, forKey: key)
    }

    /// Off (manual-only) is stored as 0 so it stays distinguishable from
    /// "never customized" (missing key → circle's built-in cadence).
    private static func loadInterval(_ defaults: UserDefaults, key: String, fallback: Int?) -> Int? {
        guard let stored = defaults.object(forKey: key) as? Int else { return fallback }
        return stored == 0 ? nil : stored
    }

    private func persistInterval(_ value: Int?, key: String) {
        defaults.set(value ?? 0, forKey: key)
        // Cadence changes move nudge dates — let the scheduler know.
        NotificationCenter.default.post(name: .nookReminderInputsDidChange, object: nil)
    }
}
