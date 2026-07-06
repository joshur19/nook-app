import SwiftUI
import SwiftData

struct NewConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CircleSettings.self) private var circleSettings

    @State private var name: String = ""
    @State private var circle: Circle = .frequent
    @State private var hasBirthday: Bool = false
    @State private var birthday: Date = .now
    @State private var partnerName: String = ""
    @State private var favoriteThings: String = ""
    @State private var howWeMet: String = ""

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
                        DatePicker(
                            "Birthday",
                            selection: $birthday,
                            displayedComponents: .date
                        )
                    }
                }

                Section("Details") {
                    TextField("Partner's name (optional)", text: $partnerName)
                    TextField("Favorite things (optional)", text: $favoriteThings, axis: .vertical)
                    TextField("How you met (optional)", text: $howWeMet, axis: .vertical)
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

        let connection = Connection(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            birthday: hasBirthday ? birthday : nil,
            circle: circle,
            partnerName: trimmedOrNil(partnerName),
            favoriteThings: trimmedOrNil(favoriteThings),
            howWeMet: trimmedOrNil(howWeMet)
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

