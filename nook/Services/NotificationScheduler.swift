import Foundation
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
final class NotificationScheduler {
    static let identifierPrefix = "nook.reminder."
    /// iOS keeps at most 64 pending local notifications per app; stay under
    /// it and prefer the soonest reminders.
    static let maxScheduled = 60
    /// Reminders fire mid-morning — a humane hour for "reach out" nudges.
    static let deliveryHour = 10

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
            .flatMap { engine.reminders(for: $0, from: now) }
            .sorted { $0.date < $1.date }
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
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.message
            content.sound = .default

            let fireDate = Self.deliveryDate(for: reminder.date, now: now)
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

    /// Asks for permission only when there is actually something to say —
    /// the gentle, context-appropriate ask from the spec.
    private func ensureAuthorization(askingIsWorthIt: Bool) async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            guard askingIsWorthIt else { return false }
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return false
        }
    }
}
