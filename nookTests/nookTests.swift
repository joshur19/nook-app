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
            favoriteThings: "Oolong tea",
            howWeMet: "College roommate"
        )
        context.insert(connection)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Connection>())
        #expect(fetched.count == 1)
        let saved = try #require(fetched.first)
        #expect(saved.name == "Alex")
        #expect(saved.circle == .frequent)
        #expect(saved.partnerName == "Sam")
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
}
