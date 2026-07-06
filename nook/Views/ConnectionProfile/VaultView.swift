import SwiftUI

struct VaultView: View {
    @Bindable var connection: Connection
    @Environment(CircleSettings.self) private var circleSettings

    @State private var isEditingBirthday = false
    @State private var nameDraft: String
    @FocusState private var isNameFocused: Bool

    init(connection: Connection) {
        _connection = Bindable(wrappedValue: connection)
        _nameDraft = State(initialValue: connection.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                // Edits go through a draft so the stored name never ends up empty;
                // blanking the field and leaving it restores the previous name.
                TextField("Name", text: $nameDraft)
                    .font(.nookConnectionTitle())
                    .foregroundStyle(Color.nookForestGreen)
                    .focused($isNameFocused)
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

                Picker("Circle", selection: $connection.circle) {
                    ForEach(Circle.allCases) { circle in
                        Text(circleSettings.label(for: circle)).tag(circle)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                infoRow(label: "Birthday") {
                    Button {
                        isEditingBirthday = true
                    } label: {
                        if let birthday = connection.birthday {
                            Text(birthday.formatted(date: .abbreviated, time: .omitted))
                                .foregroundStyle(.primary)
                        } else {
                            Text("Add birthday")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .sheet(isPresented: $isEditingBirthday) {
                    NavigationStack {
                        DatePicker(
                            "Birthday",
                            selection: Binding(
                                get: { connection.birthday ?? Date() },
                                set: { connection.birthday = $0 }
                            ),
                            displayedComponents: .date
                        )
                        .datePickerStyle(.graphical)
                        .tint(Color.nookForestGreen)
                        .padding(.horizontal)
                        .navigationTitle("Birthday")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Clear") {
                                    connection.birthday = nil
                                    isEditingBirthday = false
                                }
                                .foregroundStyle(Color.nookTerracotta)
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") {
                                    if connection.birthday == nil {
                                        connection.birthday = Date()
                                    }
                                    isEditingBirthday = false
                                }
                            }
                        }
                    }
                    .presentationDetents([.medium])
                }

                infoRow(label: "Partner") {
                    TextField(
                        "Add partner",
                        text: Binding(
                            get: { connection.partnerName ?? "" },
                            set: { connection.partnerName = $0.isEmpty ? nil : $0 }
                        )
                    )
                    .multilineTextAlignment(.trailing)
                }

                infoRow(label: "Favorite things") {
                    TextField(
                        "What lights them up?",
                        text: Binding(
                            get: { connection.favoriteThings ?? "" },
                            set: { connection.favoriteThings = $0.isEmpty ? nil : $0 }
                        ),
                        axis: .vertical
                    )
                    .multilineTextAlignment(.trailing)
                }

                infoRow(label: "How you met") {
                    TextField(
                        "The story of how you met",
                        text: Binding(
                            get: { connection.howWeMet ?? "" },
                            set: { connection.howWeMet = $0.isEmpty ? nil : $0 }
                        ),
                        axis: .vertical
                    )
                    .multilineTextAlignment(.trailing)
                }
            }
            .font(.subheadline)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                .fill(.thinMaterial)
        )
    }

    private func infoRow<Content: View>(
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)

            Spacer(minLength: 16)

            content()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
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
    .environment(CircleSettings())
}

