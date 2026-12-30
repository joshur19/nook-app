import Testing
import Foundation
import SwiftData
import SwiftUI
import UserNotifications
@testable import nook

// MARK: - Helpers

/// One shared in-memory container for the whole test run. Spinning up a fresh
/// `ModelContainer` per test trips SwiftData-internal assertions on iOS 17
/// when containers for the same schema are created repeatedly in one process,
/// so tests share this container and wipe its contents instead.
@MainActor
private enum TestStore {
    static let container: ModelContainer = {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        return try! ModelContainer(
            for: Connection.self,
            Moment.self,
            configurations: configuration
        )
    }()

    /// Returns the shared main context with all previous data removed.
    /// Deletes object-by-object; batch `delete(model:)` violates the
    /// relationship's nullify trigger on this store.
    static func freshContext() throws -> ModelContext {
        let context = container.mainContext
        for moment in try context.fetch(FetchDescriptor<Moment>()) {
            context.delete(moment)
        }
        for connection in try context.fetch(FetchDescriptor<Connection>()) {
            context.delete(connection)
        }
        try context.save()
        return context
    }
}

/// Gives each test in a suite exclusive use of `TestStore`. Swift Testing
/// runs tests concurrently when parallel testing is on (Xcode's default).
/// Main-actor isolation keeps synchronous tests from overlapping, but an async
/// test suspends mid-way, and another test's `freshContext()` would wipe the
/// models it still holds (a SwiftData assertion crashes the host).
private struct SharedStoreTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    /// Per test case only. Scoping a whole suite would deadlock: its own
    /// tests would then wait for the lock the suite holds.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        testCase == nil ? nil : self
    }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        try await SharedStoreLock.shared.run(function)
    }
}

extension Trait where Self == SharedStoreTrait {
    /// For suites whose tests use `TestStore`.
    static var sharedStore: Self { Self() }
}

/// A FIFO async mutex: one store-backed test at a time.
private actor SharedStoreLock {
    static let shared = SharedStoreLock()

    private var isHeld = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func run(_ body: @concurrent @Sendable () async throws -> Void) async throws {
        if isHeld {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            isHeld = true
        }
        defer {
            if waiters.isEmpty { isHeld = false } else { waiters.removeFirst().resume() }
        }
        try await body()
    }
}

private func days(_ count: Double) -> TimeInterval {
    count * 24 * 60 * 60
}

// MARK: - Model persistence

@MainActor
@Suite(.sharedStore)
struct ConnectionPersistenceTests {

    @Test func savesAndFetchesConnection() throws {
        let context = try TestStore.freshContext()

        let fields = [
            CustomField(label: "Favorite tea", value: "Oolong"),
            CustomField(label: "Kids", value: "Mia, Tom"),
            CustomField(label: "Allergies", value: "Peanuts"),
        ]
        let connection = Connection(
            name: "Alex",
            birthday: Date(timeIntervalSince1970: 0),
            birthYear: 1990,
            circle: .frequent,
            partnerName: "Sam",
            howWeMet: "College roommate",
            customFields: fields
        )
        context.insert(connection)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Connection>())
        #expect(fetched.count == 1)
        let saved = try #require(fetched.first)
        #expect(saved.name == "Alex")
        #expect(saved.circle == .frequent)
        #expect(saved.partnerName == "Sam")
        #expect(saved.birthYear == 1990)
        #expect(saved.customFields == fields)
        // Slot 1 keeps its original attributes, so old stores migrate as is.
        #expect(saved.customFieldLabel == "Favorite tea")
        #expect(saved.customFieldValue == "Oolong")
    }

    @Test func newConnectionGetsCreationDate() throws {
        let before = Date.now
        let connection = Connection(name: "Alex", circle: .inner)
        let after = Date.now

        #expect(connection.createdAt >= before)
        #expect(connection.createdAt <= after)
    }

    @Test func deletingConnectionRemovesItsMoments() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Alex", circle: .frequent)
        context.insert(connection)
        context.insert(Moment(content: "Coffee catch-up", connection: connection))
        context.insert(Moment(content: "Walk in the park", connection: connection))
        try context.save()

        #expect(try context.fetch(FetchDescriptor<Moment>()).count == 2)

        // The app's deletion path: explicit cascade via deleteWithMoments,
        // because the schema's cascade rule is unreliable on iOS 17 when the
        // moments relationship hasn't been faulted in.
        context.deleteWithMoments(connection)
        try context.save()

        #expect(try context.fetch(FetchDescriptor<Connection>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Moment>()).isEmpty)
    }

    @Test func deletingMomentKeepsConnection() throws {
        let context = try TestStore.freshContext()

        // Insert the connection before linking moments to it, mirroring app
        // flow — linking to an uninserted model asserts inside SwiftData on iOS 17.
        let connection = Connection(name: "Alex", circle: .frequent)
        context.insert(connection)
        let moment = Moment(content: "Coffee catch-up", connection: connection)
        context.insert(moment)
        try context.save()

        context.delete(moment)
        try context.save()

        #expect(try context.fetch(FetchDescriptor<Connection>()).count == 1)
        #expect(connection.moments.isEmpty)
    }

    @Test func inverseRelationshipLinksBothSides() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Alex", circle: .frequent)
        context.insert(connection)
        let moment = Moment(content: "Coffee catch-up", connection: connection)
        context.insert(moment)
        try context.save()

        #expect(moment.connection === connection)
        #expect(connection.moments.count == 1)
        #expect(connection.moments.first === moment)
    }
}

// MARK: - Derived helpers

@MainActor
@Suite(.sharedStore)
struct ConnectionDerivedHelperTests {

    @Test func latestMomentPicksMostRecent() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Alex", circle: .frequent, createdAt: .now.addingTimeInterval(-days(30)))
        context.insert(connection)
        let older = Moment(date: .now.addingTimeInterval(-days(10)), content: "Older", connection: connection)
        let newer = Moment(date: .now.addingTimeInterval(-days(2)), content: "Newer", connection: connection)
        context.insert(older)
        context.insert(newer)
        try context.save()

        #expect(connection.latestMoment === newer)
        #expect(connection.lastInteractionDate == newer.date)
    }

    @Test func lastInteractionFallsBackToCreationDate() {
        let created = Date.now.addingTimeInterval(-days(30))
        let connection = Connection(name: "Alex", circle: .distant, createdAt: created)

        #expect(connection.latestMoment == nil)
        #expect(connection.lastInteractionDate == created)
    }

    /// The rhythm anchor is the latest of moment, "We've talked" and creation.
    @Test func lastInteractionIsTheLatestOfMomentContactAndCreation() throws {
        let context = try TestStore.freshContext()
        let now = Date.now
        let connection = Connection(name: "Alex", circle: .frequent, createdAt: now.addingTimeInterval(-days(30)))
        context.insert(connection)
        let moment = Moment(date: now.addingTimeInterval(-days(10)), content: "Coffee", connection: connection)
        context.insert(moment)
        try context.save()
        #expect(connection.lastInteractionDate == moment.date)

        // A "We've talked" after the moment moves the anchor…
        connection.lastContactAt = now.addingTimeInterval(-days(2))
        #expect(connection.lastInteractionDate == now.addingTimeInterval(-days(2)))

        // …one before it doesn't.
        connection.lastContactAt = now.addingTimeInterval(-days(20))
        #expect(connection.lastInteractionDate == moment.date)
    }

    /// A first moment backdated to before the connection was added (logging
    /// the last time you saw someone) doesn't make them overdue on day one.
    @Test func backdatedMomentNeverAnchorsBeforeCreation() throws {
        let context = try TestStore.freshContext()
        let created = Date.now
        let connection = Connection(name: "Alex", circle: .frequent, createdAt: created)
        context.insert(connection)
        context.insert(Moment(date: created.addingTimeInterval(-days(60)), content: "The wedding", connection: connection))
        try context.save()

        #expect(connection.lastInteractionDate == created)
    }

    @Test func nextPlannedFollowUpPicksEarliestUpcoming() throws {
        let context = try TestStore.freshContext()
        let now = Date.now

        let connection = Connection(name: "Alex", circle: .frequent)
        context.insert(connection)
        let past = Moment(
            content: "Past follow-up",
            followUpTopic: "Old topic",
            followUpDate: now.addingTimeInterval(-days(5)),
            connection: connection
        )
        let soon = Moment(
            content: "Soon follow-up",
            followUpTopic: "Ask about the move",
            followUpDate: now.addingTimeInterval(days(3)),
            connection: connection
        )
        let later = Moment(
            content: "Later follow-up",
            followUpTopic: "Ask about the trip",
            followUpDate: now.addingTimeInterval(days(20)),
            connection: connection
        )
        let none = Moment(content: "No follow-up", connection: connection)
        for moment in [past, soon, later, none] { context.insert(moment) }
        try context.save()

        #expect(connection.nextPlannedFollowUp(after: now) === soon)
    }

    @Test func nextPlannedFollowUpIsNilWithoutUpcomingDates() {
        let connection = Connection(name: "Alex", circle: .frequent)
        #expect(connection.nextPlannedFollowUp(after: .now) == nil)
    }
}

// MARK: - Rhythm engine

@MainActor
@Suite(.sharedStore)
struct RhythmEngineTests {

    /// A fixed reference "now" so every calculation is reproducible.
    private let now = Date(timeIntervalSince1970: 1_750_000_000)

    private func makeEngine(
        intervalDays: @escaping (nook.Circle) -> Int? = { $0.baseDaysBetweenHeartbeats },
        history: NudgeHistory? = nil
    ) -> RhythmEngine {
        RhythmEngine(
            dateProvider: FixedDateProvider(now: now),
            intervalDays: intervalDays,
            nudgeHistory: { _ in history }
        )
    }

    /// Asserts `date` lands within `base ± 3` days of `anchor`.
    private func expectWithinFuzzWindow(
        _ date: Date?, base: Int, of anchor: Date,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let resolved = try #require(date, sourceLocation: sourceLocation)
        let earliest = Calendar.current.date(byAdding: .day, value: base - 3, to: anchor)!
        let latest = Calendar.current.date(byAdding: .day, value: base + 3, to: anchor)!
        #expect(resolved >= earliest && resolved <= latest, sourceLocation: sourceLocation)
    }

    @Test func innerCircleHasNoHeartbeat() {
        let connection = Connection(name: "Alex", circle: .inner)
        #expect(makeEngine().nextHeartbeat(for: connection, from: now) == nil)
    }

    @Test func innerCircleWithoutFollowUpsHasNoReminder() {
        let connection = Connection(name: "Alex", circle: .inner)
        #expect(makeEngine().nextReminder(for: connection, from: now) == nil)
    }

    @Test func heartbeatFallsWithinFuzzWindow() throws {
        // Vary creation instants so each connection derives its own offset.
        for i in 0..<50 {
            let created = now.addingTimeInterval(-days(10) + Double(i))
            let connection = Connection(name: "Maya", circle: .distant, createdAt: created)
            try expectWithinFuzzWindow(
                makeEngine().nextHeartbeat(for: connection, from: now),
                base: 90, of: created
            )
        }
    }

    @Test func heartbeatIsStableAcrossRecomputationsAndEngineInstances() {
        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now)
        let engine = makeEngine()

