//
//  nookApp.swift
//  nook
//
//  Created by Joshua Rück on 05.03.26.
//

import SwiftUI
import SwiftData
import UserNotifications

@main
struct NookApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
                .environment(appDelegate.circleSettings)
                .environment(appDelegate.scheduler)
                .environment(appDelegate.router)
        }
        .modelContainer(appDelegate.container)
    }
}

/// UIKit's half of launch, for what SwiftUI's `App` can't guarantee: a
/// notification-center delegate in place before launch finishes. iOS hands a
/// background "We've talked" to it with no scene, and so no `ContentView`,
/// around — which is also why the app-wide objects (store, settings,
/// scheduler, router) live here rather than in view state.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// The same default on-disk store `.modelContainer(for:)` used to create.
    let container: ModelContainer = {
        do {
            return try ModelContainer(for: Connection.self, Moment.self)
        } catch {
            fatalError("Couldn't open the journal store: \(error)")
        }
    }()
    let circleSettings = CircleSettings()
    let scheduler = NotificationScheduler()
    let router = AppRouter()
    /// Held strongly here: the notification center keeps its delegate weakly.
    private var notificationResponder: NotificationResponder?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let responder = NotificationResponder(
            context: container.mainContext,
            settings: circleSettings,
            scheduler: scheduler,
            router: router
        )
        notificationResponder = responder
        let center = UNUserNotificationCenter.current()
        center.delegate = responder
        center.setNotificationCategories(NotificationScheduler.notificationCategories)
        return true
    }
}
