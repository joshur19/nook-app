import SwiftUI
import SwiftData

struct TimelineView: View {
    let connection: Connection

    @Environment(\.modelContext) private var modelContext

    @State private var momentToEdit: Moment?
    @State private var momentToDelete: Moment?
    @State private var isConfirmingDelete = false

    private var sortedMoments: [Moment] {
        connection.moments.sorted { $0.date > $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Timeline")
                .font(.nookHeadline())
                .foregroundStyle(Color.nookForestGreen)

            if sortedMoments.isEmpty {
                Text("You haven’t logged any moments with \(connection.name) yet.\n\nWhen you do, they’ll appear here as a gentle timeline of your relationship.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    ForEach(sortedMoments) { moment in
                        MomentCard(moment: moment)
                            .contentShape(RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius))
                            .onTapGesture {
                                momentToEdit = moment
                            }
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
                }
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

    private func delete(_ moment: Moment) {
        modelContext.delete(moment)
        modelContext.saveLoggingErrors()
        momentToDelete = nil
    }
}

private struct MomentCard: View {
    let moment: Moment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(moment.date, style: .date)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(moment.content)
                .font(.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)

            // Legacy-safe: older records may carry a topic or a date alone.
            if moment.followUpTopic != nil || moment.followUpDate != nil {
                Divider()
                    .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Follow-up to remember")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let topic = moment.followUpTopic, !topic.isEmpty {
                        Text(topic)
                            .font(.subheadline)
                            .foregroundStyle(Color.nookForestGreen)
                    }

                    if let date = moment.followUpDate {
                        Text(date, style: .date)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
