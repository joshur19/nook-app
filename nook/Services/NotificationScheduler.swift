import Foundation
import Observation
import SwiftData
import UserNotifications
import os

extension Notification.Name {
    /// Posted whenever data or settings that feed reminders change
    /// (any explicit SwiftData save, or a cadence change in Settings).
    static let nookReminderInputsDidChange = Notification.Name("nook.reminderInputsDidChange")
}

extension Connection {
    /// Stable per-connection key for notification identifiers and the
    /// delivery ledger: the raw bit pattern of `createdAt`, which never
    /// changes after creation (unlike the name) and exists before the first
    /// save (unlike a permanent `persistentModelID`). Device-local by nature —
    /// the ledger it indexes doesn't travel with CSV backups.
    var reminderKey: String {
        String(createdAt.timeIntervalSinceReferenceDate.bitPattern, radix: 16)
    }
}

extension ModelContext {
    /// The connection a notification is about, if it still exists. Filtered
    /// in memory: `reminderKey` is derived, so no store predicate can see it.
    func connection(withReminderKey key: String) -> Connection? {
        (try? fetch(FetchDescriptor<Connection>()))?.first { $0.reminderKey == key }
    }
}

/// The slice of `UNUserNotificationCenter` the scheduler uses — a seam so
/// tests can drive `refresh` end-to-end against an in-memory fake.
protocol NotificationCenterClient {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func pendingRequestIdentifiers() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingRequests(withIdentifiers identifiers: [String])
}

struct SystemNotificationCenter: NotificationCenterClient {
    private var center: UNUserNotificationCenter { .current() }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func pendingRequestIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

/// Translates `RhythmEngine` output into local notifications. The single
/// funnel for all scheduling — entirely local, no external services.
///
/// `refresh` is idempotent: it clears every pending Nook request and
/// re-schedules from scratch. Because the engine's dates are deterministic,
/// refreshing without data changes reproduces the same schedule. Requests
/// carry stable identifiers (connection + type, plus the day for follow-ups), and refreshes never overlap
/// — overlapping refreshes once both cleared the queue before either added,
/// then both added their full set (the same name twice in one day).
///
/// Delivery rules: birthdays and follow-ups fire on their own day; check-in
/// heartbeats are budgeted to **one per day**, never on a day that already
/// has a birthday, follow-up or delivered nudge. Heartbeats honor the mutes
/// (app-wide switch, circle set to Off, muted connection); birthdays and
/// follow-ups ignore them. A delivery ledger (`NotificationLedger`) records
/// what fired, so an ignored heartbeat waits before coming back instead of
/// repeating daily.
///
/// Notifications are best-effort by design — iOS may throttle them and the
/// user may decline permission. The app must stay fully useful without them,
/// so refresh failures are logged, never surfaced as errors.
@Observable
final class NotificationScheduler {
    /// Raised instead of the bare system permission dialog: ContentView binds
    /// an alert to it that explains *why* Nook notifies (reminders are the
    /// app's core function, not marketing) before the system prompt appears.
    /// Because every ask funnels through `ensureAuthorization`, the explainer
    /// precedes the prompt no matter which flow triggered it.
    var isPermissionExplainerPresented = false
    /// Whether the user has turned Nook's notifications off in iOS. Settings
    /// says so: its own switch would otherwise read as on while nothing can
    /// arrive. Kept current by `refresh`, which runs on every return to Nook.
    private(set) var isBlockedBySystem = false
    /// Guards against re-raising while the first explainer is still pending —
    /// refresh runs on every save and scene change, and the status stays
    /// `.notDetermined` until the user reaches the system prompt.
    @ObservationIgnored private var explainerOffered = false
    /// Refresh serialization: a request arriving mid-refresh only flags that
    /// another pass is needed, and the running refresh loops once more.
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var needsAnotherRefresh = false

    static let identifierPrefix = "nook.reminder."
    /// `userInfo` key carrying `Connection.reminderKey`, so a notification
    /// response can find the connection it's about.
    nonisolated static let connectionKeyUserInfoKey = "connectionKey"

    // MARK: Heartbeat actions

    /// Heartbeats offer two answers right on the banner: "We've talked"
    /// (handled in the background — contact Nook can't otherwise know about)
    /// and "Log a moment" (opens the composer for that person).
    static let heartbeatCategoryIdentifier = "nook.heartbeat"
    static let talkedActionIdentifier = "nook.action.talked"
    static let logMomentActionIdentifier = "nook.action.logMoment"

