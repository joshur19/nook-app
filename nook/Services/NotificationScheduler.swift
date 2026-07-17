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

/// Translates `RhythmEngine` output into local notifications. The single
/// funnel for all scheduling — entirely local, no external services.
///
/// `refresh` is idempotent: it clears every pending Nook request and
/// re-schedules from scratch. Because the engine's dates are deterministic,
/// refreshing without data changes reproduces the same schedule.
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
    /// Guards against re-raising while the first explainer is still pending —
    /// refresh runs on every save and scene change, and the status stays
    /// `.notDetermined` until the user reaches the system prompt.
    @ObservationIgnored private var explainerOffered = false

    static let identifierPrefix = "nook.reminder."
    /// iOS keeps at most 64 pending local notifications per app; stay under
    /// it and prefer the soonest reminders.
    static let maxScheduled = 60
    /// Heartbeats and milestones fire mid-morning — a humane hour for
    /// "reach out" nudges.
    static let deliveryHour = 10
    /// Birthday banners land somewhere in the 8:00–11:59 morning window
    /// instead of a fixed hour — a minute derived per (connection, year), so
    /// the time varies without feeling scheduled.
    static let birthdayWindowStartHour = 8
    static let birthdayWindowMinutes = 4 * 60

    private static let logger = Logger(subsystem: "com.joshuarueck.nook", category: "notifications")

    private let center = UNUserNotificationCenter.current()

    /// Fetches the current connections and rewrites the pending queue.
    /// Fetching here (not taking a `@Query` snapshot) guarantees the schedule
    /// reflects the save that triggered the refresh.
    func refresh(context: ModelContext, settings: CircleSettings, now: Date = .now) async {
        let connections = (try? context.fetch(FetchDescriptor<Connection>())) ?? []
        await refresh(connections: connections, settings: settings, now: now)
    }

    /// Recomputes every connection's next reminder and rewrites the pending
    /// notification queue to match.
    func refresh(connections: [Connection], settings: CircleSettings, now: Date = .now) async {
        let engine = RhythmEngine(intervalDays: { settings.heartbeatDays(for: $0) })
        // Soonest-first before capping: when candidates exceed the iOS pending
        // limit, the near-term reminders survive and the far-out ones drop —
        // they'll be re-added by a later refresh as the horizon rolls forward.
        let reminders = connections
            .flatMap { connection in
                engine.reminders(for: connection, from: now).compactMap { reminder in
                    Self.fireDate(for: reminder, createdAt: connection.createdAt, now: now)
                        .map { (fireDate: $0, reminder: reminder) }
                }
            }
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(Self.maxScheduled)

        guard await ensureAuthorization(askingIsWorthIt: !reminders.isEmpty) else {
            Self.logger.info("Notifications not authorized; skipping schedule refresh")
            return
        }

        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        var scheduled = 0
        for (fireDate, reminder) in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.message
            content.sound = .default

            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: fireDate
            )
            let request = UNNotificationRequest(
                identifier: Self.identifierPrefix + UUID().uuidString,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await center.add(request)
                scheduled += 1
            } catch {
                Self.logger.error("Failed to schedule reminder: \(error.localizedDescription, privacy: .public)")
            }
        }

        Self.logger.info("Scheduled \(scheduled) reminder(s), replacing \(pending.count) pending")
    }

    /// Resolves when a reminder's notification fires, or `nil` when it should
    /// not be scheduled at all. Heartbeats and milestones roll an already-past
    /// slot forward; birthdays never do (see `birthdayDeliveryDate`).
    static func fireDate(
        for reminder: Reminder, createdAt: Date, now: Date, calendar: Calendar = .current
    ) -> Date? {
        switch reminder.type {
        case .birthday:
            return birthdayDeliveryDate(
                for: reminder.date, createdAt: createdAt, now: now, calendar: calendar
            )
        case .heartbeat, .milestone:
            return deliveryDate(for: reminder.date, now: now, calendar: calendar)
        }
    }

    /// A deterministic minute inside the 8:00–11:59 window on the birthday
    /// itself, seeded like the engine's fuzzy offsets (never `Hasher`, never a
    /// live RNG) so the slot holds across refreshes and launches. Returns
    /// `nil` once the slot has passed: "It's [Name]'s birthday today!" is only
    /// true on the day, and because refresh is stateless it can't know the
    /// banner already fired — rolling a passed slot to the next day is what
    /// once produced day-after duplicates.
    static func birthdayDeliveryDate(
        for target: Date, createdAt: Date, now: Date, calendar: Calendar = .current
    ) -> Date? {
        let day = calendar.startOfDay(for: target)
        let seed = createdAt.timeIntervalSinceReferenceDate.bitPattern
            ^ (day.timeIntervalSinceReferenceDate.bitPattern &* 0x9E37_79B9_7F4A_7C15)
        var generator = SeededRandomNumberGenerator(seed: seed)
        let minuteOffset = Int.random(in: 0..<birthdayWindowMinutes, using: &generator)
        guard let slot = calendar.date(
            bySettingHour: birthdayWindowStartHour + minuteOffset / 60,
            minute: minuteOffset % 60,
            second: 0,
            of: day
        ), slot > now else { return nil }
        return slot
    }

    /// Nudges land at `deliveryHour` on the target day; anything already due
    /// (overdue heartbeats included) lands at the next occurrence of that
    /// hour, so it still arrives instead of silently never firing.
    static func deliveryDate(for target: Date, now: Date, calendar: Calendar = .current) -> Date {
        let onTargetDay = calendar.date(
            bySettingHour: deliveryHour, minute: 0, second: 0, of: target
        ) ?? target
        if onTargetDay > now { return onTargetDay }

        let todaysSlot = calendar.date(
            bySettingHour: deliveryHour, minute: 0, second: 0, of: now
        ) ?? now
        if todaysSlot > now { return todaysSlot }
        return calendar.date(byAdding: .day, value: 1, to: todaysSlot) ?? todaysSlot
    }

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
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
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
