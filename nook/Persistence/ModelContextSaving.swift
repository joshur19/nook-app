import Foundation
import SwiftData
import os

extension ModelContext {
    private static let logger = Logger(subsystem: "com.joshuarueck.nook", category: "persistence")

    /// Saves the context, logging failures instead of silently discarding them.
    /// Returns whether it worked: sheets holding something the user just wrote
    /// stay open and say so when it didn't.
    @discardableResult
    func saveLoggingErrors() -> Bool {
        do {
            try save()
            // Every explicit save funnels through here, making it the one
            // reliable "reminder inputs may have moved" signal for the
            // notification scheduler.
            NotificationCenter.default.post(name: .nookReminderInputsDidChange, object: nil)
            return true
        } catch {
            Self.logger.error("SwiftData save failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Deletes a connection together with its moments. The schema's cascade
    /// rule should handle this, but on iOS 17 it silently skips moments whose
    /// relationship hasn't been faulted in — so all connection deletions go
    /// through this explicit cascade instead.
    func deleteWithMoments(_ connection: Connection) {
        for moment in connection.moments {
            delete(moment)
        }
        delete(connection)
    }
}