    /// Registered once at launch (`AppDelegate`), before any banner can show.
    static var notificationCategories: Set<UNNotificationCategory> {
        let talked = UNNotificationAction(
            identifier: talkedActionIdentifier,
            title: "We've talked",
            options: [],
            icon: UNNotificationActionIcon(systemImageName: "checkmark.bubble")
        )
        let logMoment = UNNotificationAction(
            identifier: logMomentActionIdentifier,
            title: "Log a moment",
            options: [.foreground],
            icon: UNNotificationActionIcon(systemImageName: "plus.bubble")
        )
        return [UNNotificationCategory(
            identifier: heartbeatCategoryIdentifier,
            actions: [talked, logMoment],
            intentIdentifiers: []
        )]
    }

    /// iOS keeps at most 64 pending local notifications per app; stay under
    /// it and prefer the soonest reminders.
    static let maxScheduled = 60
    /// Heartbeats and follow-ups land at a minute derived per (connection,
    /// day) inside 09:30–18:59, weekends included — varied, never on the dot,
    /// so Nook doesn't become a clock.
    static let nudgeWindowStartMinute = 9 * 60 + 30
    static let nudgeWindowMinutes = 19 * 60 - nudgeWindowStartMinute
    /// Birthday banners land somewhere in the 8:00–11:59 morning window
    /// instead of a fixed hour — a minute derived per (connection, year), so
    /// the time varies without feeling scheduled.
    static let birthdayWindowStartHour = 8
    static let birthdayWindowMinutes = 4 * 60

    /// Decorrelates the nudge-window draw from the birthday draw, which is
    /// seeded from the same (createdAt, day) pair.
    private static let nudgeSlotSalt: UInt64 = 0x6E75_6467_6573_6C6F

    private static let logger = Logger(subsystem: "com.joshuarueck.nook", category: "notifications")

    private let center: any NotificationCenterClient
    /// Where the delivery ledger lives; injectable so tests stay isolated.
    private let defaults: UserDefaults

    init(
        center: any NotificationCenterClient = SystemNotificationCenter(),
        defaults: UserDefaults = .standard
    ) {
        self.center = center
        self.defaults = defaults
    }

    /// One notification the scheduler intends to hand to iOS.
    struct PlannedNotification: Equatable {
        var identifier: String
        var connectionKey: String
        var fireDate: Date
        var reminder: Reminder
    }

    // MARK: - Refresh

    /// Fetches the current connections and rewrites the pending queue.
    /// Fetching here (not taking a `@Query` snapshot) guarantees the schedule
    /// reflects the save that triggered the refresh.
    func refresh(context: ModelContext, settings: CircleSettings, now: Date? = nil) async {
        await refresh(settings: settings, now: now) {
            (try? context.fetch(FetchDescriptor<Connection>())) ?? []
        }
    }

    /// Serialized and coalesced: launch, scene changes and saves fire in
    /// bursts, so a request arriving while a refresh is running returns at
    /// once and the running refresh does one more pass afterwards (with a
    /// fresh fetch), covering it.
    func refresh(
        settings: CircleSettings,
        now: Date? = nil,
        connections: () -> [Connection]
    ) async {
        guard !isRefreshing else {
            needsAnotherRefresh = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }

        repeat {
            needsAnotherRefresh = false
            await performRefresh(connections: connections(), settings: settings, now: now ?? .now)
        } while needsAnotherRefresh
    }