        let first = engine.nextHeartbeat(for: connection, from: now)
        let second = engine.nextHeartbeat(for: connection, from: now)
        // A fresh engine models a fresh app launch — the date must hold there too.
        let fresh = makeEngine().nextHeartbeat(for: connection, from: now)
        #expect(first == second)
        #expect(first == fresh)
    }

    @Test func customIntervalDrivesHeartbeat() throws {
        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now)
        let engine = makeEngine(intervalDays: { $0 == .frequent ? 60 : nil })
        try expectWithinFuzzWindow(
            engine.nextHeartbeat(for: connection, from: now),
            base: 60, of: now
        )
    }

    @Test func manualOnlyIntervalDisablesHeartbeat() {
        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now)
        let engine = makeEngine(intervalDays: { _ in nil })
        #expect(engine.nextHeartbeat(for: connection, from: now) == nil)
        #expect(engine.nextReminder(for: connection, from: now) == nil)
    }

    @Test func loggedMomentResetsTheInterval() throws {
        let context = try TestStore.freshContext()

        // Met 60 days ago and never logged since: the heartbeat target sits
        // in the past (overdue).
        let created = now.addingTimeInterval(-days(60))
        let connection = Connection(name: "Alex", circle: .frequent, createdAt: created)
        context.insert(connection)
        try context.save()

        let engine = makeEngine()
        let overdue = try #require(engine.nextHeartbeat(for: connection, from: now))
        #expect(overdue < now)

        // Seeing them today moves the anchor: the next nudge is a full
        // interval from the new moment, not from the old creation date.
        context.insert(Moment(date: now, content: "Ran into each other", connection: connection))
        try context.save()

        try expectWithinFuzzWindow(
            engine.nextHeartbeat(for: connection, from: now),
            base: 30, of: now
        )
    }

    @Test func milestoneBeforeHeartbeatOverridesIt() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now.addingTimeInterval(-days(1)))
        context.insert(connection)
        let followUpDate = now.addingTimeInterval(days(3))
        context.insert(Moment(
            date: now.addingTimeInterval(-days(1)),
            content: "Caught up",
            followUpTopic: "the move",
            followUpDate: followUpDate,
            connection: connection
        ))
        try context.save()

        let reminder = try #require(makeEngine().nextReminder(for: connection, from: now))
        #expect(reminder.type == .milestone)
        #expect(reminder.date == followUpDate)
        #expect(reminder.title == "Follow up with Maya")
        #expect(reminder.message == "the move")
        // The heartbeat due after the follow-up is redundant, not scheduled.
        #expect(makeEngine().reminders(for: connection, from: now).map(\.type) == [.milestone])
    }

    /// Regression: an overdue heartbeat used to outrank every future
    /// follow-up, so a planned follow-up never got its banner.
    @Test func overdueHeartbeatNoLongerHidesAFollowUp() throws {
        let context = try TestStore.freshContext()
        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now.addingTimeInterval(-days(60)))
        context.insert(connection)
        context.insert(Moment(
            date: now.addingTimeInterval(-days(59)),
            content: "Caught up",
            followUpTopic: "the move",
            followUpDate: now.addingTimeInterval(days(3)),
            connection: connection
        ))
        try context.save()

        let types = makeEngine().reminders(for: connection, from: now).map(\.type)
        #expect(types.contains(.milestone))
        // Due (overdue → today) before the follow-up's day, so it stays too.
        #expect(types.contains(.heartbeat))
    }

    @Test func heartbeatWinsWhenMilestoneFallsAfterIt() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now)
        context.insert(connection)
        context.insert(Moment(
            date: now,
            content: "Caught up",
            followUpTopic: "the trip",
            followUpDate: now.addingTimeInterval(days(90)),
            connection: connection
        ))
        try context.save()

        let engine = makeEngine()
        let reminder = try #require(engine.nextReminder(for: connection, from: now))
        #expect(reminder.type == .heartbeat)
        #expect(reminder.date == engine.nextHeartbeat(for: connection, from: now))
        #expect(reminder.message.contains("Maya"))
    }

    @Test func innerCircleMilestoneStillReminds() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Alex", circle: .inner)
        context.insert(connection)
        let followUpDate = now.addingTimeInterval(days(7))
        context.insert(Moment(
            date: now.addingTimeInterval(-days(2)),
            content: "Dinner",
            followUpTopic: "the interview",
            followUpDate: followUpDate,
            connection: connection
        ))
        try context.save()

        let reminder = try #require(makeEngine().nextReminder(for: connection, from: now))
        #expect(reminder.type == .milestone)
        #expect(reminder.date == followUpDate)
        #expect(reminder.title == "Follow up with Alex")
        #expect(reminder.message == "the interview")
    }

    @Test func injectedClockDrivesConvenienceOverloads() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now)
        context.insert(connection)
        // Already past relative to the frozen clock — must not surface.
        context.insert(Moment(
            date: now.addingTimeInterval(-days(10)),
            content: "Old",
            followUpTopic: "stale topic",
            followUpDate: now.addingTimeInterval(-days(4)),
            connection: connection
        ))
        try context.save()

        let engine = makeEngine()
        #expect(engine.nextMilestone(for: connection) == nil)
        let reminder = try #require(engine.nextReminder(for: connection))
        #expect(reminder.type == .heartbeat)
    }

    // MARK: Mutes and "We've talked"

    @Test func mutedConnectionKeepsBirthdaysAndFollowUps() throws {
        let context = try TestStore.freshContext()
        let connection = Connection(
            name: "Maya", birthday: try birthday(daysFromNow: 40), circle: .frequent,
            nudgesMuted: true, createdAt: now.addingTimeInterval(-days(60))
        )
        context.insert(connection)
        context.insert(Moment(
            date: now.addingTimeInterval(-days(59)),
            content: "Caught up",
            followUpTopic: "the move",
            followUpDate: now.addingTimeInterval(days(3)),
            connection: connection
        ))
        try context.save()

        let engine = makeEngine()
        #expect(engine.nextHeartbeat(for: connection, from: now) == nil)
        #expect(engine.reminders(for: connection, from: now).map(\.type) == [.milestone, .birthday])

        connection.nudgesMuted = false
        #expect(engine.reminders(for: connection, from: now).map(\.type).contains(.heartbeat))
    }

    @Test func weveTalkedResetsTheIntervalLikeAMoment() throws {
        let connection = Connection(
            name: "Alex", circle: .frequent,
            lastContactAt: now, createdAt: now.addingTimeInterval(-days(60))
        )
        try expectWithinFuzzWindow(makeEngine().nextHeartbeat(for: connection, from: now), base: 30, of: now)
    }

    /// The point of the action: answering a delivered heartbeat restores the
    /// cadence from the contact, not from the nudge.
    @Test func weveTalkedAfterADeliveredNudgeRestoresTheRegularRhythm() throws {
        let connection = Connection(
            name: "Alex", circle: .frequent,
            lastContactAt: now, createdAt: now.addingTimeInterval(-days(60))
        )
        let engine = makeEngine(history: NudgeHistory(lastNudgeAt: now.addingTimeInterval(-3_600)))
        try expectWithinFuzzWindow(engine.nextHeartbeat(for: connection, from: now), base: 30, of: now)
    }

    // MARK: Re-nudges (delivered but unanswered heartbeats)

    /// Regression: an ignored nudge used to come back after at most 30 days,
    /// so one swipe turned a yearly friend into a monthly nudge.
    @Test func ignoredNudgeWaitsAFullCadence() throws {
        let nudged = now.addingTimeInterval(-days(1))
        for (circle, cadence) in [(nook.Circle.frequent, 30), (.distant, 90), (.acquaintance, 365)] {
            let connection = Connection(name: "Alex", circle: circle, createdAt: now.addingTimeInterval(-days(500)))
            let next = makeEngine(history: NudgeHistory(lastNudgeAt: nudged)).nextHeartbeat(for: connection, from: now)
            #expect(next == Calendar.current.date(byAdding: .day, value: cadence, to: nudged))
        }
    }

    /// Regression for the daily deluge: an overdue heartbeat that already
    /// fired used to stay overdue and be re-sent every morning.
    @Test func deliveredOverdueHeartbeatWaitsBeforeComingBack() throws {
        let connection = Connection(name: "Alex", circle: .frequent, createdAt: now.addingTimeInterval(-days(60)))
        let nudged = now.addingTimeInterval(-days(1))

        let next = try #require(
            makeEngine(history: NudgeHistory(lastNudgeAt: nudged)).nextHeartbeat(for: connection, from: now)
        )
        #expect(next == Calendar.current.date(byAdding: .day, value: 30, to: nudged))
    }

    @Test func renudgeNeverPrecedesTheRegularTarget() throws {
        // A birthday banner right after the last interaction counts as a
        // nudge; the regular target, up to 3 fuzzy days later, still wins.
        for i in 0..<20 {
            let created = now.addingTimeInterval(-days(10) + Double(i) * 3_600)
            let connection = Connection(name: "Alex", circle: .distant, createdAt: created)
            let regular = try #require(makeEngine().nextHeartbeat(for: connection, from: now))

            let nudged = created.addingTimeInterval(60)
            let renudge = try #require(Calendar.current.date(byAdding: .day, value: 90, to: nudged))
            let engine = makeEngine(history: NudgeHistory(lastNudgeAt: nudged))
            #expect(engine.nextHeartbeat(for: connection, from: now) == max(regular, renudge))
        }
    }

    @Test func interactionAfterNudgeRestoresTheRegularRhythm() throws {
        let context = try TestStore.freshContext()
        let connection = Connection(name: "Alex", circle: .frequent, createdAt: now.addingTimeInterval(-days(60)))
        context.insert(connection)
        context.insert(Moment(date: now, content: "Coffee", connection: connection))
        try context.save()

        // The nudge predates the logged moment, so it no longer matters.
        let engine = makeEngine(history: NudgeHistory(lastNudgeAt: now.addingTimeInterval(-days(2))))
        try expectWithinFuzzWindow(engine.nextHeartbeat(for: connection, from: now), base: 30, of: now)
    }

    /// Regression: `followUpDate` carries the time of day the moment was
    /// written. A follow-up due earlier today must still count all day, or a
    /// refresh after that time silently dropped its banner.
    @Test func followUpEarlierTodayStillCounts() throws {
        let context = try TestStore.freshContext()
        let connection = Connection(name: "Maya", circle: .inner, createdAt: now.addingTimeInterval(-days(10)))
        context.insert(connection)
        let followUp = Calendar.current.startOfDay(for: now).addingTimeInterval(60)
        context.insert(Moment(
            date: now.addingTimeInterval(-days(3)),
            content: "Lunch",
            followUpTopic: "the exam",
            followUpDate: followUp,
            connection: connection
        ))
        try context.save()

        let reminder = try #require(makeEngine().nextReminder(for: connection, from: now))
        #expect(reminder.type == .milestone)
        #expect(reminder.date == followUp)
    }

    /// Regression: only the next follow-up was scheduled, so a later one never
    /// fired unless the app was opened in between.
    @Test func everyPlannedFollowUpIsRemindedAndSameDayOnesShare() throws {
        let context = try TestStore.freshContext()
        let maya = Connection(name: "Maya", circle: .inner, createdAt: now.addingTimeInterval(-days(10)))
        context.insert(maya)
        for (offset, topic) in [(4.0, "Ask about the move"), (1.0, "Ask about the interview"), (4.01, "Return the book")] {
            context.insert(Moment(
                date: now, content: "Lunch", followUpTopic: topic,
                followUpDate: now.addingTimeInterval(days(offset)), connection: maya
            ))
        }
        try context.save()

        let reminders = makeEngine().reminders(for: maya, from: now)
        #expect(reminders.map(\.type) == [.milestone, .milestone])
        #expect(reminders.map(\.message) == ["Ask about the interview", "Ask about the move\nReturn the book"])
    }

    // MARK: Heartbeat phrasing

    @Test func heartbeatPhrasingRotatesAmongTheChosenVariants() throws {
        let allowed = (0..<RhythmEngine.heartbeatMessageCount).map {
            RhythmEngine.heartbeatMessage(variant: $0, name: "Maya")
        }
        #expect(Set(allowed) == [
            "It might be a nice time to reach out to Maya.",
            "Maya might be glad to hear from you.",
            "A small message might make Maya's day.",
        ])

        var seen: Set<Int> = []
        for i in 0..<40 {
            let connection = Connection(
                name: "Maya", circle: .frequent, createdAt: now.addingTimeInterval(-Double(i) * 3_600)
            )
            let reminder = try #require(makeEngine().nextReminder(for: connection, from: now))
            let variant = try #require(reminder.messageVariant)
            #expect(reminder.title == "Nook")
            #expect(reminder.message == RhythmEngine.heartbeatMessage(variant: variant, name: "Maya"))
            // Same inputs, same words — across recomputations and launches.
            #expect(makeEngine().nextReminder(for: connection, from: now) == reminder)
            seen.insert(variant)
        }
        #expect(seen.count > 1)
    }

    @Test func heartbeatPhrasingNeverRepeatsThePreviousOne() throws {
        for i in 0..<20 {
            let created = now.addingTimeInterval(-days(60) + Double(i) * 3_600)
            let connection = Connection(name: "Maya", circle: .frequent, createdAt: created)
            let unconstrained = try #require(makeEngine().nextReminder(for: connection, from: now)?.messageVariant)

            // Same target date (the nudge predates the anchor), but that exact
            // phrasing was the last one delivered: a different one is used.
            let history = NudgeHistory(
                lastNudgeAt: created.addingTimeInterval(-days(1)), lastHeartbeatVariant: unconstrained
            )
            let constrained = try #require(
                makeEngine(history: history).nextReminder(for: connection, from: now)?.messageVariant
            )
            #expect(constrained != unconstrained)
        }
    }

    // MARK: Birthdays

    /// A birth date (year 1990) whose month/day match `now` shifted by `days`.
    private func birthday(daysFromNow offset: Double) throws -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents(
            [.month, .day], from: now.addingTimeInterval(days(offset))
        )
        components.year = 1990
        return try #require(calendar.date(from: components))
    }

    @Test func noBirthdayMeansNoBirthdayReminder() {
        let connection = Connection(name: "Alex", circle: .frequent, createdAt: now)
        #expect(makeEngine().nextBirthday(for: connection, from: now) == nil)
        #expect(makeEngine().reminders(for: connection, from: now).allSatisfy { $0.type != .birthday })
    }

    @Test func upcomingBirthdaySurfacesThisYear() throws {
        let connection = Connection(
            name: "Maya", birthday: try birthday(daysFromNow: 40), circle: .inner
        )
        let next = try #require(makeEngine().nextBirthday(for: connection, from: now))
        let expected = Calendar.current.startOfDay(for: now.addingTimeInterval(days(40)))
        #expect(Calendar.current.isDate(next, inSameDayAs: expected))

        let reminders = makeEngine().reminders(for: connection, from: now)
        #expect(reminders.count == 1)
        #expect(reminders[0].type == .birthday)
        #expect(reminders[0].title == "It's Maya's birthday today!")
        #expect(reminders[0].message.isEmpty)
    }

    @Test func passedBirthdayRollsToNextYear() throws {
        let connection = Connection(
            name: "Maya", birthday: try birthday(daysFromNow: -40), circle: .inner
        )
        let next = try #require(makeEngine().nextBirthday(for: connection, from: now))
        #expect(next > now)
        let components = Calendar.current.dateComponents([.month, .day], from: next)
        let expected = Calendar.current.dateComponents(
            [.month, .day], from: now.addingTimeInterval(-days(40))
        )
        #expect(components == expected)
    }

    @Test func birthdayTodayCountsAsUpcoming() throws {
        let connection = Connection(
            name: "Maya", birthday: try birthday(daysFromNow: 0), circle: .inner
        )
        let next = try #require(makeEngine().nextBirthday(for: connection, from: now))
        #expect(Calendar.current.isDate(next, inSameDayAs: now))
    }

    @Test func heartbeatLandingOnBirthdayIsDropped() throws {
        let connection = Connection(name: "Maya", circle: .frequent, createdAt: now)
        let engine = makeEngine()
        let heartbeatDate = try #require(engine.nextHeartbeat(for: connection, from: now))
        let day = Calendar.current.dateComponents([.month, .day], from: heartbeatDate)
        connection.birthday = BirthdayDate.storageDate(month: day.month!, day: day.day!)

        let reminders = engine.reminders(for: connection, from: now)
        #expect(reminders.count == 1)
        #expect(reminders[0].type == .birthday)
    }

    @Test func milestoneOnBirthdaySurvivesAlongsideIt() throws {
        let context = try TestStore.freshContext()
        let followUpDate = now.addingTimeInterval(days(5))
        let connection = Connection(
            name: "Maya", birthday: try birthday(daysFromNow: 5), circle: .inner
        )
        context.insert(connection)
        context.insert(Moment(
            date: now.addingTimeInterval(-days(1)),
            content: "Caught up",
            followUpTopic: "the move",
            followUpDate: followUpDate,
            connection: connection
        ))
        try context.save()

        let types = makeEngine().reminders(for: connection, from: now).map(\.type)
        #expect(types.contains(.milestone))
        #expect(types.contains(.birthday))
        #expect(types.count == 2)
    }

    @Test func knownBirthYearPutsTheAgeInTheBanner() throws {
        let connection = Connection(
            name: "Maya", birthday: try birthday(daysFromNow: 40), birthYear: 1990, circle: .inner
        )
        let reminder = try #require(
            makeEngine().reminders(for: connection, from: now).first { $0.type == .birthday }
        )
        let turning = Calendar.current.component(.year, from: reminder.date) - 1990
        #expect(reminder.title == "Maya turns \(turning) today!")
        #expect(reminder.message.isEmpty)
    }

    @Test func birthdayTitleFallsBackWithoutAPlausibleAge() {
        #expect(RhythmEngine.birthdayTitle(name: "Maya", turning: nil) == "It's Maya's birthday today!")
        #expect(RhythmEngine.birthdayTitle(name: "Maya", turning: 0) == "It's Maya's birthday today!")
        #expect(RhythmEngine.birthdayTitle(name: "Maya", turning: 36) == "Maya turns 36 today!")
    }

    /// A Feb 29 birthday is celebrated on Mar 1 in common years — and that's
    /// the day the age goes up.
    @Test func leapDayBirthdayTurnsOlderOnMarchFirstInCommonYears() throws {
        let calendar = Calendar.current
        let leapDay = try #require(BirthdayDate.storageDate(month: 2, day: 29))
        let connection = Connection(name: "Leo", birthday: leapDay, birthYear: 2000, circle: .inner)
        let january = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 10)))

        let reminder = try #require(
            makeEngine().reminders(for: connection, from: january).first { $0.type == .birthday }
        )
        let day = calendar.dateComponents([.month, .day], from: reminder.date)
        #expect(day.month == 3 && day.day == 1)
        #expect(reminder.title == "Leo turns 27 today!")
    }
}

