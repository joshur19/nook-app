import Foundation
import SwiftData

@Model
final class Connection {
    var name: String
    var birthday: Date?
    var circle: Circle
    var partnerName: String?
    var howWeMet: String?
    // One user-defined vault row: the user names the field ("Kids", "Allergies",
    // …) and fills its value. Label and value are stored independently so a
    // half-filled row survives editing.
    var customFieldLabel: String?
    var customFieldValue: String?
    // Default value keeps lightweight migration possible for pre-existing records.
    var createdAt: Date = Date.now

    // Inverse is declared here, alongside the delete rule — declaring it on
    // the Moment side leaves the cascade rule unapplied and orphans moments.
    @Relationship(deleteRule: .cascade, inverse: \Moment.connection)
    var moments: [Moment] = []

    init(
        name: String,
        birthday: Date? = nil,
        circle: Circle,
        partnerName: String? = nil,
        howWeMet: String? = nil,
        customFieldLabel: String? = nil,
        customFieldValue: String? = nil,
        createdAt: Date = .now
    ) {
        self.name = name
        self.birthday = birthday
        self.circle = circle
        self.partnerName = partnerName
        self.howWeMet = howWeMet
        self.customFieldLabel = customFieldLabel
        self.customFieldValue = customFieldValue
        self.createdAt = createdAt
    }
}

// MARK: - Derived helpers

extension Connection {
    /// The most recent logged moment, if any.
    var latestMoment: Moment? {
        moments.max { $0.date < $1.date }
    }

    /// Anchor date for rhythm calculations: the latest moment,
    /// falling back to when the connection was added.
    var lastInteractionDate: Date {
        latestMoment?.date ?? createdAt
    }

    /// The moment carrying the earliest follow-up date at or after `date`.
    func nextPlannedFollowUp(after date: Date = .now) -> Moment? {
        moments
            .filter { ($0.followUpDate ?? .distantPast) >= date }
            .min { ($0.followUpDate ?? .distantFuture) < ($1.followUpDate ?? .distantFuture) }
    }
}

