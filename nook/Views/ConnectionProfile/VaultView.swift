import SwiftUI

struct VaultView: View {
    @Bindable var connection: Connection

    private var birthdayText: String {
        guard let birthday = connection.birthday else { return "Add a birthday" }
        return birthday.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Name", text: $connection.name)
                    .font(.nookConnectionTitle())
                    .foregroundStyle(Color.nookForestGreen)

                Picker("Circle", selection: $connection.circle) {
                    ForEach(Circle.allCases) { circle in
                        Text(circle.displayName).tag(circle)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    if connection.birthday == nil {
                        connection.birthday = Date()
                    }
                } label: {
                    HStack {
                        Text("Birthday")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(birthdayText)
                            .foregroundStyle(.primary)
                    }
                }

                if connection.birthday != nil {
                    DatePicker(
                        "",
                        selection: Binding(
                            get: { connection.birthday ?? Date() },
                            set: { connection.birthday = $0 }
                        ),
                        displayedComponents: .date
                    )
                    .labelsHidden()
                }

                TextField(
                    "Partner's name",
                    text: Binding(
                        get: { connection.partnerName ?? "" },
                        set: { connection.partnerName = $0.isEmpty ? nil : $0 }
                    )
                )

                TextField(
                    "Favorite things",
                    text: Binding(
                        get: { connection.favoriteThings ?? "" },
                        set: { connection.favoriteThings = $0.isEmpty ? nil : $0 }
                    ),
                    axis: .vertical
                )

                TextField(
                    "How you met",
                    text: Binding(
                        get: { connection.howWeMet ?? "" },
                        set: { connection.howWeMet = $0.isEmpty ? nil : $0 }
                    ),
                    axis: .vertical
                )
            }
            .font(.subheadline)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                .fill(.thinMaterial)
        )
    }
}

#Preview {
    ConnectionDetailView(
        connection: Connection(
            name: "Alex",
            birthday: Date(),
            circle: .inner,
            partnerName: "Sam",
            favoriteThings: "Oolong tea, long walks",
            howWeMet: "College roommate"
        )
    )
}