// MARK: - Circle

@MainActor
struct CircleTests {

    @Test func heartbeatCadenceMatchesSpec() {
        #expect(Circle.inner.baseDaysBetweenHeartbeats == nil)
        #expect(Circle.frequent.baseDaysBetweenHeartbeats == 30)
        #expect(Circle.distant.baseDaysBetweenHeartbeats == 90)
        #expect(Circle.acquaintance.baseDaysBetweenHeartbeats == 365)
    }

    @Test func capacityHintsMatchDunbarCircles() {
        #expect(Circle.allCases.map { $0.capacityHint } == [5, 15, 50, 150])
    }
}

// MARK: - Color hex

@MainActor
struct ColorHexTests {

    @Test func roundTripsBrandColors() {
        for hex in ["#2D4F1E", "#F9F5F0", "#C36B4D"] {
            let color = Color(hex: hex)
            #expect(color != nil)
            #expect(color?.hexString == hex)
        }
    }

    @Test func rejectsMalformedHex() {
        #expect(Color(hex: "") == nil)
        #expect(Color(hex: "#FFF") == nil)
        #expect(Color(hex: "not-a-color") == nil)
        #expect(Color(hex: "#GGGGGG") == nil)
    }

    @Test func clampsOutOfGamutComponents() {
        // Extended-range colors report components outside 0...1; the hex
        // output must still be well-formed and parseable.
        let wild = Color(red: 1.5, green: -0.25, blue: 0.5)
        let hex = wild.hexString
        #expect(hex.count == 7)
        #expect(Color(hex: hex) != nil)
    }
}

// MARK: - Circle settings

@MainActor
struct CircleSettingsTests {

    private func isolatedDefaults() throws -> UserDefaults {
        let suiteName = "nook-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    /// The New Connection sheet says what each circle makes Nook do, from
    /// the cadence that's actually in effect.
    @Test func nudgeSummaryDescribesTheEffectiveCadence() throws {
        let settings = CircleSettings(defaults: try isolatedDefaults())
        #expect(settings.nudgeSummary(for: .inner) == "No check-in nudges")
        #expect(settings.nudgeSummary(for: .frequent) == "Nook nudges you about once a month")
        #expect(settings.nudgeSummary(for: .distant) == "Nook nudges you about every 3 months")
        #expect(settings.nudgeSummary(for: .acquaintance) == "Nook nudges you about once a year")

        settings.distantIntervalDays = 14
        #expect(settings.nudgeSummary(for: .distant) == "Nook nudges you about every 2 weeks")
        settings.checkInNudgesEnabled = false
        #expect(settings.nudgeSummary(for: .distant) == "No check-in nudges")
        #expect(CircleSettings.nudgeSummary(days: 45) == "Nook nudges you about every 45 days")
    }

    @Test func labelFallsBackToDefaultWhenCleared() throws {
        let settings = CircleSettings(defaults: try isolatedDefaults())
        settings.innerLabel = "   "
        #expect(settings.label(for: .inner) == "Everyday")
    }

    /// Any stored label is honored verbatim — including names that happen to
    /// match old built-in defaults ("Inner"). Users may call circles whatever
    /// they want; only an empty label falls back.
    @Test func storedLabelsMatchingOldDefaultsAreHonored() throws {
        let defaults = try isolatedDefaults()
        defaults.set("Inner", forKey: "nook.circle.label.inner")

        let settings = CircleSettings(defaults: defaults)
        #expect(settings.label(for: .inner) == "Inner")
    }

    @Test func customLabelsPersistAcrossInstances() throws {
        let defaults = try isolatedDefaults()

        let settings = CircleSettings(defaults: defaults)
        settings.frequentLabel = "Friends"

        let reloaded = CircleSettings(defaults: defaults)
        #expect(reloaded.label(for: .frequent) == "Friends")
    }

    @Test func invalidStoredColorFallsBackToTerracotta() throws {
        let settings = CircleSettings(defaults: try isolatedDefaults())
        settings.innerColorHex = "garbage"
        #expect(settings.color(for: .inner) == .nookTerracotta)
    }

    @Test func intervalsDefaultToCircleCadence() throws {
        let settings = CircleSettings(defaults: try isolatedDefaults())
        for circle in Circle.allCases {
            #expect(settings.heartbeatDays(for: circle) == circle.baseDaysBetweenHeartbeats)
        }
    }

    @Test func customIntervalPersistsAcrossInstances() throws {
        let defaults = try isolatedDefaults()

        let settings = CircleSettings(defaults: defaults)
        settings.frequentIntervalDays = 60

        let reloaded = CircleSettings(defaults: defaults)
        #expect(reloaded.heartbeatDays(for: .frequent) == 60)
    }

    @Test func checkInNudgesAreOnByDefaultAndTheSwitchPersists() throws {
        let defaults = try isolatedDefaults()
        let settings = CircleSettings(defaults: defaults)
        #expect(settings.checkInNudgesEnabled)

        settings.checkInNudgesEnabled = false
        #expect(!CircleSettings(defaults: defaults).checkInNudgesEnabled)
    }

    /// The master switch silences every circle without touching the
    /// cadences, so turning it back on restores exactly what was chosen.
    @Test func checkInSwitchOffSilencesEveryCircleButKeepsCadences() throws {
        let settings = CircleSettings(defaults: try isolatedDefaults())
        settings.distantIntervalDays = 60
        settings.checkInNudgesEnabled = false

        for circle in Circle.allCases {
            #expect(settings.effectiveHeartbeatDays(for: circle) == nil)
        }
        #expect(settings.heartbeatDays(for: .distant) == 60)

        settings.checkInNudgesEnabled = true
        #expect(settings.effectiveHeartbeatDays(for: .distant) == 60)
        #expect(settings.effectiveHeartbeatDays(for: .frequent) == 30)
    }

    @Test func manualOnlyIntervalPersistsAsDistinctFromDefault() throws {
        let defaults = try isolatedDefaults()

        // Setting a circle to manual-only must survive a reload instead of
        // snapping back to the built-in cadence.
        let settings = CircleSettings(defaults: defaults)
        settings.acquaintanceIntervalDays = nil

        let reloaded = CircleSettings(defaults: defaults)
        #expect(reloaded.heartbeatDays(for: .acquaintance) == nil)
    }
}

// MARK: - Notification scheduling

@MainActor
@Suite(.sharedStore)
struct NotificationSchedulerTests {

    private let calendar = Calendar.current

    private func at(hour: Int, of day: Date) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
    }

    /// 07:00 on a fixed day — before both delivery windows open.
    private var morning: Date {
        at(hour: 7, of: Date(timeIntervalSince1970: 1_750_000_000))
    }

