import Foundation

/// The engine's answer to "when should I nudge the user about this person?".
struct Reminder: Equatable {
    enum ReminderType: String, Codable {
        case milestone
        case heartbeat
        case birthday
    }

    var date: Date
    var type: ReminderType
    var title: String
    var message: String
    /// Which heartbeat phrasing `message` uses (`nil` for other types) — the
    /// scheduler records it on delivery so the next heartbeat can differ.
    var messageVariant: Int? = nil
}

/// The latest nudge actually delivered for a connection, as recorded by the
/// notification scheduler's delivery ledger and fed back into the engine.
struct NudgeHistory: Codable, Equatable {
    /// When the most recent notification about this connection fired — any
    /// type: a birthday or follow-up banner is a nudge to get in touch too.
    var lastNudgeAt: Date
    /// The phrasing of the most recent delivered heartbeat, if any.
    var lastHeartbeatVariant: Int?
}

/// Computes when a connection deserves a nudge. Pure computation — no
/// notifications, no persistence, no SwiftUI (`NotificationScheduler` turns
/// the output into local notifications).
///
/// Three kinds of nudges:
/// - **Heartbeats:** recurring, at the per-circle cadence resolved via
///   `intervalDays` (user-customizable in Settings; `nil` means off, the
///   inner circle's default and how the app-wide mute is passed in) with a
///   fuzzy ±3-day offset so reminders don't feel mechanical. A connection
///   with `nudgesMuted` gets none either.
/// - **Milestones:** one-time follow-ups a moment carries (`followUpDate`),
///   all of them, those due on the same day sharing one reminder. A heartbeat
///   due on or after the first one's day is redundant and dropped.
/// - **Birthdays:** the next occurrence of `connection.birthday`, independent
///   of the heartbeat/milestone pick — except a heartbeat landing on the
///   birthday itself is dropped as redundant. Only month and day matter
///   here; a known `birthYear` just puts the age into the banner.
///
/// The heartbeat anchors to `lastInteractionDate`, so logging a moment (or a
/// "We've talked") resets the interval — and because anchors differ per
/// connection, a circle's reminders spread out instead of all firing
/// together. The fuzzy offset is derived deterministically from stable bits
/// of (createdAt, anchor), never drawn from a live RNG, so a nudge date holds
/// across recomputations *and* app launches until a new interaction moves
/// the anchor.
///
/// A nudge that was delivered but not followed by an interaction (as far as
/// Nook knows — people talk without logging it) starts the interval over: the
/// next heartbeat waits a full cadence from that delivery. Coming back sooner
/// turned one swipe on a yearly friend into a monthly nudge.
struct RhythmEngine {
    /// Fuzzy adjustment applied to each circle's cadence.
    static let fuzzRange: ClosedRange<Int> = -3...3
    /// How many heartbeat phrasings rotate (see `heartbeatMessage`).
    static let heartbeatMessageCount = 3

    private let dateProvider: any DateProvider
    private let calendar: Calendar
    /// Resolves the heartbeat cadence for a circle; `nil` = manual only.
    private let intervalDays: (Circle) -> Int?
    /// The latest delivered nudge per connection (the scheduler's ledger).
    private let nudgeHistory: (Connection) -> NudgeHistory?

    init(
        dateProvider: any DateProvider = SystemDateProvider(),
        calendar: Calendar = .current,
        intervalDays: @escaping (Circle) -> Int? = { $0.baseDaysBetweenHeartbeats },
        nudgeHistory: @escaping (Connection) -> NudgeHistory? = { _ in nil }
    ) {
        self.dateProvider = dateProvider
        self.calendar = calendar
        self.intervalDays = intervalDays
        self.nudgeHistory = nudgeHistory
    }

    // MARK: - Core API

