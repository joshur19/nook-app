import Foundation

enum Circle: Int, Codable, CaseIterable, Identifiable {
    case inner = 0
    case frequent
    case distant
    case acquaintance

    var id: Int { rawValue }

    /// Names describe the rhythm of contact, never the worth of the person —
    /// "Rarely" contains no verdict, "Acquaintance" did.
    var displayName: String {
        switch self {
        case .inner: return "Everyday"
        case .frequent: return "Often"
        case .distant: return "Sometimes"
        case .acquaintance: return "Rarely"
        }
    }

    /// Cognitive capacity hint based on Dunbar-style circles.
    var capacityHint: Int {
        switch self {
        case .inner: return 5
        case .frequent: return 15
        case .distant: return 50
        case .acquaintance: return 150
        }
    }

    /// Base heartbeat interval in days, before fuzzy adjustments.
    var baseDaysBetweenHeartbeats: Int? {
        switch self {
        case .inner:
            return nil // Manual only
        case .frequent:
            return 30
        case .distant:
            return 90
        case .acquaintance:
            return 365
        }
    }
}

