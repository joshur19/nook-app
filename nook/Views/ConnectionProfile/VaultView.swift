import SwiftUI
import SwiftData

struct VaultView: View {
    @Bindable var connection: Connection
    @Environment(CircleSettings.self) private var circleSettings
    @Environment(\.modelContext) private var modelContext

    @State private var nameDraft: String
    @FocusState private var isNameFocused: Bool

    init(connection: Connection) {
        _connection = Bindable(wrappedValue: connection)
        _nameDraft = State(initialValue: connection.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    // Edits go through a draft so the stored name never ends up empty;
                    // blanking the field and leaving it restores the previous name.
                    TextField("Name", text: $nameDraft)
                        .font(.nookConnectionTitle())
                        .foregroundStyle(Color.nookForestGreen)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onChange(of: nameDraft) { _, newValue in
                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                connection.name = trimmed
                            }
                        }
                        .onChange(of: isNameFocused) { _, focused in
                            if !focused, nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                nameDraft = connection.name
                            }
                        }

                    // Messages' muted-conversation idiom; toggled from the ⋯ menu.
                    if connection.nudgesMuted {
                        Image(systemName: "bell.slash")
                            .font(.subheadline)
                            .foregroundStyle(Color.nookMuted)
                            .accessibilityLabel("Nudges muted")
                    }
                }

                // Segments sized to their names, so the longest isn't
                // squeezed against its highlight (see SegmentedPicker).
                SegmentedPicker(
                    selection: $connection.circle,
                    options: Circle.allCases,
                    titles: Circle.allCases.map { circleSettings.label(for: $0) }
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                // Explicit save on dismiss: birthday feeds the reminder
                // schedule, and only an explicit save posts the refresh signal.
                BirthdayRow(birthday: $connection.birthday, birthYear: $connection.birthYear) {
                    modelContext.saveLoggingErrors()
                }

                VaultTextRow(label: "Partner", placeholder: "Add partner", text: $connection.partnerName)

                VaultTextRow(
                    label: "How you met",
                    placeholder: "The story of how you met",
                    text: $connection.howWeMet
                )

                CustomFieldRows(fields: customFields)
            }
            .font(.subheadline)
        }
        .vaultCard()
    }

    /// The rows close up gaps when they disappear, which can be right after
    /// the connection was deleted — a deleted model must not be touched.
    private var customFields: Binding<[CustomField]> {
        Binding(
            get: { connection.isDeleted ? CustomField.slots([]) : connection.customFields },
            set: { if !connection.isDeleted { connection.customFields = $0 } }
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
            howWeMet: "College roommate",
            customFields: [
                CustomField(label: "Favorite tea", value: "Oolong"),
                CustomField(label: "Kids", value: "Mia (Mar 12), Tom (Aug 3)"),
            ]
        )
    )
    .environment(CircleSettings())
}