    private func performRefresh(connections: [Connection], settings: CircleSettings, now: Date) async {
        let pending = await center.pendingRequestIdentifiers()
            .filter { $0.hasPrefix(Self.identifierPrefix) }

        var ledger = NotificationLedger.load(from: defaults)
        ledger.recordDeliveries(pending: Set(pending), now: now)
        ledger.pruneHistory(keeping: Set(connections.map(\.reminderKey)))

        let plan = Self.plan(
            for: connections,
            history: ledger.history,
            intervalDays: { settings.effectiveHeartbeatDays(for: $0) },
            now: now
        )

        guard await ensureAuthorization(askingIsWorthIt: !plan.isEmpty) else {
            ledger.save(to: defaults)
            Self.logger.info("Notifications not authorized; skipping schedule refresh")
            return
        }

        center.removePendingRequests(withIdentifiers: pending)
        ledger.scheduled = [:]

        for item in plan {
            let content = UNMutableNotificationContent()
            content.title = item.reminder.title
            content.body = item.reminder.message
            content.sound = .default
            content.userInfo = [Self.connectionKeyUserInfoKey: item.connectionKey]
            if item.reminder.type == .heartbeat {
                content.categoryIdentifier = Self.heartbeatCategoryIdentifier
            }

            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: item.fireDate
            )
            let request = UNNotificationRequest(
                identifier: item.identifier,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await center.add(request)
                ledger.scheduled[item.identifier] = NotificationLedger.Entry(
                    connectionKey: item.connectionKey,
                    type: item.reminder.type,
                    fireDate: item.fireDate,
                    messageVariant: item.reminder.messageVariant
                )
            } catch {
                Self.logger.error("Failed to schedule reminder: \(error.localizedDescription, privacy: .public)")
            }
        }

        ledger.save(to: defaults)
        Self.logger.info("Scheduled \(ledger.scheduled.count) reminder(s), replacing \(pending.count) pending")
    }

    // MARK: - Planning

