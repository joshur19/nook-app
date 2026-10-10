import SwiftUI
import SwiftData

struct VaultView: View {
    @Bindable var connection: Connection
    @Environment(CircleSettings.self) private var circleSettings
    @Environment(\.modelContext) private var modelContext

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
                HStack(spacing: 8) {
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

                    // Messages' muted-conversation idiom; toggled from the ⋯ menu.
                    if connection.nudgesMuted {
                        Image(systemName: "bell.slash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Nudges muted")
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
                            Text(birthday.formatted(.dateTime.month(.abbreviated).day()))
                                .foregroundStyle(.primary)
                        } else {
                            Text("Add birthday")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                // Explicit save on dismiss: birthday feeds the reminder
                // schedule, and only an explicit save posts the refresh signal.
                .sheet(isPresented: $isEditingBirthday, onDismiss: { modelContext.saveLoggingErrors() }) {
                    BirthdayEditorSheet(connection: connection)
                        // Wheels are ~216pt + inline nav bar + home indicator;
                        // a fixed detent hugs them instead of .medium's half screen.
                        .presentationDetents([.height(320)])
                        // Opaque: the system sheet material lets the green
                        // New Moment bar behind bleed through.
                        .presentationBackground(Color.nookCream)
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

                // Single-line on purpose: vault facts should be a few words,
                // and Return doubling as keyboard dismissal depends on it.
                infoRow(label: "How you met") {
                    TextField(
                        "The story of how you met",
                        text: Binding(
                            get: { connection.howWeMet ?? "" },
                            set: { connection.howWeMet = $0.isEmpty ? nil : $0 }
                        )
                    )
                    .multilineTextAlignment(.trailing)
                }

                customFieldRow
            }
            .font(.subheadline)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                .fill(.thinMaterial)
        )
    }

    /// The user-defined row: same layout as `infoRow`, but the label itself is
    /// editable, so each connection can carry one detail Nook didn't predict
    /// ("Kids", "Allergies", "Favorite tea", …). Unlike the fixed vault rows,
    /// the value grows vertically — it's the one place for free-form detail
    /// ("Mia (Mar 12), Tom (Aug 3)"), so a single line would cramp it.
    private var customFieldRow: some View {
        HStack(alignment: .top, spacing: 12) {
            TextField(
                "Add a field",
                text: Binding(
                    get: { connection.customFieldLabel ?? "" },
                    set: { connection.customFieldLabel = $0.isEmpty ? nil : $0 }
                )
            )
            .foregroundStyle(.secondary)

            Spacer(minLength: 16)

            if connection.customFieldLabel != nil {
                TextField(
                    "Add detail",
                    text: Binding(
                        get: { connection.customFieldValue ?? "" },
                        set: { connection.customFieldValue = $0.isEmpty ? nil : $0 }
                    ),
                    axis: .vertical
                )
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// Month + day only — a birthday has no meaningful year. Edits are held
    /// locally and committed on Done, so a swipe-dismiss changes nothing.
    private struct BirthdayEditorSheet: View {
        let connection: Connection
        @Environment(\.dismiss) private var dismiss

        @State private var month: Int
        @State private var day: Int

        init(connection: Connection) {
            self.connection = connection
            let components = Calendar.current.dateComponents(
                [.month, .day],
                from: connection.birthday ?? .now
            )
            _month = State(initialValue: components.month ?? 1)
            _day = State(initialValue: components.day ?? 1)
        }

        var body: some View {
            NavigationStack {
                MonthDayPicker(month: $month, day: $day)
                    .padding(.horizontal)
                    .navigationTitle("Birthday")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Clear") {
                                connection.birthday = nil
                                dismiss()
                            }
                            .foregroundStyle(Color.nookTerracotta)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                connection.birthday = MonthDayPicker.date(month: month, day: day)
                                dismiss()
                            }
                        }
                    }
            }
        }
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
            howWeMet: "College roommate",
            customFieldLabel: "Favorite tea",
            customFieldValue: "Oolong"
        )
    )
    .environment(CircleSettings())
}