    private func day(_ offset: Int, from date: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date))!
    }

    /// `count` Often-circle connections added 60 days before `now` and never
    /// logged since — all overdue, the setup behind the daily deluge.
    private func overdueConnections(_ count: Int, before now: Date) -> [Connection] {
        (0..<count).map { i in
            Connection(
                name: "Friend \(i)",
                circle: .frequent,
                createdAt: now.addingTimeInterval(-days(60) + Double(i) * 60)
            )
        }
    }

    // MARK: Planning

    @Test func overdueHeartbeatsGetOneDayEach() {
        let now = morning
        let plan = NotificationScheduler.plan(for: overdueConnections(6, before: now), history: [:], now: now)

        #expect(plan.count == 6)
        let days = plan.map { calendar.startOfDay(for: $0.fireDate) }
        #expect(Set(days).count == 6)
        // The most overdue goes today, the rest on the following days.
        #expect(days.min() == day(0, from: now))
        #expect(days.max() == day(5, from: now))
    }

    @Test func nudgeSlotsStayInsideTheDaytimeWindowAndVary() {
        let target = day(0, from: morning)
        var minutes: Set<Int> = []
        for i in 0..<40 {
            let createdAt = Date(timeIntervalSinceReferenceDate: Double(i) * 1_234.5)
            let slot = NotificationScheduler.nudgeDeliveryDate(on: target, createdAt: createdAt)
            #expect(calendar.isDate(slot, inSameDayAs: target))
            let minute = calendar.component(.hour, from: slot) * 60 + calendar.component(.minute, from: slot)
            #expect(minute >= 9 * 60 + 30 && minute < 19 * 60)
            #expect(slot == NotificationScheduler.nudgeDeliveryDate(on: target, createdAt: createdAt))
            minutes.insert(minute)
        }
        // Never on the dot: 40 draws collapsing to one minute means broken seeding.
        #expect(minutes.count > 1)
    }

    @Test func passedSlotMovesTodaysHeartbeatToTomorrow() throws {
        let evening = at(hour: 20, of: morning)
        let plan = NotificationScheduler.plan(for: overdueConnections(1, before: evening), history: [:], now: evening)
        let heartbeat = try #require(plan.first)
        #expect(calendar.isDate(heartbeat.fireDate, inSameDayAs: day(1, from: evening)))
    }

    @Test func heartbeatSkipsADayWithSomeonesBirthday() throws {
        let now = morning
        let birthdayPerson = Connection(
            name: "Maya", birthday: now, circle: .inner, createdAt: now.addingTimeInterval(-days(5))
        )
        let plan = NotificationScheduler.plan(
            for: overdueConnections(1, before: now) + [birthdayPerson], history: [:], now: now
        )

        let birthday = try #require(plan.first { $0.reminder.type == .birthday })
        let heartbeat = try #require(plan.first { $0.reminder.type == .heartbeat })
        #expect(calendar.isDate(birthday.fireDate, inSameDayAs: now))
        #expect(calendar.isDate(heartbeat.fireDate, inSameDayAs: day(1, from: now)))
    }

    @Test func birthdaysOnTheSameDayBothFire() {
        let now = morning
        let maya = Connection(name: "Maya", birthday: now, circle: .inner, createdAt: now.addingTimeInterval(-days(5)))
        let alex = Connection(name: "Alex", birthday: now, circle: .inner, createdAt: now.addingTimeInterval(-days(6)))

        let plan = NotificationScheduler.plan(for: [maya, alex], history: [:], now: now)
        #expect(plan.filter { $0.reminder.type == .birthday && calendar.isDate($0.fireDate, inSameDayAs: now) }.count == 2)
    }

    @Test func heartbeatSkipsADayWithAFollowUp() throws {
        let context = try TestStore.freshContext()
        let now = morning
        let overdue = overdueConnections(1, before: now)[0]
        let maya = Connection(name: "Maya", circle: .inner, createdAt: now.addingTimeInterval(-days(5)))
        context.insert(overdue)
        context.insert(maya)
        context.insert(Moment(
            date: now.addingTimeInterval(-days(2)),
            content: "Lunch",
            followUpTopic: "the exam",
            followUpDate: now,
            connection: maya
        ))
        try context.save()

        let plan = NotificationScheduler.plan(for: [overdue, maya], history: [:], now: now)
        let milestone = try #require(plan.first { $0.reminder.type == .milestone })
        let heartbeat = try #require(plan.first { $0.reminder.type == .heartbeat })
        #expect(calendar.isDate(milestone.fireDate, inSameDayAs: now))
        #expect(calendar.isDate(heartbeat.fireDate, inSameDayAs: day(1, from: now)))
    }

    /// Regression: a follow-up written at 06:59 a week ago used to drop out
    /// of the schedule at 06:59 on its day (before its 10:00 banner), and one
    /// written later in the day was re-rolled to the next morning after firing.
    @Test func followUpFiresOnceOnItsDay() throws {
        let context = try TestStore.freshContext()
        let now = morning
        let maya = Connection(name: "Maya", circle: .inner, createdAt: now.addingTimeInterval(-days(10)))
        context.insert(maya)
        context.insert(Moment(
            date: now.addingTimeInterval(-days(7)),
            content: "Lunch",
            followUpTopic: "the exam",
            followUpDate: now.addingTimeInterval(-60),
            connection: maya
        ))
        try context.save()

        let slot = try #require(NotificationScheduler.plan(for: [maya], history: [:], now: now).first)
        #expect(slot.reminder.type == .milestone)
        #expect(calendar.isDate(slot.fireDate, inSameDayAs: now))

        // Refreshing after it fired schedules nothing — not "tomorrow".
        let evening = at(hour: 20, of: now)
        #expect(NotificationScheduler.plan(for: [maya], history: [:], now: evening).isEmpty)
    }

    @Test func budgetNeverPushesAHeartbeatOntoItsOwnFollowUp() throws {
        let context = try TestStore.freshContext()
        let now = morning
        let friends = overdueConnections(2, before: now)
        friends.forEach(context.insert)
        // The less overdue friend has a follow-up tomorrow. The budget gives
        // today to the more overdue one, which would push this heartbeat onto
        // the follow-up — so it's dropped and the follow-up speaks instead.
        context.insert(Moment(
            date: now.addingTimeInterval(-days(50)),
            content: "Lunch",
            followUpTopic: "the exam",
            followUpDate: day(1, from: now).addingTimeInterval(3_600),
            connection: friends[1]
        ))
        try context.save()

        let plan = NotificationScheduler.plan(for: friends, history: [:], now: now)
        #expect(plan.map(\.reminder.type) == [.heartbeat, .milestone])
        #expect(plan[0].connectionKey == friends[0].reminderKey)
        #expect(plan[1].connectionKey == friends[1].reminderKey)
        #expect(calendar.isDate(plan[1].fireDate, inSameDayAs: day(1, from: now)))
    }

    @Test func everyFollowUpGetsItsOwnRequest() throws {
        let context = try TestStore.freshContext()
        let now = morning
        let maya = Connection(name: "Maya", circle: .inner, createdAt: now.addingTimeInterval(-days(5)))
        context.insert(maya)
        for offset in [1, 4] {
            context.insert(Moment(
                date: now, content: "Lunch", followUpTopic: "day \(offset)",
                followUpDate: day(offset, from: now).addingTimeInterval(3_600), connection: maya
            ))
        }
        try context.save()

        let plan = NotificationScheduler.plan(for: [maya], history: [:], now: now)
        #expect(plan.map(\.reminder.message) == ["day 1", "day 4"])
        #expect(Set(plan.map(\.identifier)).count == 2)
        #expect(calendar.isDate(plan[0].fireDate, inSameDayAs: day(1, from: now)))
        #expect(calendar.isDate(plan[1].fireDate, inSameDayAs: day(4, from: now)))
    }

    /// Settings tells the user when iOS drops everything Nook schedules.
    @Test func blockedNotificationsAreReportedAndClearOnceAllowed() async {
        let center = FakeNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let settings = CircleSettings(defaults: defaults)

        center.status = .denied
        await scheduler.refresh(settings: settings, now: morning) { [] }
        #expect(scheduler.isBlockedBySystem)

        center.status = .authorized
        await scheduler.refresh(settings: settings, now: morning) { [] }
        #expect(!scheduler.isBlockedBySystem)
    }

    @Test func nudgeDeliveredEarlierTodayUsesTodayUp() throws {
        let now = morning
        let history = ["someone-else": NudgeHistory(lastNudgeAt: now.addingTimeInterval(-60))]
        let plan = NotificationScheduler.plan(for: overdueConnections(1, before: now), history: history, now: now)
        let heartbeat = try #require(plan.first)
        #expect(calendar.isDate(heartbeat.fireDate, inSameDayAs: day(1, from: now)))
    }

    @Test func identifiersAreStablePerConnectionAndType() {
        let createdAt = Date(timeIntervalSinceReferenceDate: 42)
        let maya = Connection(name: "Maya", circle: .frequent, createdAt: createdAt)
        let renamed = Connection(name: "Maya R.", circle: .distant, createdAt: createdAt)

        let id = NotificationScheduler.identifier(for: maya, type: .heartbeat)
        #expect(id.hasPrefix(NotificationScheduler.identifierPrefix))
        #expect(id == NotificationScheduler.identifier(for: renamed, type: .heartbeat))
        #expect(id != NotificationScheduler.identifier(for: maya, type: .birthday))
    }

    // MARK: Refresh (end-to-end against a fake notification center)

    /// Regression: the launch `.task` refresh and the scene-activation refresh
    /// overlapped, both cleared the queue before either added, and both added
    /// their full set — the same name twice in one day.
    @Test func overlappingRefreshesNeitherDuplicateNorPileUp() async {
        let center = FakeNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let settings = CircleSettings(defaults: defaults)
        let now = morning
        let connections = overdueConnections(4, before: now)

        let refreshes = (0..<3).map { _ in
            Task { await scheduler.refresh(settings: settings, now: now) { connections } }
        }
        for refresh in refreshes { await refresh.value }

        #expect(center.pending.count == 4)
        // One refresh ran; the two that arrived mid-flight coalesced into a
        // single follow-up pass instead of interleaving.
        #expect(center.pendingReads == 2)
    }

    /// Regression for the daily deluge, end to end: after a heartbeat fires,
    /// the next morning's refresh neither re-sends it nor bunches the rest.
    @Test func deliveredHeartbeatDoesNotComeBackTheNextDay() async throws {
        let center = FakeNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let settings = CircleSettings(defaults: defaults)
        let day0 = morning
        let connections = overdueConnections(6, before: day0)

        await scheduler.refresh(settings: settings, now: day0) { connections }
        #expect(center.pending.count == 6)

        let fired = center.deliver(through: at(hour: 23, of: day0))
        #expect(fired.count == 1)
        let delivered = try #require(fired.first)

        let day1 = at(hour: 7, of: day(1, from: day0))
        await scheduler.refresh(settings: settings, now: day1) { connections }

        #expect(center.pending.count == 6)
        let days = center.pending.values.compactMap(FakeNotificationCenter.fireDate).map { calendar.startOfDay(for: $0) }
        #expect(Set(days).count == days.count)

        // Often → back after a full 30 days, in different words.
        let comeback = try #require(center.pending[delivered.identifier])
        let comebackDate = try #require(FakeNotificationCenter.fireDate(of: comeback))
        #expect(comebackDate >= day(30, from: day0))
        #expect(comeback.content.body != delivered.content.body)
    }

    // MARK: Mutes and actions

    @Test func checkInSwitchOffSilencesHeartbeatsButNotBirthdaysOrFollowUps() async throws {
        let context = try TestStore.freshContext()
        let center = FakeNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let settings = CircleSettings(defaults: defaults)
        settings.checkInNudgesEnabled = false
        let now = morning

        let friends = overdueConnections(3, before: now)
        let maya = Connection(name: "Maya", birthday: day(3, from: now), circle: .inner, createdAt: now.addingTimeInterval(-days(5)))
        for connection in friends + [maya] { context.insert(connection) }
        context.insert(Moment(
            date: now.addingTimeInterval(-days(50)),
            content: "Lunch",
            followUpTopic: "the exam",
            followUpDate: day(5, from: now).addingTimeInterval(3_600),
            connection: friends[0]
        ))
        try context.save()

        await scheduler.refresh(settings: settings, now: now) { friends + [maya] }
        #expect(Set(center.pending.keys) == [
            NotificationScheduler.followUpIdentifier(for: friends[0], on: day(5, from: now)),
            NotificationScheduler.identifier(for: maya, type: .birthday),
        ])

        settings.checkInNudgesEnabled = true
        await scheduler.refresh(settings: settings, now: now) { friends + [maya] }
        #expect(center.pending.keys.filter { $0.hasSuffix(".heartbeat") }.count == 3)
    }

    @Test func heartbeatsOfferTheTalkedAndLogActions() async throws {
        let center = FakeNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let settings = CircleSettings(defaults: defaults)
        let now = morning
        let friend = overdueConnections(1, before: now)[0]
        let maya = Connection(name: "Maya", birthday: day(3, from: now), circle: .inner, createdAt: now.addingTimeInterval(-days(5)))

        await scheduler.refresh(settings: settings, now: now) { [friend, maya] }

        let heartbeat = try #require(center.pending[NotificationScheduler.identifier(for: friend, type: .heartbeat)])
        #expect(heartbeat.content.categoryIdentifier == NotificationScheduler.heartbeatCategoryIdentifier)
        #expect(heartbeat.content.userInfo[NotificationScheduler.connectionKeyUserInfoKey] as? String == friend.reminderKey)
        // Birthdays carry the key but no actions — "We've talked" answers a check-in.
        let birthday = try #require(center.pending[NotificationScheduler.identifier(for: maya, type: .birthday)])
        #expect(birthday.content.categoryIdentifier.isEmpty)
        #expect(birthday.content.userInfo[NotificationScheduler.connectionKeyUserInfoKey] as? String == maya.reminderKey)

        let category = try #require(NotificationScheduler.notificationCategories.first {
            $0.identifier == NotificationScheduler.heartbeatCategoryIdentifier
        })
        let actions = category.actions
        #expect(actions.map(\.identifier) == [
            NotificationScheduler.talkedActionIdentifier, NotificationScheduler.logMomentActionIdentifier,
        ])
        // "We've talked" stays in the background; only "Log a moment" opens the app.
        #expect(!actions[0].options.contains(.foreground))
        #expect(actions[1].options.contains(.foreground))
    }

    // MARK: Birthday delivery

    @Test func birthdaySlotStaysInsideMorningWindowOnTheDay() throws {
        let createdAt = Date(timeIntervalSinceReferenceDate: 123_456_789)
        let now = calendar.startOfDay(for: .now)
        var slots: Set<Date> = []

        for offset in 1...30 {
            let target = calendar.date(byAdding: .day, value: offset, to: now)!
            let slot = try #require(NotificationScheduler.birthdayDeliveryDate(
                for: target, createdAt: createdAt, now: now
            ))
            #expect(calendar.isDate(slot, inSameDayAs: target))
            let hour = calendar.component(.hour, from: slot)
            #expect(hour >= NotificationScheduler.birthdayWindowStartHour && hour < 12)
            slots.insert(slot)
        }

        // The whole point of the fuzz: not every birthday fires at the same
        // minute. 30 deterministic draws from a 240-minute window collapsing
        // to one value would mean the seeding is broken.
        let minutes = slots.map {
            calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        }
        #expect(Set(minutes).count > 1)
    }

    @Test func birthdaySlotIsDeterministic() throws {
        let createdAt = Date(timeIntervalSinceReferenceDate: 42)
        let now = calendar.startOfDay(for: .now)
        let target = calendar.date(byAdding: .day, value: 3, to: now)!

        let first = NotificationScheduler.birthdayDeliveryDate(for: target, createdAt: createdAt, now: now)
        let second = NotificationScheduler.birthdayDeliveryDate(for: target, createdAt: createdAt, now: now)
        #expect(first != nil && first == second)
    }

    /// Regression: after the banner fired on the birthday itself, any later
    /// refresh that day (opening the app, logging a moment) used to roll the
    /// "today!" notification to the next morning — a day-late duplicate.
    @Test func passedBirthdaySlotIsDroppedNotRolledForward() {
        let createdAt = Date(timeIntervalSinceReferenceDate: 42)
        let target = calendar.startOfDay(for: .now) // the birthday is today

        // Refresh in the afternoon, after any possible slot in the window:
        // nothing gets scheduled — never "tomorrow".
        let afternoon = at(hour: 13, of: target)
        #expect(NotificationScheduler.birthdayDeliveryDate(
            for: target, createdAt: createdAt, now: afternoon
        ) == nil)

        // Refresh just after midnight on the day: the morning slot is still
        // ahead, so it schedules normally.
        let earlyMorning = calendar.date(bySettingHour: 0, minute: 30, second: 0, of: target)!
        let slot = NotificationScheduler.birthdayDeliveryDate(
            for: target, createdAt: createdAt, now: earlyMorning
        )
        #expect(slot != nil && calendar.isDate(slot!, inSameDayAs: target))
    }
}

