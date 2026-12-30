import SwiftUI
import SwiftData

struct TimelineView: View {
    let connection: Connection

    @Environment(\.modelContext) private var modelContext

    @State private var momentToEdit: Moment?
    @State private var momentToDelete: Moment?
    @State private var isConfirmingDelete = false

    /// Moments by calendar year, newest first throughout.
    private var years: [(start: Date, moments: [Moment])] {
        let calendar = Calendar.current
        return Dictionary(grouping: connection.moments) {
            calendar.dateInterval(of: .year, for: $0.date)?.start ?? $0.date
        }
        .sorted { $0.key > $1.key }
        .map { (start: $0.key, moments: $0.value.sorted { $0.date > $1.date }) }
    }

    var body: some View {
        VStack(alignment: .leading) {
            if connection.moments.isEmpty {
                Text("You haven’t logged any moments with \(connection.name) yet.\n\nWhen you do, they’ll appear here as a gentle timeline of your relationship.")
                    .font(.subheadline)
                    .foregroundStyle(Color.nookMuted)
                    .padding(.horizontal, 20)
            } else {
                timeline
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $momentToEdit) { moment in
            MomentComposerView(moment: moment)
        }
        .alert(
            "Delete this moment?",
            isPresented: $isConfirmingDelete,
            presenting: momentToDelete
        ) { moment in
            Button("Delete", role: .destructive) {
                delete(moment)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can’t be undone.")
        }
    }

    /// A card per moment. The year is a marker between the cards, on the
    /// background, close to the cards it introduces.
    private var timeline: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(years, id: \.start) { year in
                VStack(alignment: .leading, spacing: 12) {
                    Text(year.start.formatted(.dateTime.year()))
                        .font(.nookHeadline(.title2))
                        .foregroundStyle(Color.nookForestGreen)
                        .padding(.horizontal, 16)
                        .accessibilityAddTraits(.isHeader)

                    ForEach(year.moments) { moment in
                        card(moment)
                    }
                }
            }
        }
    }

    private func card(_ moment: Moment) -> some View {
        MomentCard(moment: moment)
            .contentShape(RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius))
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius))
            .onTapGesture {
                momentToEdit = moment
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .contextMenu {
                Button {
                    momentToEdit = moment
                } label: {
                    Label("Edit", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    momentToDelete = moment
                    isConfirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }

    private func delete(_ moment: Moment) {
        modelContext.delete(moment)
        modelContext.saveLoggingErrors()
        momentToDelete = nil
    }
}

/// One moment: the day, what happened, and a planned follow-up.
private struct MomentCard: View {
    let moment: Moment

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(MomentDate.full(moment.date))
                .font(.footnote)
                .foregroundStyle(Color.nookMuted)

            Text(moment.content)
                .font(.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)

            // Legacy-safe: older records may carry a topic or a date alone.
            if moment.followUpTopic != nil || moment.followUpDate != nil {
                Divider()
                    .padding(.vertical, 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(followUpCaption)
                        .font(.footnote)
                        .foregroundStyle(Color.nookMuted)

                    if let topic = moment.followUpTopic, !topic.isEmpty {
                        Text(topic)
                            .font(.subheadline)
                            .foregroundStyle(Color.nookForestGreen)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                .fill(Color.white.opacity(0.9))
        )
    }

    private var followUpCaption: String {
        guard let date = moment.followUpDate else { return "Follow-up" }
        return "Follow-up · \(date.formatted(date: .abbreviated, time: .omitted))"
    }
}

#Preview {
    let connection = Connection(name: "Alex", circle: .frequent)
    let moment1 = Moment(
        date: .now.addingTimeInterval(-60 * 60 * 24 * 3),
        content: "Coffee catch-up about their new job.",
        followUpTopic: nil,
        followUpDate: nil,
        connection: connection
    )
    let moment2 = Moment(
        date: .now.addingTimeInterval(-60 * 60 * 24 * 10),
        content: "Walk in the park, talked about upcoming move.",
        followUpTopic: "Check in after the move",
        followUpDate: .now.addingTimeInterval(60 * 60 * 24 * 20),
        connection: connection
    )
    connection.moments = [moment1, moment2]

    return TimelineView(connection: connection)
        .modelContainer(SampleData.previewContainer())
}
