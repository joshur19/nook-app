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
    /// Silences check-in heartbeats for this person only; birthdays and
    /// follow-ups still fire. Defaulted for lightweight migration.
    var nudgesMuted: Bool = false
    /// The last "We've talked" from a heartbeat notification — contact that
    /// happened without a logged moment. Moves the rhythm anchor like a
    /// moment does, but never shows up as one.
    var lastContactAt: Date?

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
        nudgesMuted: Bool = false,
        lastContactAt: Date? = nil,
        createdAt: Date = .now
    ) {
        self.name = name
        self.birthday = birthday
        self.circle = circle
        self.partnerName = partnerName
        self.howWeMet = howWeMet
        self.customFieldLabel = customFieldLabel
        self.customFieldValue = customFieldValue
        self.nudgesMuted = nudgesMuted
        self.lastContactAt = lastContactAt
        self.createdAt = createdAt
    }
}

// MARK: - Derived helpers

extension Connection {
    /// The most recent logged moment, if any.
    var latestMoment: Moment? {
        moments.max { $0.date < $1.date }
    }

    /// Anchor date for rhythm calculations: the latest of the last logged
    /// moment, the last "We've talked", and when the connection was added —
    /// so a moment backdated to before someone was added doesn't make them
    /// overdue the day you add them.
    var lastInteractionDate: Date {
        [latestMoment?.date, lastContactAt, createdAt].compactMap { $0 }.max() ?? createdAt
    }

    /// The moment carrying the earliest follow-up date at or after `date`.
    func nextPlannedFollowUp(after date: Date = .now) -> Moment? {
        moments
            .filter { ($0.followUpDate ?? .distantPast) >= date }
            .min { ($0.followUpDate ?? .distantFuture) < ($1.followUpDate ?? .distantFuture) }
    }
}