// MARK: - Notification ledger

@MainActor
struct NotificationLedgerTests {

    private let now = Date(timeIntervalSince1970: 1_750_000_000)

    @Test func passedRequestsThatLeftTheQueueCountAsDelivered() {
        var ledger = NotificationLedger()
        ledger.scheduled = [
            "fired": .init(connectionKey: "a", type: .heartbeat, fireDate: now - 3_600, messageVariant: 2),
            "upcoming": .init(connectionKey: "b", type: .heartbeat, fireDate: now + 3_600, messageVariant: 0),
        ]

        ledger.recordDeliveries(pending: ["upcoming"], now: now)

        #expect(ledger.history["a"] == NudgeHistory(lastNudgeAt: now - 3_600, lastHeartbeatVariant: 2))
        #expect(ledger.history["b"] == nil)
        #expect(Set(ledger.scheduled.keys) == ["upcoming"])
    }

    @Test func birthdayDeliveryCountsAsANudgeButKeepsHeartbeatPhrasing() {
        var ledger = NotificationLedger()
        ledger.history["a"] = NudgeHistory(lastNudgeAt: now - days(20), lastHeartbeatVariant: 1)
        ledger.scheduled["birthday"] = .init(connectionKey: "a", type: .birthday, fireDate: now - 60, messageVariant: nil)

        ledger.recordDeliveries(pending: [], now: now)

        #expect(ledger.history["a"] == NudgeHistory(lastNudgeAt: now - 60, lastHeartbeatVariant: 1))
    }

    @Test func pruningForgetsDeletedConnections() {
        var ledger = NotificationLedger()
        ledger.history = ["kept": NudgeHistory(lastNudgeAt: now), "deleted": NudgeHistory(lastNudgeAt: now)]
        ledger.pruneHistory(keeping: ["kept"])
        #expect(Set(ledger.history.keys) == ["kept"])
    }

    @Test func persistsAcrossLaunches() {
        let defaults = makeIsolatedDefaults()
        #expect(NotificationLedger.load(from: defaults) == NotificationLedger())

        var ledger = NotificationLedger()
        ledger.scheduled["x"] = .init(connectionKey: "a", type: .milestone, fireDate: now, messageVariant: nil)
        ledger.history["a"] = NudgeHistory(lastNudgeAt: now - 60, lastHeartbeatVariant: 0)
        ledger.save(to: defaults)

        #expect(NotificationLedger.load(from: defaults) == ledger)
    }
}

// MARK: - Notification responses

@MainActor
@Suite(.sharedStore)
struct NotificationResponderTests {

    private let calendar = Calendar.current

    /// 07:00 on a fixed day — before the nudge window opens.
    private var morning: Date {
        calendar.date(bySettingHour: 7, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_750_000_000))!
    }

    private struct Harness {
        let context: ModelContext
        let center: FakeNotificationCenter
        let settings: CircleSettings
        let scheduler: NotificationScheduler
        let router: AppRouter
        let responder: NotificationResponder
    }

    private func makeHarness() throws -> Harness {
        let context = try TestStore.freshContext()
        let center = FakeNotificationCenter()
        let defaults = makeIsolatedDefaults()
        let settings = CircleSettings(defaults: defaults)
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let router = AppRouter()
        let responder = NotificationResponder(context: context, settings: settings, scheduler: scheduler, router: router)
        return Harness(context: context, center: center, settings: settings, scheduler: scheduler, router: router, responder: responder)
    }

    /// End to end: a heartbeat fires, the user answers "We've talked", and
    /// the next heartbeat is a full cadence away.
    @Test func weveTalkedRecordsContactAndPushesTheNextHeartbeatOut() async throws {
        let harness = try makeHarness()
        let maya = Connection(name: "Maya", circle: .frequent, createdAt: morning.addingTimeInterval(-days(60)))
        harness.context.insert(maya)
        try harness.context.save()

        await harness.scheduler.refresh(context: harness.context, settings: harness.settings, now: morning)
        let evening = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: morning)!
        #expect(harness.center.deliver(through: evening).count == 1)

        await harness.responder.handle(
            actionIdentifier: NotificationScheduler.talkedActionIdentifier,
            connectionKey: maya.reminderKey,
            now: evening
        )

        #expect(maya.lastContactAt == evening)
        #expect(maya.moments.isEmpty)
        let next = try #require(harness.center.pending[NotificationScheduler.identifier(for: maya, type: .heartbeat)])
        let nextDate = try #require(FakeNotificationCenter.fireDate(of: next))
        let earliest = calendar.date(byAdding: .day, value: 30 - 3, to: calendar.startOfDay(for: evening))!
        #expect(nextDate >= earliest)
    }

    @Test func logAMomentRoutesToTheComposerForThatConnection() async throws {
        let harness = try makeHarness()
        let maya = Connection(name: "Maya", circle: .frequent)
        harness.context.insert(maya)
        try harness.context.save()

        await harness.responder.handle(
            actionIdentifier: NotificationScheduler.logMomentActionIdentifier,
            connectionKey: maya.reminderKey
        )

        #expect(harness.router.pendingRoute == .newMoment(connectionKey: maya.reminderKey))
        #expect(maya.lastContactAt == nil)
        #expect(harness.context.connection(withReminderKey: maya.reminderKey) === maya)
    }

    @Test func plainTapOpensThatPersonsPage() async throws {
        let harness = try makeHarness()
        let maya = Connection(name: "Maya", circle: .frequent)
        harness.context.insert(maya)
        try harness.context.save()

        await harness.responder.handle(
            actionIdentifier: UNNotificationDefaultActionIdentifier, connectionKey: maya.reminderKey
        )

        #expect(harness.router.pendingRoute == .profile(connectionKey: maya.reminderKey))
        #expect(maya.lastContactAt == nil)
    }

    @Test func deletedConnectionsChangeNothing() async throws {
        let harness = try makeHarness()
        let maya = Connection(name: "Maya", circle: .frequent)
        harness.context.insert(maya)
        try harness.context.save()

        await harness.responder.handle(
            actionIdentifier: NotificationScheduler.talkedActionIdentifier, connectionKey: "deleted"
        )

        #expect(maya.lastContactAt == nil)
        #expect(harness.router.pendingRoute == nil)
        #expect(harness.center.pending.isEmpty)
    }
}

// MARK: - Routing (deep links, quick actions)

@MainActor
@Suite(.sharedStore)
struct RoutingTests {

    private func route(_ string: String) -> AppRouter.Route? {
        URL(string: string).flatMap(AppRouter.Route.init(url:))
    }

    @Test func parsesNookURLs() {
        #expect(route("nook://new-moment") == .newMoment(connectionKey: nil))
        #expect(route("nook://new-moment?connection=4f2a") == .newMoment(connectionKey: "4f2a"))
        #expect(route("nook://new-moment?connection=") == .newMoment(connectionKey: nil))
        #expect(route("nook://new-connection") == .newConnection)
        // Schemes are case-insensitive; hosts are matched the same way.
        #expect(route("NOOK://New-Connection") == .newConnection)
    }

    @Test func ignoresForeignAndUnknownURLs() {
        #expect(route("https://new-moment") == nil)
        #expect(route("nook://settings") == nil)
        #expect(route("nook:new-moment") == nil)
    }

