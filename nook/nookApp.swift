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
                .environment(appDelegate.backupStatus)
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
    let backupStatus = BackupStatus()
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
        SceneDelegate.router = router
        Self.styleNavigationTitles()
        return true
    }

    /// The large page titles ("Nook", "Settings"): the system's bold sans
    /// serif in green (serif is for people's names), nudged right so the
    /// letters line up with the cards below, whose round corners make their
    /// edge read further in than it is. SwiftUI has no modifier for either.
    private static func styleNavigationTitles() {
        let indent = NSMutableParagraphStyle()
        indent.firstLineHeadIndent = 6
        indent.headIndent = 6
        UINavigationBar.appearance().largeTitleTextAttributes = [
            .foregroundColor: UIColor(Color.nookForestGreen),
            .paragraphStyle: indent,
        ]
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Receives Home Screen quick actions, which iOS hands to the scene delegate
/// rather than the app's. SwiftUI still runs the scene (window, `onOpenURL`)
/// and forwards these calls here.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// SwiftUI instantiates this class itself, so it can't be handed the
    /// router; `AppDelegate` sets it at launch, before any scene connects.
    static var router: AppRouter?

    /// A cold launch from a quick action delivers it here…
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let shortcutItem = connectionOptions.shortcutItem {
            route(shortcutItem)
        }
    }

    /// …and one picked while Nook is running, here.
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(route(shortcutItem))
    }

    @discardableResult
    private func route(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard let route = AppRouter.Route(shortcutType: shortcutItem.type) else { return false }
        Self.router?.pendingRoute = route
        return true
    }
}
