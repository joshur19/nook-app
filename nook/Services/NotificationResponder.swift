import Foundation
import SwiftData
import UserNotifications
import os

/// The notification center's delegate: answers the heartbeat actions and
/// lets banners show while Nook is open.
///
/// "We've talked" is handled in the background — possibly right after iOS
/// launched Nook for it, with no scene and so no `ContentView` around — which
/// is why this lives at app level next to the model container and scheduler
/// (see `AppDelegate`).
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    private static let logger = Logger(subsystem: "com.joshuarueck.nook", category: "notifications")

    private let context: ModelContext
    private let settings: CircleSettings
    private let scheduler: NotificationScheduler
    private let router: AppRouter

    init(
        context: ModelContext,
        settings: CircleSettings,
        scheduler: NotificationScheduler,
        router: AppRouter
    ) {
        self.context = context
        self.settings = settings
        self.scheduler = scheduler
        self.router = router
        super.init()
    }

    // The delegate methods are nonisolated: iOS may call them off the main
    // thread, where a main-actor method would trip Swift's runtime isolation
    // check. And they take completion handlers rather than being `async`: the
    // async bridge calls UIKit's handler from a background thread, which UIKit
    // asserts against — the response handler must complete on the main thread.

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Banners show while Nook is open too: the delivery ledger counts
        // every fired request as a nudge the user saw, and silently swallowing
        // it in the foreground would make that untrue.
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionIdentifier = response.actionIdentifier
        let key = response.notification.request.content.userInfo[
            NotificationScheduler.connectionKeyUserInfoKey
        ] as? String
        // Not Sendable-annotated in the SDK; it's only ever called on main.
        nonisolated(unsafe) let completion = completionHandler
        Task { @MainActor in
            if let key {
                await handle(actionIdentifier: actionIdentifier, connectionKey: key)
            }
            completion()
        }
    }

    /// The testable core of `didReceive`.
    func handle(actionIdentifier: String, connectionKey: String, now: Date = .now) async {
        switch actionIdentifier {
        case NotificationScheduler.talkedActionIdentifier:
            guard let connection = context.connection(withReminderKey: connectionKey) else { return }
            connection.lastContactAt = now
            context.saveLoggingErrors()
            // The save's change signal only reaches a live ContentView; a
            // background launch has none, so re-sync the queue here.
            await scheduler.refresh(context: context, settings: settings, now: now)
            Self.logger.info("Recorded contact from a heartbeat action")
        case NotificationScheduler.logMomentActionIdentifier:
            router.pendingRoute = .newMoment(connectionKey: connectionKey)
        case UNNotificationDefaultActionIdentifier:
            // Tapping any banner lands on the person it's about.
            router.pendingRoute = .profile(connectionKey: connectionKey)
        default:
            break
        }
    }
}
