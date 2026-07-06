import SwiftUI
import SwiftData

struct MomentComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    /// Connection the moment belongs to. `nil` (and no `momentToEdit`) means the
    /// composer was opened from Home and the user picks a connection here.
    private let preselectedConnection: Connection?
    /// When set, the composer edits this moment instead of creating a new one.
    private let momentToEdit: Moment?

    @Query(sort: \Connection.name, order: .forward)
    private var connections: [Connection]

    @State private var selectedConnection: Connection?
    @State private var date: Date
    @State private var content: String
    @State private var hasFollowUp: Bool
    @State private var followUpTopic: String
    @State private var followUpDate: Date

    /// Compose a new moment. Pass `nil` to let the user pick the connection.
    init(connection: Connection?) {
        preselectedConnection = connection
        momentToEdit = nil
        _selectedConnection = State(initialValue: connection)
        _date = State(initialValue: .now)
        _content = State(initialValue: "")
        _hasFollowUp = State(initialValue: false)
        _followUpTopic = State(initialValue: "")
        _followUpDate = State(initialValue: Self.defaultFollowUpDate)
    }

    /// Edit an existing moment.
    init(moment: Moment) {
        preselectedConnection = moment.connection
        momentToEdit = moment
        _selectedConnection = State(initialValue: moment.connection)
        _date = State(initialValue: moment.date)
        _content = State(initialValue: moment.content)
        _hasFollowUp = State(initialValue: moment.followUpTopic != nil || moment.followUpDate != nil)
        _followUpTopic = State(initialValue: moment.followUpTopic ?? "")
        _followUpDate = State(initialValue: moment.followUpDate ?? Self.defaultFollowUpDate)
    }

    private static var defaultFollowUpDate: Date {
        Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now
    }

    private var isEditing: Bool { momentToEdit != nil }

    private var trimmedContent: String {
        content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedTopic: String {
        followUpTopic.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedContent.isEmpty
            && selectedConnection != nil
            && (!hasFollowUp || !trimmedTopic.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.nookCream
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header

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

                        followUpSection
                    }
                    .padding(20)
                }
            }
            .navigationTitle(isEditing ? "Edit Moment" : "New Moment")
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
                    .disabled(!canSave)
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if let connection = preselectedConnection {
            VStack(alignment: .leading, spacing: 8) {
                Text(isEditing ? "Moment with" : "New moment with")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(connection.name)
                    .font(.nookConnectionTitle(size: 28))
                    .foregroundStyle(Color.nookForestGreen)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("New moment with")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Connection", selection: $selectedConnection) {
                    Text("Choose someone…").tag(Connection?.none)
                    ForEach(connections) { connection in
                        Text(connection.name).tag(Connection?.some(connection))
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.nookForestGreen)
                .font(.nookHeadline())
            }
        }
    }

    private var followUpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Add a follow-up", isOn: $hasFollowUp.animation())

            if hasFollowUp {
                TextField("Something to ask or check in on", text: $followUpTopic, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled(false)
                    .textInputAutocapitalization(.sentences)

                DatePicker(
                    "Follow-up date",
                    selection: $followUpDate,
                    displayedComponents: .date
                )
            }
        }
    }

    private func save() {
        guard canSave, let connection = selectedConnection else { return }

        // A follow-up is only stored complete: topic and date together, or neither.
        let topic: String? = hasFollowUp ? trimmedTopic : nil
        let followUp: Date? = hasFollowUp ? followUpDate : nil

        if let moment = momentToEdit {
            moment.date = date
            moment.content = trimmedContent
            moment.followUpTopic = topic
            moment.followUpDate = followUp
        } else {
            let moment = Moment(
                date: date,
                content: trimmedContent,
                followUpTopic: topic,
                followUpDate: followUp,
                connection: connection
            )
            modelContext.insert(moment)
        }

        modelContext.saveLoggingErrors()
        dismiss()
    }
}

#Preview("New moment") {
    let connection = Connection(name: "Alex", circle: .frequent)
    return MomentComposerView(connection: connection)
        .modelContainer(SampleData.previewContainer())
}

#Preview("From Home (picker)") {
    MomentComposerView(connection: nil)
        .modelContainer(SampleData.previewContainer())
}
