import Foundation
import SwiftData

enum SampleData {
    static func previewContainer() -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try! ModelContainer(
            for: Connection.self,
            Moment.self,
            configurations: configuration
        )

        let context = container.mainContext

        if (try? context.fetch(FetchDescriptor<Connection>()))?.isEmpty ?? true {
            seed(in: context)
        }

        return container
    }

    private static func seed(in context: ModelContext) {
        let alex = Connection(
            name: "Alex",
            circle: .inner,
            howWeMet: "College roommate",
            customFields: [CustomField(label: "Favorite tea", value: "Oolong")],
            createdAt: .now.addingTimeInterval(-60 * 60 * 24 * 90)
        )

        let maya = Connection(
            name: "Maya",
            birthday: BirthdayDate.storageDate(month: 3, day: 12),
            birthYear: 1990,
            circle: .frequent,
            howWeMet: "Met at a friend's dinner",
            customFields: [
                CustomField(label: "Kids", value: "Emma & Leo"),
                CustomField(label: "Allergies", value: "Peanuts"),
            ],
            createdAt: .now.addingTimeInterval(-60 * 60 * 24 * 45)
        )

        let alexMoment = Moment(
            date: .now.addingTimeInterval(-60 * 60 * 24 * 7),
            content: "Talked about how they're settling into the new job.",
            followUpTopic: "Ask how the first big project went",
            followUpDate: Calendar.current.date(byAdding: .day, value: 14, to: .now),
            connection: alex
        )

        let mayaMoment = Moment(
            date: .now.addingTimeInterval(-60 * 60 * 24 * 30),
            content: "Caught up over coffee, talked about upcoming move.",
            followUpTopic: "Check in after the move",
            followUpDate: Calendar.current.date(byAdding: .day, value: 30, to: .now),
            connection: maya
        )

        context.insert(alex)
        context.insert(maya)
        context.insert(alexMoment)
        context.insert(mayaMoment)

        try? context.save()
    }
}

