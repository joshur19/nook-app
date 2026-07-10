import Testing
import Foundation
import SwiftData
import SwiftUI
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

private func days(_ count: Double) -> TimeInterval {
    count * 24 * 60 * 60
}

// MARK: - Model persistence

@MainActor
struct ConnectionPersistenceTests {

    @Test func savesAndFetchesConnection() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(
            name: "Alex",
            birthday: Date(timeIntervalSince1970: 0),
            circle: .frequent,
            partnerName: "Sam",
            howWeMet: "College roommate",
            customFieldLabel: "Favorite tea",
            customFieldValue: "Oolong"
        )
        context.insert(connection)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Connection>())
        #expect(fetched.count == 1)
        let saved = try #require(fetched.first)
        #expect(saved.name == "Alex")
        #expect(saved.circle == .frequent)
        #expect(saved.partnerName == "Sam")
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
struct ConnectionDerivedHelperTests {

    @Test func latestMomentPicksMostRecent() throws {
        let context = try TestStore.freshContext()

        let connection = Connection(name: "Alex", circle: .frequent)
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
struct RhythmEngineTests {

    /// A fixed reference "now" so every calculation is reproducible.
    private let now = Date(timeIntervalSince1970: 1_750_000_000)

    private func makeEngine(
        intervalDays: @escaping (nook.Circle) -> Int? = { $0.baseDaysBetweenHeartbeats }
    ) -> RhythmEngine {
        RhythmEngine(dateProvider: FixedDateProvider(now: now), intervalDays: intervalDays)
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
        connection.birthday = heartbeatDate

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

    @Test func labelFallsBackToDefaultWhenCleared() throws {
        let settings = CircleSettings(defaults: try isolatedDefaults())
        settings.innerLabel = "   "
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
struct NotificationSchedulerTests {

    private let calendar = Calendar.current

    private func at(hour: Int, of day: Date) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
    }

    @Test func futureTargetDeliversMidMorningOnTargetDay() {
        let now = Date.now
        let target = now.addingTimeInterval(days(5))
        let delivery = NotificationScheduler.deliveryDate(for: target, now: now)
        #expect(delivery == at(hour: NotificationScheduler.deliveryHour, of: target))
    }

    @Test func overdueTargetDeliversAtNextSlot() {
        let overdue = Date.now.addingTimeInterval(-days(10))

        // Before today's slot: fires today at the delivery hour.
        let earlyNow = at(hour: NotificationScheduler.deliveryHour - 2, of: .now)
        #expect(
            NotificationScheduler.deliveryDate(for: overdue, now: earlyNow)
                == at(hour: NotificationScheduler.deliveryHour, of: earlyNow)
        )

        // After today's slot: rolls over to tomorrow.
        let lateNow = at(hour: NotificationScheduler.deliveryHour + 2, of: .now)
        let tomorrowSlot = calendar.date(
            byAdding: .day, value: 1,
            to: at(hour: NotificationScheduler.deliveryHour, of: lateNow)
        )!
        #expect(NotificationScheduler.deliveryDate(for: overdue, now: lateNow) == tomorrowSlot)
    }
}
