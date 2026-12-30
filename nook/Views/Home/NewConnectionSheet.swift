import SwiftUI
import SwiftData

/// Manual entry as a native grouped form, one step per section, each with a
/// one-line footer (hints stay short, never paragraphs) — a first-time user
/// learns what a circle does here, not in Settings. The detail rows are the Vault's own
/// (`VaultRows`), so labels stay visible and match the profile.
struct NewConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CircleSettings.self) private var circleSettings

    @State private var name: String = ""
    @State private var circle: Circle = .frequent
    @State private var birthday: Date?
    @State private var birthYear: Int?
    @State private var partnerName: String?
    @State private var howWeMet: String?
    @State private var customFields = CustomField.slots([])
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .font(.nookHeadline(.title3))
                        .foregroundStyle(Color.nookForestGreen)
                        .submitLabel(.done)
                }

                // Asked as a question about the relationship, with what each
                // answer makes Nook do — the circle names alone ("Often")
                // don't say that a reminder rhythm comes with them.
                Section {
                    Picker("Circle", selection: $circle) {
                        ForEach(Circle.allCases) { circle in
                            circleOption(circle).tag(circle)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("How often are you in touch?")
                } footer: {
                    Text("You can change this anytime.")
                }

                Section {
                    BirthdayRow(birthday: $birthday, birthYear: $birthYear)
                } footer: {
                    Text("Nook reminds you on the day.")
                }

                Section {
                    VaultTextRow(label: "Partner", placeholder: "Add partner", text: $partnerName)
                    // Shorter than the Vault's "The story of how you met": the
                    // form's body-size text would truncate it on iOS 17.
                    VaultTextRow(label: "How you met", placeholder: "Add the story", text: $howWeMet)
                    CustomFieldRows(fields: $customFields, layout: .list)
                } header: {
                    Text("Details")
                } footer: {
                    Text("Add your own, like Kids or Allergies.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.nookCream)
            .scrollDismissesKeyboard(.interactively)
            .tint(Color.nookForestGreen)
            .navigationTitle("New Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CancelEntryButton(hasChanges: hasChanges) { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .guardsUnsavedEntry(hasChanges)
        .saveFailedAlert(isPresented: $saveFailed)
    }

    /// Whether closing the sheet would throw away anything typed.
    private var hasChanges: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || birthday != nil || partnerName != nil || howWeMet != nil
            || customFields.contains { !$0.isBlank }
    }

    /// The circle's name and color, over what choosing it means.
    private func circleOption(_ circle: Circle) -> some View {
        HStack(spacing: 12) {
            CircleDot(color: circleSettings.color(for: circle))
            VStack(alignment: .leading, spacing: 2) {
                Text(circleSettings.label(for: circle))
                    .foregroundStyle(.primary)
                Text(circleSettings.nudgeSummary(for: circle))
                    .font(.footnote)
                    .foregroundStyle(Color.nookMuted)
            }
        }
        .padding(.vertical, 2)
    }

    private func save() {
        func trimmedOrNil(_ value: String?) -> String? {
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }

        // Custom fields follow the follow-up rule: label and value are saved
        // together or not at all. Half-filled rows are dropped, the rest
        // close up in order.
        let completeFields = customFields.compactMap { field -> CustomField? in
            guard let label = trimmedOrNil(field.label), let value = trimmedOrNil(field.value) else {
                return nil
            }
            return CustomField(label: label, value: value)
        }
        let connection = Connection(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            birthday: birthday,
            birthYear: birthday != nil ? birthYear : nil,
            circle: circle,
            partnerName: trimmedOrNil(partnerName),
            howWeMet: trimmedOrNil(howWeMet),
            customFields: completeFields
        )

        modelContext.insert(connection)
        guard modelContext.saveLoggingErrors() else {
            // Taken back out, so trying again doesn't add them twice.
            modelContext.delete(connection)
            saveFailed = true
            return
        }
        dismiss()
    }
}

#Preview {
    NewConnectionSheet()
        .modelContainer(SampleData.previewContainer())
        .environment(CircleSettings())
}
