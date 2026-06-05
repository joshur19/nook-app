import SwiftUI

struct ConnectionRow: View {
    let connection: Connection
    @Environment(CircleSettings.self) private var circleSettings

    private var subtitle: String {
        if let birthday = connection.birthday {
            let formatted = birthday.formatted(date: .abbreviated, time: .omitted)
            return "Birthday: \(formatted)"
        }
        if let howWeMet = connection.howWeMet, !howWeMet.isEmpty {
            return howWeMet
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
            favoriteThings: "Oolong tea, long walks",
            howWeMet: "College roommate"
        )
    )
    .environment(CircleSettings())
}

