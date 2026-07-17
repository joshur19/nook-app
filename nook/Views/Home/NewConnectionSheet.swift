import SwiftUI
import SwiftData

struct NewConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CircleSettings.self) private var circleSettings

    @State private var name: String = ""
    @State private var circle: Circle = .frequent
    @State private var hasBirthday: Bool = false
    @State private var birthdayMonth: Int = Calendar.current.component(.month, from: .now)
    @State private var birthdayDay: Int = Calendar.current.component(.day, from: .now)
    @State private var partnerName: String = ""
    @State private var howWeMet: String = ""
    @State private var customFieldLabel: String = ""
    @State private var customFieldValue: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Basics") {
                    TextField("Name", text: $name)

                    Picker("Circle", selection: $circle) {
                        ForEach(Circle.allCases) { circle in
                            Text(circleSettings.label(for: circle)).tag(circle)
                        }
                    }

                    Toggle("Add birthday", isOn: $hasBirthday)

                    if hasBirthday {
                        MonthDayPicker(month: $birthdayMonth, day: $birthdayDay)
                    }
                }

                Section("Details") {
                    TextField("Partner's name (optional)", text: $partnerName)
                    TextField("How you met (optional)", text: $howWeMet)
                    // Progressive disclosure like the birthday toggle: naming
                    // the field reveals its value input.
                    TextField("Your own field, e.g. Kids (optional)", text: $customFieldLabel)
                    if !customFieldLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        TextField(customFieldLabel, text: $customFieldValue, axis: .vertical)
                    }
                }
            }
            .navigationTitle("New Connection")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        func trimmedOrNil(_ value: String) -> String? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        // The custom field follows the follow-up rule: label and value are
        // saved together or not at all.
        let customLabel = trimmedOrNil(customFieldLabel)
        let connection = Connection(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            birthday: hasBirthday ? MonthDayPicker.date(month: birthdayMonth, day: birthdayDay) : nil,
            circle: circle,
            partnerName: trimmedOrNil(partnerName),
            howWeMet: trimmedOrNil(howWeMet),
            customFieldLabel: customLabel,
            customFieldValue: customLabel != nil ? trimmedOrNil(customFieldValue) : nil
        )

        modelContext.insert(connection)
        modelContext.saveLoggingErrors()
        dismiss()
    }
}

#Preview {
    NewConnectionSheet()
        .modelContainer(SampleData.previewContainer())
        .environment(CircleSettings())
}

