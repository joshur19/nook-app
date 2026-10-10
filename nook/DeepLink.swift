import Foundation

/// Nook's URL scheme. Compiled into the app *and* the widget extension, so
/// the URLs the widget launches and the parser that reads them
/// (`AppRouter.Route(url:)`) share one spelling:
///
/// - `nook://new-moment` — the composer, picking the connection there
/// - `nook://new-moment?connection=<Connection.reminderKey>` — the composer for that person
/// - `nook://new-connection` — the New Connection sheet
enum DeepLink {
    static let scheme = "nook"
    static let newMomentHost = "new-moment"
    static let newConnectionHost = "new-connection"
    static let connectionQueryItem = "connection"

    static let newMoment = URL(string: "\(scheme)://\(newMomentHost)")!
    static let newConnection = URL(string: "\(scheme)://\(newConnectionHost)")!
}