    /// The recurring nudge target: last interaction plus the circle's fuzzy
    /// cadence. `nil` when the circle's nudges are off or the connection is
    /// muted. The result may lie in the past — that reads as "overdue", not
    /// "never".
    ///
    /// If a nudge was delivered after the last interaction, the target moves
    /// to a full cadence after that delivery — never earlier than the regular
    /// target. Without this, an overdue heartbeat stayed overdue after firing
    /// and was re-sent every day until a moment was logged.
    func nextHeartbeat(for connection: Connection, from now: Date) -> Date? {
        guard !connection.nudgesMuted, let baseDays = intervalDays(connection.circle) else {
            return nil
        }
        let anchor = connection.lastInteractionDate
        let interval = baseDays + fuzzyOffset(for: connection, anchor: anchor)
        guard let regular = calendar.date(byAdding: .day, value: interval, to: anchor) else {
            return nil
        }

        guard let lastNudge = nudgeHistory(connection)?.lastNudgeAt,
              lastNudge > anchor,
              let renudge = calendar.date(byAdding: .day, value: baseDays, to: lastNudge)
        else { return regular }
        return max(regular, renudge)
    }

    /// The moment carrying the earliest follow-up from today on. Day-based on
    /// purpose: `followUpDate` carries the time of day the moment was written,
    /// and comparing against the exact instant used to drop a follow-up from
    /// the schedule partway through its own day.
    func nextMilestone(for connection: Connection, from now: Date) -> Moment? {
        connection.nextPlannedFollowUp(after: calendar.startOfDay(for: now))
    }

    /// The next occurrence of the connection's birthday (month and day), today
    /// included. `nil` when no birthday is set. Feb 29 resolves to Mar 1 in
    /// non-leap years via the `.nextTime` matching policy.
    func nextBirthday(for connection: Connection, from now: Date) -> Date? {
        guard let birthday = connection.birthday else { return nil }
        let (month, day) = BirthdayDate.monthDay(of: birthday)
        // `nextDate` searches strictly after its argument; back up past
        // midnight so a birthday today still counts as upcoming.
        let searchStart = calendar.startOfDay(for: now).addingTimeInterval(-1)
        return BirthdayDate.gregorian(like: calendar).nextDate(
            after: searchStart, matching: DateComponents(month: month, day: day), matchingPolicy: .nextTime
        )
    }

    /// Everything to schedule for a connection: its follow-ups, its birthday,
    /// and its heartbeat unless one of those makes it redundant.
    ///
    /// Every planned follow-up is included, not just the next: the queue is
    /// only rewritten when Nook runs, so a later one left out would never
    /// fire unless the app happened to be opened in between.
    ///
    /// The first follow-up covers the period up to it: a heartbeat due on or after the
    /// follow-up's day is dropped (an overdue heartbeat counts as due today),
    /// while one due earlier is kept alongside it. The follow-up itself is
    /// always kept — when only the single pick was scheduled, an overdue
    /// heartbeat outranked every future follow-up, and its banner never came.
    /// A heartbeat landing on the birthday itself is dropped too — one nudge
    /// that day is enough, and the birthday is the better one. A follow-up
    /// survives that collision; its topic is concrete.
    func reminders(for connection: Connection, from now: Date) -> [Reminder] {
        let birthday = nextBirthday(for: connection, from: now).map { date in
            // Title only — an empty body renders as a single-line notification.
            Reminder(
                date: date,
                type: .birthday,
                title: Self.birthdayTitle(
                    name: connection.name, turning: connection.age(at: date, calendar: calendar)
                ),
                message: ""
            )
        }
        let followUps = milestoneReminders(for: connection, from: now)
        var heartbeat = heartbeatReminder(for: connection, from: now)

        if let pending = heartbeat, let followUp = followUps.first,
           !heartbeatPrecedes(pending, followUp, from: now) {
            heartbeat = nil
        }
        if let pending = heartbeat, let birthday,
           calendar.isDate(pending.date, inSameDayAs: birthday.date) {
            heartbeat = nil
        }
        return [heartbeat].compactMap { $0 } + followUps + [birthday].compactMap { $0 }
    }

