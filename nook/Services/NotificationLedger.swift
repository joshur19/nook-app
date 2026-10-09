import Foundation

/// The notification scheduler's memory between refreshes, persisted in
/// `UserDefaults` (device-local, like `CircleSettings`).
///
/// Refresh rewrites the pending queue from scratch and on its own can't tell
/// whether a banner already fired — the blind spot that made overdue
/// heartbeats repeat every day. The ledger closes it: it remembers what the
/// last refresh handed to iOS, and an entry whose time has passed and that is
/// no longer pending must have been delivered. Deliveries become per-connection
/// `NudgeHistory`, which the rhythm engine uses to space the next nudge.
struct NotificationLedger: Codable, Equatable {
    struct Entry: Codable, Equatable {
        /// `Connection.reminderKey` of the connection the request is about.
        var connectionKey: String
        var type: Reminder.ReminderType
        var fireDate: Date
        var messageVariant: Int?
    }

    static let defaultsKey = "nook.notifications.ledger"

    /// What the last refresh scheduled, by request identifier.
    var scheduled: [String: Entry] = [:]
    /// The latest delivered nudge per connection, by `Connection.reminderKey`.
    var history: [String: NudgeHistory] = [:]

    /// Moves every scheduled entry that has fired — its time has passed and
    /// iOS no longer holds it — into `history`.
    mutating func recordDeliveries(pending: Set<String>, now: Date) {
        for (identifier, entry) in scheduled
        where entry.fireDate <= now && !pending.contains(identifier) {
            var record = history[entry.connectionKey]
                ?? NudgeHistory(lastNudgeAt: entry.fireDate)
            record.lastNudgeAt = max(record.lastNudgeAt, entry.fireDate)
            if entry.type == .heartbeat {
                record.lastHeartbeatVariant = entry.messageVariant
            }
            history[entry.connectionKey] = record
            scheduled[identifier] = nil
        }
    }

    /// Forgets connections that no longer exist (deleted ones).
    mutating func pruneHistory(keeping connectionKeys: Set<String>) {
        history = history.filter { connectionKeys.contains($0.key) }
    }

    // MARK: - Persistence

    static func load(from defaults: UserDefaults) -> NotificationLedger {
        guard let data = defaults.data(forKey: defaultsKey),
              let ledger = try? JSONDecoder().decode(NotificationLedger.self, from: data)
        else { return NotificationLedger() }
        return ledger
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