    /// The widgets launch the app with exactly these; a misspelling would
    /// silently turn every widget tap into a plain app launch.
    @Test func widgetURLsRoute() {
        #expect(AppRouter.Route(url: DeepLink.newMoment) == .newMoment(connectionKey: nil))
        #expect(AppRouter.Route(url: DeepLink.newConnection) == .newConnection)
    }

    /// Info.plist and code must agree: every declared quick action routes,
    /// and the scheme the parser expects is registered.
    @Test func infoPlistDeclaresRoutableQuickActionsAndTheScheme() throws {
        let items = try #require(
            Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: Any]]
        )
        let routes = items.map { ($0["UIApplicationShortcutItemType"] as? String).flatMap(AppRouter.Route.init(shortcutType:)) }
        #expect(routes == [.newMoment(connectionKey: nil), .newConnection])

        let urlTypes = try #require(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        )
        #expect(urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } == [DeepLink.scheme])
    }

    @Test func routesResolveToSheets() throws {
        let context = try TestStore.freshContext()
        // An empty journal has nobody to attribute a moment to.
        #expect(ActiveSheet.resolving(.newMoment(connectionKey: nil), in: context)?.id == ActiveSheet.newConnection.id)

        let maya = Connection(name: "Maya", circle: .frequent)
        context.insert(maya)
        try context.save()

        #expect(ActiveSheet.resolving(.newMoment(connectionKey: nil), in: context)?.id == ActiveSheet.newMoment(nil).id)
        #expect(ActiveSheet.resolving(.newMoment(connectionKey: maya.reminderKey), in: context)?.id == ActiveSheet.newMoment(maya).id)
        #expect(ActiveSheet.resolving(.newConnection, in: context)?.id == ActiveSheet.newConnection.id)
        // Deleted since the banner or link was made: nothing to open.
        #expect(ActiveSheet.resolving(.newMoment(connectionKey: "deleted"), in: context) == nil)
        // A tapped notification navigates instead.
        #expect(ActiveSheet.resolving(.profile(connectionKey: maya.reminderKey), in: context) == nil)
    }
}

/// An isolated, empty `UserDefaults` suite.
private func makeIsolatedDefaults() -> UserDefaults {
    let suiteName = "nook-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
}

/// In-memory stand-in for `UNUserNotificationCenter`. Requests are keyed by
/// identifier like the real queue (re-adding replaces), and every async call
/// yields, so overlapping refreshes interleave the way they can on device.
@MainActor
private final class FakeNotificationCenter: NotificationCenterClient {
    var status: UNAuthorizationStatus = .authorized
    private(set) var pending: [String: UNNotificationRequest] = [:]
    private(set) var pendingReads = 0

    func authorizationStatus() async -> UNAuthorizationStatus {
        await Task.yield()
        return status
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        true
    }

    func pendingRequestIdentifiers() async -> [String] {
        pendingReads += 1
        await Task.yield()
        return Array(pending.keys)
    }

    func add(_ request: UNNotificationRequest) async throws {
        await Task.yield()
        pending[request.identifier] = request
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        for identifier in identifiers {
            pending[identifier] = nil
        }
    }

    static func fireDate(of request: UNNotificationRequest) -> Date? {
        (request.trigger as? UNCalendarNotificationTrigger)
            .flatMap { Calendar.current.date(from: $0.dateComponents) }
    }

    /// Plays iOS: everything due by `date` fires and leaves the queue.
    func deliver(through date: Date) -> [UNNotificationRequest] {
        let due = pending.values.filter { (Self.fireDate(of: $0) ?? .distantFuture) <= date }
        for request in due {
            pending[request.identifier] = nil
        }
        return due
    }
}

// MARK: - CSV backup

@MainActor
@Suite(.sharedStore)
struct CSVBackupTests {

    private let calendar = Calendar.current

    /// The header every backup carried before columns were added in Phase B
    /// (Oct 2026). Frozen here: files with it must import forever.
    private static let v1Header = "name,circle,birthday,partner,how_we_met,custom_field_label,custom_field_value,created_at,moment_date,moment_content,follow_up_topic,follow_up_date"

    /// Seeds the context with two connections — one fully loaded with two
    /// moments (contents deliberately full of CSV-hostile characters), one
    /// bare — and returns the exported CSV.
    private func seedAndExport(into context: ModelContext) throws -> String {
        let birthday = try #require(
            calendar.date(from: DateComponents(year: 2000, month: 3, day: 14))
        )
        let maya = Connection(
            name: "Maya \"M\", the 1st",
            birthday: birthday,
            birthYear: 1988,
            circle: .inner,
            partnerName: "Sam",
            howWeMet: "book club,\nback row",
            customFields: [
                CustomField(label: "Kids", value: "Two"),
                CustomField(label: "Allergies", value: "Nuts, \"all\" of them"),
                CustomField(label: "Tea", value: "Oolong\nno sugar"),
            ],
            nudgesMuted: true,
            lastContactAt: Date(timeIntervalSinceReferenceDate: 725_000_000.5),
            createdAt: Date(timeIntervalSinceReferenceDate: 700_000_000.123)
        )
        context.insert(maya)
        context.insert(Moment(
            date: Date(timeIntervalSinceReferenceDate: 710_000_000.456),
            content: "Said \"see you soon\",\nthen left early.",
            connection: maya
        ))
        context.insert(Moment(
            date: Date(timeIntervalSinceReferenceDate: 720_000_000),
            content: "Planned a trip",
            followUpTopic: "How was Lisbon?",
            followUpDate: Date(timeIntervalSinceReferenceDate: 730_000_000),
            connection: maya
        ))
        let alex = Connection(
            name: "Alex",
            circle: .acquaintance,
            createdAt: Date(timeIntervalSinceReferenceDate: 705_000_000)
        )
        context.insert(alex)
        try context.save()

