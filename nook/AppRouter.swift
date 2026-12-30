import Foundation
import Observation

/// Navigation requested from outside the UI — a tapped notification, a
/// heartbeat's "Log a moment", a `nook://` URL (the widgets, Shortcuts, Safari) or a Home Screen quick
/// action. A request is stored rather than fired because it can arrive before
/// any scene exists (a cold launch); `ContentView` consumes it once it's on
/// screen.
@Observable
final class AppRouter {
    enum Route: Equatable {
        /// The moment composer — for the connection with this
        /// `Connection.reminderKey`, or with the connection picker when `nil`.
        case newMoment(connectionKey: String?)
        case newConnection
        /// The page of the connection a tapped notification is about.
        case profile(connectionKey: String)
    }

    var pendingRoute: Route?
    /// Whether an open sheet holds something typed but not saved (see
    /// `guardsUnsavedEntry`). A route waits until it's saved or discarded
    /// instead of replacing the sheet, and the text with it.
    var hasUnsavedEntry = false
}

extension AppRouter.Route {
    /// Parses a `nook://` URL (spellings in `DeepLink`); `nil` for anything
    /// else. An empty `connection=` reads as no connection.
    init?(url: URL) {
        guard url.scheme?.lowercased() == DeepLink.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        switch components.host?.lowercased() {
        case DeepLink.newMomentHost:
            let key = components.queryItems?
                .first { $0.name == DeepLink.connectionQueryItem }?
                .value
            self = .newMoment(connectionKey: key?.isEmpty == false ? key : nil)
        case DeepLink.newConnectionHost:
            self = .newConnection
        default:
            return nil
        }
    }

    /// Home Screen quick action types, declared under
    /// `UIApplicationShortcutItems` in Info.plist.
    static let newMomentShortcutType = "com.joshuarueck.nook.new-moment"
    static let newConnectionShortcutType = "com.joshuarueck.nook.new-connection"

    init?(shortcutType: String) {
        switch shortcutType {
        case Self.newMomentShortcutType: self = .newMoment(connectionKey: nil)
        case Self.newConnectionShortcutType: self = .newConnection
        default: return nil
        }
    }
}
