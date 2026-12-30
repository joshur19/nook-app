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

    @State private var selectedConnection: Connection?
    @State private var date: Date
    @State private var content: String
    @State private var hasFollowUp: Bool
    @State private var followUpTopic: String
    @State private var followUpDate: Date
    @State private var saveFailed = false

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

    /// Follow-ups start tomorrow: today's delivery slot may already be over,
    /// and the reminder would never come.
    private static var earliestFollowUpDate: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
    }

    /// An edited moment's follow-up may already have passed; it stays as it is
    /// until a new day is picked, which is never earlier than tomorrow.
    private var followUpDateSelection: Binding<Date> {
        Binding(
            get: { followUpDate },
            set: { followUpDate = max($0, Self.earliestFollowUpDate) }
        )
    }

    private var isEditing: Bool { momentToEdit != nil }

    /// Whether closing the sheet would throw away anything written.
    private var hasChanges: Bool {
        guard let moment = momentToEdit else {
            return !trimmedContent.isEmpty || !trimmedTopic.isEmpty
        }
        return content != moment.content
            || date != moment.date
            || hasFollowUp != (moment.followUpTopic != nil || moment.followUpDate != nil)
            || followUpTopic != (moment.followUpTopic ?? "")
            || (moment.followUpDate.map { $0 != followUpDate } ?? false)
    }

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
                                .foregroundStyle(Color.nookMuted)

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
                    CancelEntryButton(hasChanges: hasChanges) { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .guardsUnsavedEntry(hasChanges)
        .saveFailedAlert(isPresented: $saveFailed)
    }

    @ViewBuilder
    private var header: some View {
        if let connection = preselectedConnection {
            VStack(alignment: .leading, spacing: 8) {
                Text(isEditing ? "Moment with" : "New moment with")
                    .font(.subheadline)
                    .foregroundStyle(Color.nookMuted)
                Text(connection.name)
                    .font(.nookConnectionTitle(.title))
                    .foregroundStyle(Color.nookForestGreen)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("New moment with")
                    .font(.subheadline)
                    .foregroundStyle(Color.nookMuted)
                // A pushed, searchable list instead of a menu picker — menus
                // don't scale past a dozen names and can't be filtered.
                NavigationLink {
                    ConnectionPickerView(selection: $selectedConnection)
                } label: {
                    HStack(spacing: 6) {
                        Text(selectedConnection?.name ?? "Choose someone…")
                            .font(.nookHeadline())
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(Color.nookForestGreen)
                }
            }
        }
    }

    private var followUpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Add a follow-up", isOn: $hasFollowUp.animation())
                .tint(Color.nookForestGreen)

            if hasFollowUp {
                // Wraps, but never breaks: the topic becomes a notification body.
                TextField("Something to ask or check in on", text: $followUpTopic, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled(false)
                    .textInputAutocapitalization(.sentences)
                    .returnEndsEditing($followUpTopic)

                DatePicker(
                    "Follow-up date",
                    selection: followUpDateSelection,
                    in: min(followUpDate, Self.earliestFollowUpDate)...,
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

        var inserted: Moment?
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
            inserted = moment
        }

        guard modelContext.saveLoggingErrors() else {
            // Taken back out, so trying again doesn't log it twice.
            if let inserted { modelContext.delete(inserted) }
            saveFailed = true
            return
        }
        dismiss()
    }
}

/// Full-screen connection chooser for the from-Home composer flow. Built for
/// speed on long lists: the search field comes up focused so two letters
/// narrow the list, and rows sort by last interaction — the person you're
/// logging about is usually someone you just talked to.
private struct ConnectionPickerView: View {
    @Binding var selection: Connection?

    @Environment(\.dismiss) private var dismiss
    @Environment(CircleSettings.self) private var circleSettings
    @Query private var connections: [Connection]

    @State private var query = ""
    @State private var isSearchPresented = true

    private var results: [Connection] {
        let ranked = connections.sorted {
            if $0.lastInteractionDate != $1.lastInteractionDate {
                return $0.lastInteractionDate > $1.lastInteractionDate
            }
            return $0.name < $1.name
        }
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return ranked }
        return ranked.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        List(results) { connection in
            Button {
                selection = connection
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    CircleDot(color: circleSettings.color(for: connection.circle))
                    Text(connection.name)
                        .foregroundStyle(.primary)
                    if connection === selection {
                        Spacer()
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.nookForestGreen)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.nookCream)
        .navigationTitle("Choose someone")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query,
            isPresented: $isSearchPresented,
            placement: .navigationBarDrawer(displayMode: .always)
        )
        .keepsNavigationBarDuringSearch()
    }
}

private extension View {
    /// By default an active search hides the title row and the bar shrinks to
    /// the field; dismissing it regrows the bar while the keyboard leaves, and
    /// the list overshoots far below its resting place before snapping back.
    /// Keeping the title row up keeps the bar's height — nothing to animate.
    @ViewBuilder
    func keepsNavigationBarDuringSearch() -> some View {
        if #available(iOS 17.1, *) {
            searchPresentationToolbarBehavior(.avoidHidingContent)
        } else {
            self
        }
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