        return CSVBackup.export([maya, alex])
    }

    @Test func exportRoundTripsThroughImport() throws {
        var context = try TestStore.freshContext()
        let csv = try seedAndExport(into: context)

        // Import into an emptied store — the fresh-device restore case.
        context = try TestStore.freshContext()
        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary == CSVBackup.ImportSummary(
            connectionsAdded: 2, momentsAdded: 2, rowsSkipped: 0
        ))

        let connections = try context.fetch(FetchDescriptor<Connection>())
        let maya = try #require(connections.first { $0.circle == .inner })
        let alex = try #require(connections.first { $0.circle == .acquaintance })

        #expect(maya.name == "Maya \"M\", the 1st")
        #expect(maya.partnerName == "Sam")
        #expect(maya.howWeMet == "book club,\nback row")
        #expect(maya.customFields == [
            CustomField(label: "Kids", value: "Two"),
            CustomField(label: "Allergies", value: "Nuts, \"all\" of them"),
            CustomField(label: "Tea", value: "Oolong\nno sugar"),
        ])
        #expect(maya.birthYear == 1988)
        #expect(maya.nudgesMuted)
        let lastContact = try #require(maya.lastContactAt)
        #expect(abs(lastContact.timeIntervalSinceReferenceDate - 725_000_000.5) < 0.01)
        let birthdayComponents = BirthdayDate.monthDay(of: try #require(maya.birthday))
        #expect(birthdayComponents.month == 3 && birthdayComponents.day == 14)

        #expect(maya.moments.count == 2)
        let withFollowUp = try #require(maya.moments.first { $0.followUpTopic != nil })
        #expect(withFollowUp.followUpTopic == "How was Lisbon?")
        #expect(withFollowUp.followUpDate != nil)
        let messy = try #require(maya.moments.first { $0.followUpTopic == nil })
        #expect(messy.content == "Said \"see you soon\",\nthen left early.")

        #expect(alex.name == "Alex")
        #expect(alex.birthday == nil && alex.birthYear == nil)
        #expect(alex.customFields.allSatisfy { $0.isBlank })
        #expect(alex.moments.isEmpty)
        #expect(!alex.nudgesMuted)
        #expect(alex.lastContactAt == nil)
    }

    /// Importing a backup into the store it came from must be a no-op —
    /// merge by (name, created_at), moments deduped by (date, content).
    @Test func reimportingIntoSameStoreAddsNothing() throws {
        let context = try TestStore.freshContext()
        let csv = try seedAndExport(into: context)

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary == CSVBackup.ImportSummary())
        #expect(try context.fetch(FetchDescriptor<Connection>()).count == 2)
        #expect(try context.fetch(FetchDescriptor<Moment>()).count == 2)
    }

    @Test func importingTwiceIsIdempotent() throws {
        var context = try TestStore.freshContext()
        let csv = try seedAndExport(into: context)

        context = try TestStore.freshContext()
        try CSVBackup.importCSV(csv, into: context)
        let second = try CSVBackup.importCSV(csv, into: context)
        #expect(second == CSVBackup.ImportSummary())
    }

    /// Regression: files re-saved with Windows line endings parsed as one
    /// giant header row, imported nothing, and reported "nothing new".
    @Test func windowsLineEndingsImport() throws {
        var context = try TestStore.freshContext()
        let csv = try seedAndExport(into: context).replacingOccurrences(of: "\n", with: "\r\n")

        context = try TestStore.freshContext()
        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary == CSVBackup.ImportSummary(connectionsAdded: 2, momentsAdded: 2, rowsSkipped: 0))
        #expect(CSVBackup.parse("a,b\r\n1,\"x\r\ny\"\r2,\n") == [["a", "b"], ["1", "x\r\ny"], ["2", ""]])
    }

    /// Fixing a typo or a name after a backup used to make importing it add
    /// the old version as a copy.
    @Test func editsSinceTheBackupAreNotDuplicated() throws {
        let context = try TestStore.freshContext()
        let csv = try seedAndExport(into: context)
        let maya = try #require(try context.fetch(FetchDescriptor<Connection>()).first { $0.circle == .inner })
        maya.name = "Maya Lindqvist"
        let trip = try #require(maya.moments.first { $0.content == "Planned a trip" })
        trip.content = "Planned the Lisbon trip"
        try context.save()

        #expect(try CSVBackup.importCSV(csv, into: context) == CSVBackup.ImportSummary())
        #expect(maya.name == "Maya Lindqvist")
        #expect(trip.content == "Planned the Lisbon trip")
        #expect(try context.fetch(FetchDescriptor<Moment>()).count == 2)
    }

    /// Matching by timestamp must not merge what's really separate: people
    /// created at the same instant, or several moments noted for one time.
    @Test func sharedTimestampsStaySeparate() throws {
        let context = try TestStore.freshContext()
        let csv = "name,circle,created_at,moment_date,moment_content\n"
            + "Maya,often,2026-01-01T10:00:00Z,2026-01-05T00:00:00Z,Coffee\n"
            + "Maya,often,2026-01-01T10:00:00Z,2026-01-05T00:00:00Z,Cinema\n"
            + "Alex,often,2026-01-01T10:00:00Z,,\n"

        let first = try CSVBackup.importCSV(csv, into: context)
        #expect(first == CSVBackup.ImportSummary(connectionsAdded: 2, momentsAdded: 2, rowsSkipped: 0))
        #expect(try CSVBackup.importCSV(csv, into: context) == CSVBackup.ImportSummary())

        // One of two same-time moments reworded: the other still matches itself.
        let cinema = try #require(try context.fetch(FetchDescriptor<Moment>()).first { $0.content == "Cinema" })
        cinema.content = "Cinema, then ramen"
        #expect(try CSVBackup.importCSV(csv, into: context) == CSVBackup.ImportSummary())
        #expect(try context.fetch(FetchDescriptor<Moment>()).count == 2)
    }

    @Test func malformedRowsAreSkippedNotFatal() throws {
        let context = try TestStore.freshContext()
        let csv = Self.v1Header + "\n"
            + "Maya,inner,,,,,,,,,,\n"          // valid, minimal
            + ",inner,,,,,,,,,,\n"              // no name
            + "Alex,bestie,,,,,,,,,,\n"         // unknown circle
            + "Sam,frequent\n"                  // wrong column count
            + "\n"                              // blank line (ignored)

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary.connectionsAdded == 1)
        #expect(summary.rowsSkipped == 3)
        let saved = try context.fetch(FetchDescriptor<Connection>())
        #expect(saved.map(\.name) == ["Maya"])
    }

    /// Backups exported before the circle rename (Inner/Frequent/Distant/
    /// Acquaintance) must keep importing alongside the current names.
    @Test func legacyCircleNamesStillImport() throws {
        let context = try TestStore.freshContext()
        let csv = Self.v1Header + "\n"
            + "Maya,acquaintance,,,,,,,,,,\n"    // pre-rename export
            + "Alex,rarely,,,,,,,,,,\n"          // current export
            + "Sam,distant,,,,,,,,,,\n"
            + "Ana,3,,,,,,,,,,\n"                // raw value fallback

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary.connectionsAdded == 4)
        #expect(summary.rowsSkipped == 0)
        let circles = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<Connection>())
                .map { ($0.name, $0.circle) }
        )
        #expect(circles["Maya"] == .acquaintance)
        #expect(circles["Alex"] == .acquaintance)
        #expect(circles["Sam"] == .distant)
        #expect(circles["Ana"] == .acquaintance)
    }

    @Test func foreignFileIsRejected() throws {
        let context = try TestStore.freshContext()
        #expect(throws: CSVBackup.ImportError.self) {
            try CSVBackup.importCSV("a,b,c\n1,2,3\n", into: context)
        }
    }

    /// A complete pre-Phase-B backup row — vault fields, a follow-up — still
    /// imports, with the newer fields at their defaults.
    @Test func v1BackupImportsWithDefaultsForNewerColumns() throws {
        let context = try TestStore.freshContext()
        let csv = Self.v1Header + "\n"
            + "Maya,often,03-14,Sam,Book club,Kids,Two,2025-01-01T09:00:00.000Z,"
            + "2025-06-01T18:30:00.000Z,Dinner,How was Lisbon?,2025-06-15T09:00:00.000Z\n"

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary == CSVBackup.ImportSummary(connectionsAdded: 1, momentsAdded: 1, rowsSkipped: 0))
        let maya = try #require(try context.fetch(FetchDescriptor<Connection>()).first)
        #expect(maya.circle == .frequent)
        #expect(maya.partnerName == "Sam")
        #expect(maya.customFieldValue == "Two")
        #expect(maya.customFields.dropFirst().allSatisfy { $0.isBlank })
        #expect(maya.birthYear == nil)
        #expect(!maya.nudgesMuted)
        #expect(maya.lastContactAt == nil)
        #expect(maya.moments.first?.followUpTopic == "How was Lisbon?")
    }

    /// Columns resolve by name: any order, unknown extras ignored, missing
    /// optional ones read as empty.
    @Test func columnsResolveByNameInAnyOrderWithExtrasAndGaps() throws {
        let context = try TestStore.freshContext()
        let csv = "Moment_Content,favorite_color,Circle,NAME,nudges_muted,moment_date\n"
            + "Coffee,teal,rarely,Maya,yes,2026-01-05T10:00:00Z\n"
            + ",green,often,Alex,,\n"

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary == CSVBackup.ImportSummary(connectionsAdded: 2, momentsAdded: 1, rowsSkipped: 0))
        let connections = try context.fetch(FetchDescriptor<Connection>())
        let maya = try #require(connections.first { $0.name == "Maya" })
        let alex = try #require(connections.first { $0.name == "Alex" })
        #expect(maya.circle == .acquaintance)
        #expect(maya.nudgesMuted)
        #expect(maya.birthday == nil)
        #expect(maya.moments.map(\.content) == ["Coffee"])
        #expect(alex.circle == .frequent)
        #expect(!alex.nudgesMuted)
        #expect(alex.moments.isEmpty)
    }

    @Test func fileMissingARequiredColumnIsRejected() throws {
        let context = try TestStore.freshContext()
        #expect(throws: CSVBackup.ImportError.self) {
            try CSVBackup.importCSV("name,birthday,created_at\nMaya,03-14,\n", into: context)
        }
        #expect(try context.fetch(FetchDescriptor<Connection>()).isEmpty)
    }

    /// Matched connections keep their vault fields, but a later "We've
    /// talked" in the file is a fact like a moment: the newer date wins.
    @Test func newerContactDateMergesIntoAnExistingConnection() throws {
        let context = try TestStore.freshContext()
        let createdAt = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let older = Date(timeIntervalSinceReferenceDate: 710_000_000)
        let newer = Date(timeIntervalSinceReferenceDate: 720_000_000)
        let maya = Connection(name: "Maya", circle: .frequent, lastContactAt: older, createdAt: createdAt)
        context.insert(maya)
        try context.save()

        func backup(lastContact: Date, muted: Bool) -> String {
            let twin = Connection(
                name: "Maya", circle: .distant, nudgesMuted: muted, lastContactAt: lastContact, createdAt: createdAt
            )
            return CSVBackup.export([twin])
        }

        try CSVBackup.importCSV(backup(lastContact: newer, muted: true), into: context)
        #expect(maya.lastContactAt.map { abs($0.timeIntervalSince(newer)) < 0.01 } == true)
        #expect(maya.circle == .frequent)
        #expect(!maya.nudgesMuted)

        try CSVBackup.importCSV(backup(lastContact: older, muted: true), into: context)
        #expect(maya.lastContactAt.map { abs($0.timeIntervalSince(newer)) < 0.01 } == true)
        #expect(try context.fetch(FetchDescriptor<Connection>()).count == 1)
    }

    /// The follow-up invariant holds on import: a topic without a date (or
    /// vice versa) comes in as a plain moment, not a half-filled follow-up.
    @Test func incompleteFollowUpImportsAsPlainMoment() throws {
        let context = try TestStore.freshContext()
        let csv = Self.v1Header + "\n"
            + "Maya,inner,,,,,,,2026-01-05T10:00:00Z,Coffee,topic without a date,\n"

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary.momentsAdded == 1)
        let moment = try #require(try context.fetch(FetchDescriptor<Moment>()).first)
        #expect(moment.followUpTopic == nil)
        #expect(moment.followUpDate == nil)
    }

    /// A known birth year travels as "yyyy-MM-dd"; without one the column
    /// stays "MM-dd", like every backup before birth years.
    @Test func birthdayColumnCarriesTheYearOnlyWhenKnown() throws {
        let birthday = try #require(BirthdayDate.storageDate(month: 3, day: 14))
        let csv = CSVBackup.export([
            Connection(name: "Maya", birthday: birthday, birthYear: 1990, circle: .frequent,
                       createdAt: Date(timeIntervalSinceReferenceDate: 700_000_000)),
            Connection(name: "Alex", birthday: birthday, circle: .frequent,
                       createdAt: Date(timeIntervalSinceReferenceDate: 700_000_001)),
        ])
        let rows = CSVBackup.parse(csv)
        let column = try #require(rows.first?.firstIndex(of: "birthday"))
        #expect(rows[1][column] == "1990-03-14")
        #expect(rows[2][column] == "03-14")
    }

    @Test func birthYearsImportOnlyWhenTheyFitTheDay() throws {
        let context = try TestStore.freshContext()
        let csv = "name,circle,birthday\n"
            + "Maya,often,1990-03-14\n"     // year known
            + "Alex,often,03-14\n"          // year-less, like every older backup
            + "Sam,often,1999-02-29\n"      // no Feb 29 in 1999: year dropped, day kept
            + "Ana,often,13-45\n"           // no such day: no birthday at all

        let summary = try CSVBackup.importCSV(csv, into: context)
        #expect(summary.connectionsAdded == 4)
        let byName = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<Connection>()).map { ($0.name, $0) }
        )
        #expect(byName["Maya"]?.birthYear == 1990)
        #expect(byName["Alex"]?.birthday != nil)
        #expect(byName["Alex"]?.birthYear == nil)
        let sam = try #require(byName["Sam"])
        #expect(sam.birthYear == nil)
        let samDay = BirthdayDate.monthDay(of: try #require(sam.birthday))
        #expect(samDay.month == 2 && samDay.day == 29)
        #expect(byName["Ana"]?.birthday == nil)
    }

    /// Custom-field columns resolve by name like the rest, and a gap in the
    /// file closes up instead of leaving an empty row.
    @Test func customFieldColumnsImportAndCloseUpGaps() throws {
        let context = try TestStore.freshContext()
        let csv = "name,circle,custom_field_label,custom_field_value,custom_field_3_label,custom_field_3_value\n"
            + "Maya,often,Kids,Two,Tea,Oolong\n"

        try CSVBackup.importCSV(csv, into: context)
        let maya = try #require(try context.fetch(FetchDescriptor<Connection>()).first)
        #expect(maya.customFields == [
            CustomField(label: "Kids", value: "Two"),
            CustomField(label: "Tea", value: "Oolong"),
            CustomField(),
        ])
    }
}

// MARK: - Custom fields

@MainActor
struct CustomFieldTests {

    @Test func slotsPadToTheMaximumAndDropExtras() {
        #expect(CustomField.slots([]) == Array(repeating: CustomField(), count: CustomField.maxCount))
        let four = (1...4).map { CustomField(label: "L\($0)", value: "V\($0)") }
        #expect(CustomField.slots(four) == Array(four.prefix(3)))
    }

    @Test func compactingMovesFilledRowsUpOverEmptiedOnes() {
        let fields = [
            CustomField(label: "Kids", value: "Two"),
            CustomField(label: "  ", value: nil), // emptied, a stray space left
            CustomField(label: "Tea", value: "Oolong"),
        ]
        #expect(CustomField.compacted(fields) == [
            CustomField(label: "Kids", value: "Two"),
            CustomField(label: "Tea", value: "Oolong"),
            CustomField(),
        ])
    }

    /// Only rows blank on both sides close up; a half-filled one is kept.
    @Test func halfFilledRowsSurviveCompaction() {
        let fields = [
            CustomField(),
            CustomField(label: nil, value: "kept"),
            CustomField(label: "Label only", value: nil),
        ]
        #expect(CustomField.compacted(fields) == [
            CustomField(label: nil, value: "kept"),
            CustomField(label: "Label only", value: nil),
            CustomField(),
        ])
    }

    /// Once editing ends, a row left without a label goes — its value was
    /// hidden already — and the rows below move up.
    @Test func tidyingRemovesUnnamedRows() {
        let fields = [
            CustomField(label: nil, value: "hidden once the label was cleared"),
            CustomField(label: "Kids", value: nil),
            CustomField(label: "Tea", value: "Oolong"),
        ]
        #expect(CustomField.tidied(fields) == [
            CustomField(label: "Kids", value: nil),
            CustomField(label: "Tea", value: "Oolong"),
            CustomField(),
        ])
    }

    @Test func whitespaceNeitherNamesNorFillsARow() {
        #expect(!CustomField(label: "   ").isNamed)
        #expect(CustomField(label: "Kids").isNamed)
        #expect(CustomField(label: " ", value: "\n").isBlank)
    }

    @Test func facadeMapsSlotsOntoTheFlatAttributes() {
        let connection = Connection(
            name: "Maya", circle: .frequent, customFields: [CustomField(label: "Kids", value: "Two")]
        )
        #expect(connection.customFields.count == CustomField.maxCount)

        var fields = connection.customFields
        fields[2] = CustomField(label: "Tea", value: "Oolong")
        connection.customFields = fields
        #expect(connection.customFieldLabel == "Kids")
        #expect(connection.customField2Label == nil)
        #expect(connection.customField3Label == "Tea")
        #expect(connection.customField3Value == "Oolong")
    }
}

// MARK: - Birthdays: dates, typed entry, display

@MainActor
struct BirthdayTests {

    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    @Test func februaryHas29DaysOnlyWithoutAYearOrInALeapYear() {
        #expect(BirthdayDate.daysInMonth(2, year: nil) == 29)
        #expect(BirthdayDate.daysInMonth(2, year: 2000) == 29)
        #expect(BirthdayDate.daysInMonth(2, year: 1999) == 28)
        #expect(BirthdayDate.daysInMonth(2, year: 1900) == 28) // century rule
        #expect(BirthdayDate.daysInMonth(4, year: 1990) == 30)
    }

