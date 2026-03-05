import SwiftUI
import SwiftData

struct MomentComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let connection: Connection

    @State private var date: Date = .now
    @State private var content: String = ""
    @State private var followUpTopic: String = ""
    @State private var hasFollowUpDate: Bool = false
    @State private var followUpDate: Date = .now

    var body: some View {
        NavigationStack {
            ZStack {
                Color.nookCream
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("New moment with")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(connection.name)
                                .font(.nookConnectionTitle(size: 28))
                                .foregroundStyle(Color.nookForestGreen)
                        }

                        DatePicker(
                            "Date",
                            selection: $date,
                            displayedComponents: .date
                        )

                        VStack(alignment: .leading, spacing: 8) {
                            Text("What do you want to remember?")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            TextEditor(text: $content)
                                .frame(minHeight: 160)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                                        .fill(Color.white.opacity(0.9))
                                )
                                .autocorrectionDisabled(false)
                                .textInputAutocapitalization(.sentences)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Optional follow-up")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            TextField("Something to ask or check in on", text: $followUpTopic, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled(false)
                                .textInputAutocapitalization(.sentences)

                            Toggle("Add a follow-up date", isOn: $hasFollowUpDate)

                            if hasFollowUpDate {
                                DatePicker(
                                    "Follow-up date",
                                    selection: $followUpDate,
                                    displayedComponents: .date
                                )
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("New Moment")
            .navigationBarTitleDisplayMode(.inline)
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
                    .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else { return }

        let milestoneDate: Date? = hasFollowUpDate ? followUpDate : nil
        let topicValue: String? = followUpTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : followUpTopic.trimmingCharacters(in: .whitespacesAndNewlines)

        let moment = Moment(
            date: date,
            content: trimmedContent,
            followUpTopic: topicValue,
            followUpDate: milestoneDate,
            connection: connection
        )

        modelContext.insert(moment)
        try? modelContext.save()
        dismiss()
    }
}

#Preview {
    let connection = Connection(name: "Alex", circle: .frequent)
    return MomentComposerView(connection: connection)
        .modelContainer(SampleData.previewContainer())
}

