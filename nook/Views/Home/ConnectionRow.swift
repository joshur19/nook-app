import SwiftUI

struct ConnectionRow: View {
    let connection: Connection
    @Environment(CircleSettings.self) private var circleSettings

    private var subtitle: String {
        if let latest = connection.latestMoment {
            let formatted = latest.date.formatted(date: .abbreviated, time: .omitted)
            return "Last moment · \(formatted)"
        }
        return "Tap to start their story"
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(connection.name)
                    .font(.nookHeadline())
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(circleSettings.label(for: connection.circle))
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(circleSettings.color(for: connection.circle).opacity(0.12))
                .foregroundStyle(circleSettings.color(for: connection.circle))
                .clipShape(Capsule())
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
            customFieldLabel: "Favorite tea",
            customFieldValue: "Oolong"
        )
    )
    .environment(CircleSettings())
}
