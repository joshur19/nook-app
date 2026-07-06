import Foundation

/// Injectable clock so the rhythm engine (and previews/tests) can run
/// against a controlled "now" instead of the wall clock.
protocol DateProvider {
    var now: Date { get }
}

/// The real wall clock — the app's default.
struct SystemDateProvider: DateProvider {
    var now: Date { .now }
}

/// A frozen clock for tests and previews.
struct FixedDateProvider: DateProvider {
    var now: Date
}
