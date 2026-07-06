import Foundation

/// The engine's answer to "when should I nudge the user about this person?".
struct Reminder: Equatable {
    enum ReminderType {
        case milestone
        case heartbeat
    }

    var date: Date
    var type: ReminderType
    var message: String
}

/// Computes when a connection deserves a nudge. Pure computation — no
/// notifications, no persistence, no SwiftUI (`NotificationScheduler` turns
/// the output into local notifications).
///
/// Two kinds of nudges:
/// - **Heartbeats:** recurring, at the per-circle cadence resolved via
///   `intervalDays` (user-customizable in Settings; `nil` means manual-only,
///   the inner circle's default) with a fuzzy ±3-day offset so reminders
///   don't feel mechanical.
/// - **Milestones:** one-time follow-ups a moment carries (`followUpDate`).
///   A milestone that falls on or before the heartbeat target overrides it.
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
                message: milestoneMessage(for: connection, topic: milestone.followUpTopic)
            )
        }

        guard let heartbeatDate else { return nil }
        return Reminder(
            date: heartbeatDate,
            type: .heartbeat,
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

    private func milestoneMessage(for connection: Connection, topic: String?) -> String {
        // The follow-up invariant guarantees a topic alongside every date, but
        // rendering stays graceful for legacy records that predate the rule.
        if let topic, !topic.isEmpty {
            return "Hi, remember to ask \(connection.name) about \(topic)?"
        }
        return "Hi, remember to follow up with \(connection.name)?"
    }
}
