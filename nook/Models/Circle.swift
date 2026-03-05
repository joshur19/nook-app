import Foundation

enum Circle: Int, Codable, CaseIterable, Identifiable {
    case inner = 0
    case frequent
    case distant
    case acquaintance

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .inner: return "Inner"
        case .frequent: return "Frequent"
        case .distant: return "Distant"
        case .acquaintance: return "Acquaintance"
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

