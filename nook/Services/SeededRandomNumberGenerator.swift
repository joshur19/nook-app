import Foundation

/// Deterministic SplitMix64 generator. Seeding it makes the rhythm engine's
/// fuzzy offsets reproducible in tests and previews.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    /// Seeds from the raw bit patterns of two dates — stable across app
    /// launches, unlike `Hasher`, whose per-process seed would re-roll every
    /// derived date. `salt` decorrelates independent draws made from the same
    /// pair of dates (e.g. a delivery minute and a message variant).
    init(_ first: Date, _ second: Date, salt: UInt64 = 0) {
        self.init(seed: first.timeIntervalSinceReferenceDate.bitPattern
            ^ (second.timeIntervalSinceReferenceDate.bitPattern &* 0x9E37_79B9_7F4A_7C15)
            ^ salt)
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