    @Test func fullDateNeverRollsAnImpossibleDayOver() throws {
        #expect(BirthdayDate.fullDate(month: 2, day: 29, year: 1999) == nil)
        let leapDay = try #require(BirthdayDate.fullDate(month: 2, day: 29, year: 1996))
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: leapDay)
        #expect(parts.year == 1996 && parts.month == 2 && parts.day == 29)
    }

    /// Regression: birthdays were midnight wherever they were entered and read
    /// in the phone's zone, so traveling west moved them a day early. Dates
    /// already stored that way must read right too.
    @Test func birthdaysSurviveTravel() throws {
        func calendar(in zone: String) throws -> Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            return calendar
        }
        let berlin = try calendar(in: "Europe/Berlin")
        let storedByOldBuilds = try #require(berlin.date(from: DateComponents(year: 2000, month: 3, day: 12)))
        let stored = try #require(BirthdayDate.storageDate(month: 3, day: 12))

        for birthday in [stored, storedByOldBuilds] {
            let maya = Connection(name: "Maya", birthday: birthday, circle: .inner)
            #expect(CSVBackup.export([maya]).contains(",03-12,"))
            for zone in ["Europe/Berlin", "Europe/London", "America/Los_Angeles", "Asia/Tokyo", "Pacific/Auckland"] {
                let local = try calendar(in: zone)
                let january = try #require(local.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 9)))
                let next = try #require(RhythmEngine(calendar: local).nextBirthday(for: maya, from: january))
                let day = local.dateComponents([.month, .day], from: next)
                #expect(day.month == 3 && day.day == 12, "\(zone)")
            }
        }
    }

    @Test func ageCountsCompletedYears() throws {
        let birthday = try #require(BirthdayDate.storageDate(month: 3, day: 12))
        let dayBefore = try date(2026, 3, 11)
        let birthdayItself = try date(2026, 3, 12)
        let beforeBirth = try date(1989, 1, 1)
        #expect(BirthdayDate.age(birthday: birthday, year: 1990, at: dayBefore) == 35)
        #expect(BirthdayDate.age(birthday: birthday, year: 1990, at: birthdayItself) == 36)
        #expect(BirthdayDate.age(birthday: birthday, year: 1990, at: beforeBirth) == nil)
    }

    @Test func connectionAgeNeedsBothBirthdayAndYear() {
        let connection = Connection(name: "Maya", birthYear: 1990, circle: .inner)
        #expect(connection.birthDate() == nil)
        #expect(connection.age(at: .now) == nil)
    }

    @Test func birthdayRowShowsYearAndAgeOnlyWhenKnown() throws {
        let birthday = try #require(BirthdayDate.storageDate(month: 3, day: 12))
        let now = try date(2026, 10, 12)
        let withYear = BirthdayRow.text(for: birthday, year: 1990, now: now)
        #expect(withYear.contains("1990"))
        #expect(withYear.hasSuffix(" · 36"))
        let withoutYear = BirthdayRow.text(for: birthday, year: nil, now: now)
        #expect(!withoutYear.contains("·"))
        #expect(!withoutYear.contains("2000")) // the storage year never shows
    }

    @Test func typedFieldsFollowTheLocaleDateOrder() {
        #expect(TypedBirthday.fieldOrder(for: Locale(identifier: "en_US")) == [.month, .day, .year])
        #expect(TypedBirthday.fieldOrder(for: Locale(identifier: "de_DE")) == [.day, .month, .year])
        #expect(TypedBirthday.fieldOrder(for: Locale(identifier: "ja_JP")) == [.year, .month, .day])
    }

    @Test func typedInputKeepsDigitsWithinTheFieldLength() {
        #expect(TypedBirthday.sanitized("1a2", for: .day) == "12")
        #expect(TypedBirthday.sanitized("123", for: .month) == "12")
        #expect(TypedBirthday.sanitized("199012", for: .year) == "1990")
        #expect(TypedBirthday.sanitized("١٢", for: .day) == "12") // Arabic-Indic digits
    }

    @Test func aFieldIsFilledOnceNoFurtherDigitCouldFollow() {
        var typed = TypedBirthday()
        typed.day = "3"
        #expect(!typed.isFilled(.day)) // could still become 30 or 31
        typed.day = "4"
        #expect(typed.isFilled(.day))
        typed.month = "1"
        #expect(!typed.isFilled(.month)) // could still become 10–12
        typed.month = "2"
        #expect(typed.isFilled(.month))
        typed.year = "199"
        #expect(!typed.isFilled(.year))
        typed.year = "1990"
        #expect(typed.isFilled(.year))
    }

    @Test func typedDateResolvesOnlyWhenItIsReal() throws {
        let now = try date(2026, 10, 12)
        func resolve(day: String, month: String, year: String = "") -> BirthdayParts? {
            var typed = TypedBirthday()
            typed.day = day
            typed.month = month
            typed.year = year
            return typed.resolved(now: now)
        }
        #expect(resolve(day: "12", month: "3") == BirthdayParts(month: 3, day: 12, year: nil))
        #expect(resolve(day: "12", month: "03", year: "1990") == BirthdayParts(month: 3, day: 12, year: 1990))
        #expect(resolve(day: "29", month: "2") == BirthdayParts(month: 2, day: 29, year: nil))
        #expect(resolve(day: "29", month: "2", year: "1996") != nil)
        #expect(resolve(day: "29", month: "2", year: "1999") == nil)
        #expect(resolve(day: "31", month: "4") == nil)
        #expect(resolve(day: "1", month: "13") == nil)
        #expect(resolve(day: "0", month: "1") == nil)
        #expect(resolve(day: "12", month: "3", year: "199") == nil)  // year unfinished
        #expect(resolve(day: "12", month: "3", year: "2027") == nil) // not born yet
        #expect(resolve(day: "12", month: "3", year: "1899") == nil)
        #expect(resolve(day: "", month: "3") == nil)
    }
}

// MARK: - Backup awareness

@MainActor
@Suite(.sharedStore)
struct BackupStatusTests {

    private let calendar = Calendar.current
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func daysAgo(_ count: Int) -> Date {
        calendar.date(byAdding: .day, value: -count, to: now)!
    }

    /// A connection added `addedDaysAgo`, with one moment per entry in
    /// `momentsDaysAgo`.
    private func connection(
        in context: ModelContext, addedDaysAgo: Int, momentsDaysAgo: [Int] = []
    ) -> Connection {
        let connection = Connection(name: "Maya", circle: .frequent, createdAt: daysAgo(addedDaysAgo))
        context.insert(connection)
        for days in momentsDaysAgo {
            context.insert(Moment(date: daysAgo(days), content: "Coffee", connection: connection))
        }
        return connection
    }

    @Test func emptyJournalNeverAsks() {
        let status = BackupStatus(defaults: makeIsolatedDefaults())
        #expect(!status.isReminderDue(for: [], now: now, calendar: calendar))
    }

    /// Never exported: everything is unbacked, and the card waits until the
    /// journal is a month old.
    @Test func neverExportedJournalAsksOnceItIsAMonthOld() throws {
        let context = try TestStore.freshContext()
        let status = BackupStatus(defaults: makeIsolatedDefaults())

        let young = connection(in: context, addedDaysAgo: 29, momentsDaysAgo: [1])
        #expect(!status.isReminderDue(for: [young], now: now, calendar: calendar))

        let month = connection(in: context, addedDaysAgo: 30)
        #expect(status.isReminderDue(for: [young, month], now: now, calendar: calendar))
    }

    @Test func oldExportWithNothingNewDoesNotAsk() throws {
        let context = try TestStore.freshContext()
        let status = BackupStatus(defaults: makeIsolatedDefaults())
        let maya = connection(in: context, addedDaysAgo: 200, momentsDaysAgo: [100, 60])
        status.recordExport(at: daysAgo(50))

        #expect(!status.isReminderDue(for: [maya], now: now, calendar: calendar))
    }

    @Test func momentAfterAMonthOldExportAsks() throws {
        let context = try TestStore.freshContext()
        let status = BackupStatus(defaults: makeIsolatedDefaults())
        let maya = connection(in: context, addedDaysAgo: 200, momentsDaysAgo: [100, 3])

        status.recordExport(at: daysAgo(29))
        #expect(!status.isReminderDue(for: [maya], now: now, calendar: calendar))

        status.recordExport(at: daysAgo(30))
        #expect(status.isReminderDue(for: [maya], now: now, calendar: calendar))
    }

    /// Someone added since the export is new data too, even before their
    /// first moment.
    @Test func connectionAddedAfterTheExportAsks() throws {
        let context = try TestStore.freshContext()
        let status = BackupStatus(defaults: makeIsolatedDefaults())
        let maya = connection(in: context, addedDaysAgo: 200, momentsDaysAgo: [100])
        status.recordExport(at: daysAgo(40))
        #expect(!status.isReminderDue(for: [maya], now: now, calendar: calendar))

        let alex = connection(in: context, addedDaysAgo: 5)
        #expect(status.isReminderDue(for: [maya, alex], now: now, calendar: calendar))
    }

    /// Dismissing snoozes the card for the same month-long interval.
    @Test func dismissingSnoozesForAMonth() throws {
        let context = try TestStore.freshContext()
        let status = BackupStatus(defaults: makeIsolatedDefaults())
        let maya = connection(in: context, addedDaysAgo: 200, momentsDaysAgo: [2])
        status.recordExport(at: daysAgo(90))
        #expect(status.isReminderDue(for: [maya], now: now, calendar: calendar))

        status.dismissReminder(at: daysAgo(10))
        #expect(!status.isReminderDue(for: [maya], now: now, calendar: calendar))

        status.dismissReminder(at: daysAgo(30))
        #expect(status.isReminderDue(for: [maya], now: now, calendar: calendar))
    }

    @Test func persistsAcrossLaunches() {
        let defaults = makeIsolatedDefaults()
        let fresh = BackupStatus(defaults: defaults)
        #expect(fresh.lastExportAt == nil)
        #expect(fresh.reminderDismissedAt == nil)

        fresh.recordExport(at: daysAgo(3))
        fresh.dismissReminder(at: daysAgo(1))

        let reloaded = BackupStatus(defaults: defaults)
        #expect(reloaded.lastExportAt == daysAgo(3))
        #expect(reloaded.reminderDismissedAt == daysAgo(1))
    }
}

// MARK: - Line breaks

@MainActor
struct LineBreaksTests {

    @Test func textWithoutBreaksIsLeftAlone() {
        #expect(LineBreaks.removed(from: "Mia and Tom", before: "Mia and To") == nil)
    }

    /// Return anywhere in the text gives back exactly what was there.
    @Test func returnKeyRestoresTheTextExactly() throws {
        let atEnd = try #require(LineBreaks.removed(from: "Mia and Tom\n", before: "Mia and Tom"))
        #expect(atEnd.text == "Mia and Tom" && atEnd.wasReturnKey)
        let midText = try #require(LineBreaks.removed(from: "Mia and\n Tom", before: "Mia and Tom"))
        #expect(midText.text == "Mia and Tom" && midText.wasReturnKey)
    }

    @Test func pastedBreaksBecomeSpaces() throws {
        let pasted = try #require(LineBreaks.removed(from: "Mia\nTom\n\nLeo", before: ""))
        #expect(pasted.text == "Mia Tom Leo")
        #expect(!pasted.wasReturnKey)
    }
}

// MARK: - Moment dates

struct MomentDateTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func text(_ year: Int, _ month: Int, _ day: Int, _ locale: String) throws -> String {
        let date = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 23)))
        return MomentDate.full(date, locale: Locale(identifier: locale), calendar: calendar)
    }

    @Test func englishSpellsTheDayAsAnOrdinal() throws {
        #expect(try text(2026, 8, 9, "en_US") == "Sunday, August 9th 2026")
        #expect(try text(2026, 8, 1, "en_US") == "Saturday, August 1st 2026")
        #expect(try text(2026, 8, 11, "en_US") == "Tuesday, August 11th 2026")
        #expect(try text(2026, 8, 22, "en_US") == "Saturday, August 22nd 2026")
        #expect(try text(2026, 8, 23, "en_US") == "Sunday, August 23rd 2026")
    }

    @Test func dayFirstRegionsKeepTheirOrder() throws {
        #expect(try text(2026, 8, 9, "en_GB") == "Sunday, 9th August 2026")
        #expect(try text(2026, 8, 9, "en_DE") == "Sunday, 9th August 2026")
    }

    @Test func otherLanguagesUseTheSystemsFullDate() throws {
        #expect(try text(2026, 8, 9, "de_DE") == "Sonntag, 9. August 2026")
    }
}
