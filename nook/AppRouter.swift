import Observation

/// Navigation requested from outside the UI — a heartbeat's "Log a moment"
/// action today; deep links and Home Screen quick actions belong here too.
/// A request is stored rather than fired because it can arrive before any
/// scene exists (a cold launch from a notification); `ContentView` consumes
/// it once it's on screen.
@Observable
final class AppRouter {
    enum Route: Equatable {
        /// The moment composer for the connection with this `Connection.reminderKey`.
        case newMoment(connectionKey: String)
    }

    var pendingRoute: Route?
}