    /// The single nudge that comes first: the follow-up wins whenever it falls
    /// on or before the heartbeat's day (or when there is no heartbeat at all).
    func nextReminder(for connection: Connection, from now: Date) -> Reminder? {
        let heartbeat = heartbeatReminder(for: connection, from: now)
        guard let followUp = milestoneReminders(for: connection, from: now).first else { return heartbeat }
        guard let heartbeat, heartbeatPrecedes(heartbeat, followUp, from: now) else {
            return followUp
        }
        return heartbeat
    }

    /// One reminder per day that has follow-ups, soonest first; topics due the
    /// same day share it, a line each.
    private func milestoneReminders(for connection: Connection, from now: Date) -> [Reminder] {
        let planned = connection.plannedFollowUps(after: calendar.startOfDay(for: now))
        let byDay = Dictionary(grouping: planned) { calendar.startOfDay(for: $0.followUpDate ?? now) }
        return byDay.sorted { $0.key < $1.key }.map { day, moments in
            Reminder(
                date: moments.first?.followUpDate ?? day,
                type: .milestone,
                title: "Follow up with \(connection.name)",
                message: milestoneBody(topics: moments.compactMap(\.followUpTopic))
            )
        }
    }

    private func heartbeatReminder(for connection: Connection, from now: Date) -> Reminder? {
        guard let date = nextHeartbeat(for: connection, from: now) else { return nil }
        let variant = heartbeatVariant(for: connection, target: date)
        return Reminder(
            date: date,
            type: .heartbeat,
            title: "Nook",
            message: Self.heartbeatMessage(variant: variant, name: connection.name),
            messageVariant: variant
        )
    }

    /// Whether the heartbeat is due on a day strictly before the follow-up's;
    /// an overdue heartbeat counts as due today.
    private func heartbeatPrecedes(_ heartbeat: Reminder, _ followUp: Reminder, from now: Date) -> Bool {
        let heartbeatDay = max(calendar.startOfDay(for: heartbeat.date), calendar.startOfDay(for: now))
        return heartbeatDay < calendar.startOfDay(for: followUp.date)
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
        var generator = SeededRandomNumberGenerator(connection.createdAt, anchor)
        return Int.random(in: Self.fuzzRange, using: &generator)
    }

    // MARK: - Messages

    /// The rotating heartbeat bodies. Deliberately tentative ("might"): Nook
    /// can't know whether you've talked without logging it, so nothing here
    /// claims "it's been a while".
    static func heartbeatMessage(variant: Int, name: String) -> String {
        switch variant {
        case 1: return "\(name) might be glad to hear from you."
        case 2: return "A small message might make \(name)'s day."
        default: return "It might be a nice time to reach out to \(name)."
        }
    }

    /// "Maya turns 36 today!" when the birth year is known, else the plain
    /// greeting. An age below 1 means the year is wrong or it's the birth
    /// itself — nothing to celebrate in a banner.
    static func birthdayTitle(name: String, turning age: Int?) -> String {
        guard let age, age > 0 else { return "It's \(name)'s birthday today!" }
        return "\(name) turns \(age) today!"
    }

    /// Picks the phrasing per (connection, target day) — stable across
    /// refreshes — stepping past the variant of the last delivered heartbeat
    /// so the same words never arrive twice in a row.
    private func heartbeatVariant(for connection: Connection, target: Date) -> Int {
        var generator = SeededRandomNumberGenerator(
            connection.createdAt, calendar.startOfDay(for: target), salt: 0x6D65_7373_6167_6573
        )
        let variant = Int.random(in: 0..<Self.heartbeatMessageCount, using: &generator)
        guard variant == nudgeHistory(connection)?.lastHeartbeatVariant else { return variant }
        return (variant + 1) % Self.heartbeatMessageCount
    }

    /// The user's note is shown verbatim rather than embedded in a sentence —
    /// notes are often full questions (possibly not in English), and grafting
    /// them into a template produces garbled phrasing.
    private func milestoneBody(topics: [String]) -> String {
        // The follow-up invariant guarantees a topic alongside every date, but
        // rendering stays graceful for legacy records that predate the rule.
        let named = topics.filter { !$0.isEmpty }
        return named.isEmpty ? "You planned to check in around now." : named.joined(separator: "\n")
    }
}
