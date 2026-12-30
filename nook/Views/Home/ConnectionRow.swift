import SwiftUI

struct ConnectionRow: View {
    let connection: Connection

    private var subtitle: String {
        guard let latest = connection.latestMoment else {
            return "Log your first moment"
        }
        let formatted = latest.date.formatted(date: .abbreviated, time: .omitted)
        return "Last moment · \(formatted)"
    }

    var body: some View {
        // No circle badge: the card's header already says it.
        VStack(alignment: .leading, spacing: 4) {
            Text(connection.name)
                // Bold: at list size the serif's thin strokes look skinny.
                .font(.nookHeadline(weight: .bold))
                .foregroundStyle(.primary)

            // One line always, so every row keeps the same height.
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color.nookMuted)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    ConnectionRow(
        connection: Connection(
            name: "Alex",
            birthday: nil,
            circle: .frequent,
            partnerName: "Sam",
            howWeMet: "College roommate",
            customFields: [CustomField(label: "Favorite tea", value: "Oolong")]
        )
    )
}
