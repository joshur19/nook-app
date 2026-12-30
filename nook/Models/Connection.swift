import Foundation
import SwiftData

@Model
final class Connection {
    var name: String
    /// Month and day, stored against `BirthdayDate.referenceYear`; the real
    /// year, when the user knows it, lives in `birthYear`. Read it through
    /// `BirthdayDate.monthDay(of:)`, never with the device's calendar.
    var birthday: Date?
    /// Optional Gregorian birth year. Separate from `birthday` so the rhythm
    /// engine (which only reads month and day) stays untouched.
    var birthYear: Int?
    var circle: Circle
    var partnerName: String?
    var howWeMet: String?
    // Up to three user-defined vault rows: the user names the field ("Kids",
    // "Allergies", …) and fills its value. Label and value are stored
    // independently so a half-filled row survives editing. Flat attributes
    // rather than an array of structs (Codable composites are fragile on
    // iOS 17); read and write them through `customFields`. Slot 1 keeps its
    // original attribute names so existing stores migrate untouched.
    var customFieldLabel: String?
    var customFieldValue: String?
    var customField2Label: String?
    var customField2Value: String?
    var customField3Label: String?
    var customField3Value: String?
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
        birthYear: Int? = nil,
        circle: Circle,
        partnerName: String? = nil,
        howWeMet: String? = nil,
        customFields: [CustomField] = [],
        nudgesMuted: Bool = false,
        lastContactAt: Date? = nil,
        createdAt: Date = .now
    ) {
        let slots = CustomField.slots(customFields)
        self.name = name
        self.birthday = birthday
        self.birthYear = birthYear
        self.circle = circle
        self.partnerName = partnerName
        self.howWeMet = howWeMet
        self.customFieldLabel = slots[0].label
        self.customFieldValue = slots[0].value
        self.customField2Label = slots[1].label
        self.customField2Value = slots[1].value
        self.customField3Label = slots[2].label
        self.customField3Value = slots[2].value
        self.nudgesMuted = nudgesMuted
        self.lastContactAt = lastContactAt
        self.createdAt = createdAt
    }
}

/// One user-defined vault row ("Kids" → "Mia & Tom"). Nonisolated like the
/// model that stores it, which isn't bound to the main actor.
nonisolated struct CustomField: Equatable {
    var label: String?
    var value: String?

    /// How many rows a connection can carry.
    static let maxCount = 3

    /// A named row reveals its value input (and the next empty row).
    var isNamed: Bool { !Self.isBlank(label) }

    /// Nothing worth keeping in either half.
    var isBlank: Bool { Self.isBlank(label) && Self.isBlank(value) }

    /// Exactly `maxCount` slots: `fields` in order, padded with empty rows;
    /// anything past the last slot is dropped.
    static func slots(_ fields: [CustomField]) -> [CustomField] {
        Array((fields + Array(repeating: CustomField(), count: maxCount)).prefix(maxCount))
    }

    /// Closes gaps: rows with anything in them move up in order, blank ones
    /// go to the end. Keeps a value whose label is missing (CSV import).
    static func compacted(_ fields: [CustomField]) -> [CustomField] {
        slots(fields.filter { !$0.isBlank })
    }

    /// What's left once editing ends: a row without a name is removed — its
    /// value input was already hidden — and the rows below move up. Never run
    /// mid-edit: clearing a label to retype it must not lose the value, and a
    /// row shifting under the cursor would be disorienting.
    static func tidied(_ fields: [CustomField]) -> [CustomField] {
        slots(fields.filter(\.isNamed))
    }

    private static func isBlank(_ text: String?) -> Bool {
        text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }
}

// MARK: - Derived helpers

extension Connection {
    /// The custom-field slots in order — always `CustomField.maxCount` of
    /// them, empty ones included, so views can bind to a row by index.
    /// Assigning writes back only the attributes that changed.
    var customFields: [CustomField] {
        get {
            [
                CustomField(label: customFieldLabel, value: customFieldValue),
                CustomField(label: customField2Label, value: customField2Value),
                CustomField(label: customField3Label, value: customField3Value),
            ]
        }
        set {
            let slots = CustomField.slots(newValue)
            if customFieldLabel != slots[0].label { customFieldLabel = slots[0].label }
            if customFieldValue != slots[0].value { customFieldValue = slots[0].value }
            if customField2Label != slots[1].label { customField2Label = slots[1].label }
            if customField2Value != slots[1].value { customField2Value = slots[1].value }
            if customField3Label != slots[2].label { customField3Label = slots[2].label }
            if customField3Value != slots[2].value { customField3Value = slots[2].value }
        }
    }

    /// The full birth date, when the year is known (see `BirthdayDate`).
    func birthDate(calendar: Calendar = .current) -> Date? {
        guard let birthday, let birthYear else { return nil }
        return BirthdayDate.fullDate(birthday: birthday, year: birthYear, calendar: calendar)
    }

    /// Completed years at `date`, when the birth year is known.
    func age(at date: Date, calendar: Calendar = .current) -> Int? {
        guard let birthday, let birthYear else { return nil }
        return BirthdayDate.age(birthday: birthday, year: birthYear, at: date, calendar: calendar)
    }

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

    /// Every moment with a follow-up date at or after `date`, soonest first.
    func plannedFollowUps(after date: Date = .now) -> [Moment] {
        moments
            .filter { ($0.followUpDate ?? .distantPast) >= date }
            .sorted {
                ($0.followUpDate ?? .distantFuture, $0.date) < ($1.followUpDate ?? .distantFuture, $1.date)
            }
    }

    /// The moment carrying the earliest follow-up date at or after `date`.
    func nextPlannedFollowUp(after date: Date = .now) -> Moment? {
        plannedFollowUps(after: date).first
    }
}