    /// The full schedule for `connections` at `now` — pure, so the delivery
    /// rules are unit-testable without touching `UNUserNotificationCenter`.
    ///
    /// Birthdays and follow-ups are pinned to their day; their slot is dropped
    /// once it has passed (refresh can't re-fire a banner that already went
    /// out). Heartbeats then take one day each, most overdue first: the first
    /// day at or after the target that holds no other nudge and whose slot is
    /// still ahead — or none, once pushed onto its own connection's follow-up
    /// day. Soonest-first, capped at `maxScheduled`; far-out ones
    /// return as later refreshes roll the horizon forward.
    static func plan(
        for connections: [Connection],
        history: [String: NudgeHistory],
        intervalDays: @escaping (Circle) -> Int? = { $0.baseDaysBetweenHeartbeats },
        now: Date,
        calendar: Calendar = .current
    ) -> [PlannedNotification] {
        let engine = RhythmEngine(
            calendar: calendar,
            intervalDays: intervalDays,
            nudgeHistory: { history[$0.reminderKey] }
        )
        let today = calendar.startOfDay(for: now)

        var planned: [PlannedNotification] = []
        var heartbeats: [(connection: Connection, reminder: Reminder)] = []
        // Days that can't take a heartbeat. Birthday and follow-up days block
        // even after their banner fired (the engine keeps them as candidates
        // all day), and a nudge delivered earlier today uses today up.
        var occupiedDays: Set<Date> = []
        // A heartbeat must land before its own connection's follow-up (the
        // engine's rule); the budget may push it there, and then it's dropped.
        var followUpDays: [String: Date] = [:]
        if history.values.contains(where: { calendar.isDate($0.lastNudgeAt, inSameDayAs: now) }) {
            occupiedDays.insert(today)
        }

        func entry(_ reminder: Reminder, for connection: Connection, at fireDate: Date) -> PlannedNotification {
            PlannedNotification(
                identifier: reminder.type == .milestone
                    ? followUpIdentifier(for: connection, on: reminder.date, calendar: calendar)
                    : identifier(for: connection, type: reminder.type),
                connectionKey: connection.reminderKey,
                fireDate: fireDate,
                reminder: reminder
            )
        }

        for connection in connections {
            for reminder in engine.reminders(for: connection, from: now) {
                switch reminder.type {
                case .heartbeat:
                    heartbeats.append((connection, reminder))
                case .birthday:
                    occupiedDays.insert(calendar.startOfDay(for: reminder.date))
                    if let fireDate = birthdayDeliveryDate(
                        for: reminder.date, createdAt: connection.createdAt, now: now, calendar: calendar
                    ) {
                        planned.append(entry(reminder, for: connection, at: fireDate))
                    }
                case .milestone:
                    occupiedDays.insert(calendar.startOfDay(for: reminder.date))
                    // Soonest first: the first one is what a heartbeat must precede.
                    if followUpDays[connection.reminderKey] == nil {
                        followUpDays[connection.reminderKey] = calendar.startOfDay(for: reminder.date)
                    }
                    let fireDate = nudgeDeliveryDate(
                        on: reminder.date, createdAt: connection.createdAt, calendar: calendar
                    )
                    if fireDate > now {
                        planned.append(entry(reminder, for: connection, at: fireDate))
                    }
                }
            }
        }

        let byUrgency = heartbeats.sorted {
            ($0.reminder.date, $0.connection.reminderKey) < ($1.reminder.date, $1.connection.reminderKey)
        }
        for (connection, reminder) in byUrgency {
            let followUpDay = followUpDays[connection.reminderKey] ?? .distantFuture
            var day = max(calendar.startOfDay(for: reminder.date), today)
            while day < followUpDay {
                if !occupiedDays.contains(day) {
                    let slot = nudgeDeliveryDate(on: day, createdAt: connection.createdAt, calendar: calendar)
                    if slot > now {
                        planned.append(entry(reminder, for: connection, at: slot))
                        occupiedDays.insert(day)
                        break
                    }
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }

        return Array(planned.sorted { $0.fireDate < $1.fireDate }.prefix(maxScheduled))
    }

    /// One request per (connection, type); follow-ups add their day
    /// (`followUpIdentifier`) — re-adding replaces rather than
    /// piling up, and the ledger can recognize what it scheduled before.
    static func identifier(for connection: Connection, type: Reminder.ReminderType) -> String {
        identifierPrefix + connection.reminderKey + "." + type.rawValue
    }

    /// Follow-ups get one request per day they're due: a connection can have
    /// several waiting at once.
    static func followUpIdentifier(
        for connection: Connection, on date: Date, calendar: Calendar = .current
    ) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return identifier(for: connection, type: .milestone)
            + ".\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
    }

    /// A deterministic minute inside the 09:30–18:59 nudge window on
    /// `target`'s day, seeded from (createdAt, day) bit patterns like the
    /// engine's fuzzy offsets (never `Hasher`, never a live RNG), so the slot
    /// holds across refreshes and launches while varying per connection and day.
    static func nudgeDeliveryDate(on target: Date, createdAt: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: target)
        var generator = SeededRandomNumberGenerator(createdAt, day, salt: nudgeSlotSalt)
        let minute = nudgeWindowStartMinute + Int.random(in: 0..<nudgeWindowMinutes, using: &generator)
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) ?? day
    }

    /// A deterministic minute inside the 8:00–11:59 window on the birthday
    /// itself, seeded like the engine's fuzzy offsets (never `Hasher`, never a
    /// live RNG) so the slot holds across refreshes and launches. Returns
    /// `nil` once the slot has passed: "It's [Name]'s birthday today!" is only
    /// true on the day, and a passed slot may already have fired — rolling it
    /// to the next day is what once produced day-after duplicates.
    static func birthdayDeliveryDate(
        for target: Date, createdAt: Date, now: Date, calendar: Calendar = .current
    ) -> Date? {
        let day = calendar.startOfDay(for: target)
        var generator = SeededRandomNumberGenerator(createdAt, day)
        let minuteOffset = Int.random(in: 0..<birthdayWindowMinutes, using: &generator)
        guard let slot = calendar.date(
            bySettingHour: birthdayWindowStartHour + minuteOffset / 60,
            minute: minuteOffset % 60,
            second: 0,
            of: day
        ), slot > now else { return nil }
        return slot
    }

    // MARK: - Permission

    /// Called when the explainer is dismissed: raises the system prompt — the
    /// single real decision point — and on grant schedules right away instead
    /// of waiting for the next refresh trigger. A denial is iOS's to remember;
    /// the status leaves `.notDetermined` either way, so the explainer never
    /// returns.
    func requestPermission(context: ModelContext, settings: CircleSettings) async {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        await refresh(context: context, settings: settings)
    }

    /// Asks for permission only when there is actually something to say —
    /// the gentle, context-appropriate ask from the spec. And never the bare
    /// system dialog: an undetermined status raises the in-app explainer
    /// first; dismissing it runs the real request (`requestPermission`).
    /// This refresh returns unscheduled either way.
    private func ensureAuthorization(askingIsWorthIt: Bool) async -> Bool {
        let status = await center.authorizationStatus()
        if isBlockedBySystem != (status == .denied) { isBlockedBySystem = status == .denied }
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            guard askingIsWorthIt else { return false }
            if !explainerOffered {
                explainerOffered = true
                isPermissionExplainerPresented = true
            }
            return false
        default:
            return false
        }
    }
}
