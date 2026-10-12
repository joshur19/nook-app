import Foundation

/// How fresh the user's own copy of the journal is. Nook is local-only, so
/// the CSV export is the only copy that survives a lost phone or a deleted
/// app; this remembers when it last happened and decides when Home should
/// suggest a new one. A card, never a notification — the daily nudge budget
/// belongs to people.
///
/// Persisted in `UserDefaults` (injectable for tests), like `CircleSettings`.
@Observable
final class BackupStatus {
    /// The last successful CSV export; `nil` until there's been one.
    private(set) var lastExportAt: Date? {
        didSet { defaults.set(lastExportAt, forKey: Keys.lastExportAt) }
    }

    /// When Home's backup card was last waved away.
    private(set) var reminderDismissedAt: Date? {
        didSet { defaults.set(reminderDismissedAt, forKey: Keys.reminderDismissedAt) }
    }

    /// How long a backup may age — and the card stay dismissed — before
    /// Home suggests a fresh one.
    static let reminderIntervalDays = 30

    func recordExport(at date: Date = .now) {
        lastExportAt = date
    }

    func dismissReminder(at date: Date = .now) {
        reminderDismissedAt = date
    }

    /// Whether Home should show the backup card. Two conditions:
    /// - the journal holds something the last export doesn't: a moment dated
    ///   after it or a connection added after it (anything at all, if there
    ///   was never an export);
    /// - `reminderIntervalDays` have passed since that export (or since the
    ///   journal began, if there was none) and since the card was last
    ///   dismissed.
    ///
    /// Moments count by their own date, so one backdated to before the last
    /// export doesn't count as new.
    func isReminderDue(
        for connections: [Connection], now: Date = .now, calendar: Calendar = .current
    ) -> Bool {
        guard let journalStartedAt = connections.map(\.createdAt).min() else { return false }
        let lastAddedAt = connections
            .map { max($0.createdAt, $0.latestMoment?.date ?? .distantPast) }
            .max() ?? journalStartedAt
        if let lastExportAt, lastAddedAt <= lastExportAt { return false }

        let quietSince = max(lastExportAt ?? journalStartedAt, reminderDismissedAt ?? .distantPast)
        guard let dueAt = calendar.date(byAdding: .day, value: Self.reminderIntervalDays, to: quietSince)
        else { return false }
        return now >= dueAt
    }

    // MARK: - Init

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastExportAt = defaults.object(forKey: Keys.lastExportAt) as? Date
        reminderDismissedAt = defaults.object(forKey: Keys.reminderDismissedAt) as? Date
    }

    // MARK: - Persistence

    private enum Keys {
        static let lastExportAt = "nook.backup.lastExportAt"
        static let reminderDismissedAt = "nook.backup.reminderDismissedAt"
    }
}
