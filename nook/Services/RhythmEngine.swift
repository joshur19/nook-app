import Foundation

/// The engine's answer to "when should I nudge the user about this person?".
struct Reminder: Equatable {
    enum ReminderType {
        case milestone
        case heartbeat
        case birthday
    }

    var date: Date
    var type: ReminderType
    var title: String
    var message: String
}

/// Computes when a connection deserves a nudge. Pure computation — no
/// notifications, no persistence, no SwiftUI (`NotificationScheduler` turns
/// the output into local notifications).
///
/// Three kinds of nudges:
/// - **Heartbeats:** recurring, at the per-circle cadence resolved via
///   `intervalDays` (user-customizable in Settings; `nil` means manual-only,
///   the inner circle's default) with a fuzzy ±3-day offset so reminders
///   don't feel mechanical.
/// - **Milestones:** one-time follow-ups a moment carries (`followUpDate`).
///   A milestone that falls on or before the heartbeat target overrides it.
/// - **Birthdays:** the next occurrence of `connection.birthday`, independent
///   of the heartbeat/milestone pick — except a heartbeat landing on the
///   birthday itself is dropped as redundant.
///
/// The heartbeat anchors to `lastInteractionDate`, so logging a moment resets
/// the interval — and because anchors differ per connection, a circle's
/// reminders spread out instead of all firing together. The fuzzy offset is
/// derived deterministically from stable bits of (createdAt, anchor), never
/// drawn from a live RNG, so a nudge date holds across recomputations *and*
/// app launches until a new interaction moves the anchor.
struct RhythmEngine {
    /// Fuzzy adjustment applied to each circle's cadence.
    static let fuzzRange: ClosedRange<Int> = -3...3

    private let dateProvider: any DateProvider
    private let calendar: Calendar
    /// Resolves the heartbeat cadence for a circle; `nil` = manual only.
    private let intervalDays: (Circle) -> Int?

    init(
        dateProvider: any DateProvider = SystemDateProvider(),
        calendar: Calendar = .current,
        intervalDays: @escaping (Circle) -> Int? = { $0.baseDaysBetweenHeartbeats }
    ) {
        self.dateProvider = dateProvider
        self.calendar = calendar
        self.intervalDays = intervalDays
    }

    // MARK: - Core API

    /// The recurring nudge target: last interaction plus the circle's fuzzy
    /// cadence. `nil` when the circle is manual-only. The result may lie in
    /// the past — that reads as "overdue", not "never".
    func nextHeartbeat(for connection: Connection, from now: Date) -> Date? {
        guard let baseDays = intervalDays(connection.circle) else { return nil }
        let anchor = connection.lastInteractionDate
        let interval = baseDays + fuzzyOffset(for: connection, anchor: anchor)
        return calendar.date(byAdding: .day, value: interval, to: anchor)
    }

    /// The moment carrying the earliest upcoming follow-up, if any.
    func nextMilestone(for connection: Connection, from now: Date) -> Moment? {
        connection.nextPlannedFollowUp(after: now)
    }

    /// The next occurrence of the connection's birthday (month and day), today
    /// included. `nil` when no birthday is set. Feb 29 resolves to Mar 1 in
    /// non-leap years via the `.nextTime` matching policy.
    func nextBirthday(for connection: Connection, from now: Date) -> Date? {
        guard let birthday = connection.birthday else { return nil }
        let components = calendar.dateComponents([.month, .day], from: birthday)
        // `nextDate` searches strictly after its argument; back up past
        // midnight so a birthday today still counts as upcoming.
        let searchStart = calendar.startOfDay(for: now).addingTimeInterval(-1)
        return calendar.nextDate(after: searchStart, matching: components, matchingPolicy: .nextTime)
    }

    /// Everything to schedule for a connection: the heartbeat/milestone pick
    /// plus the birthday. A heartbeat that lands on the birthday itself is
    /// dropped — one nudge that day is enough, and the birthday is the better
    /// one. A milestone survives the collision; its topic is concrete.
    func reminders(for connection: Connection, from now: Date) -> [Reminder] {
        let birthday = nextBirthday(for: connection, from: now).map {
            // Title only — an empty body renders as a single-line notification.
            Reminder(
                date: $0,
                type: .birthday,
                title: "It's \(connection.name)'s birthday today!",
                message: ""
            )
        }

        guard let nudge = nextReminder(for: connection, from: now) else {
            return birthday.map { [$0] } ?? []
        }
        guard let birthday else { return [nudge] }
        if nudge.type == .heartbeat, calendar.isDate(nudge.date, inSameDayAs: birthday.date) {
            return [birthday]
        }
        return [nudge, birthday]
    }

    /// The single nudge to surface: the milestone wins whenever it falls on or
    /// before the heartbeat target (or when there is no heartbeat at all).
    func nextReminder(for connection: Connection, from now: Date) -> Reminder? {
        let heartbeatDate = nextHeartbeat(for: connection, from: now)

        if let milestone = nextMilestone(for: connection, from: now),
           let milestoneDate = milestone.followUpDate,
           heartbeatDate.map({ milestoneDate <= $0 }) ?? true {
            return Reminder(
                date: milestoneDate,
                type: .milestone,
                title: "Follow up with \(connection.name)",
                message: milestoneBody(topic: milestone.followUpTopic)
            )
        }

        guard let heartbeatDate else { return nil }
        return Reminder(
            date: heartbeatDate,
            type: .heartbeat,
            title: "Nook",
            message: "It might be a nice time to reach out to \(connection.name)."
        )
    }

    // MARK: - Injected-clock conveniences

    func nextHeartbeat(for connection: Connection) -> Date? {
        nextHeartbeat(for: connection, from: dateProvider.now)
    }

    func nextMilestone(for connection: Connection) -> Moment? {
        nextMilestone(for: connection, from: dateProvider.now)
    }

    func nextReminder(for connection: Connection) -> Reminder? {
        nextReminder(for: connection, from: dateProvider.now)
    }

    func nextBirthday(for connection: Connection) -> Date? {
        nextBirthday(for: connection, from: dateProvider.now)
    }

    func reminders(for connection: Connection) -> [Reminder] {
        reminders(for: connection, from: dateProvider.now)
    }

    // MARK: - Fuzzy offset

    /// Deterministic jitter seeded from raw bit patterns — not `Hasher`,
    /// whose per-process random seed would re-roll dates every launch.
    private func fuzzyOffset(for connection: Connection, anchor: Date) -> Int {
        let seed = connection.createdAt.timeIntervalSinceReferenceDate.bitPattern
            ^ (anchor.timeIntervalSinceReferenceDate.bitPattern &* 0x9E37_79B9_7F4A_7C15)
        var generator = SeededRandomNumberGenerator(seed: seed)
        return Int.random(in: Self.fuzzRange, using: &generator)
    }

    // MARK: - Messages

    /// The user's note is shown verbatim rather than embedded in a sentence —
    /// notes are often full questions (possibly not in English), and grafting
    /// them into a template produces garbled phrasing.
    private func milestoneBody(topic: String?) -> String {
        // The follow-up invariant guarantees a topic alongside every date, but
        // rendering stays graceful for legacy records that predate the rule.
        if let topic, !topic.isEmpty {
            return topic
        }
        return "You planned to check in around now."
    }
}
