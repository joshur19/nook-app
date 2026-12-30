import SwiftUI
import SwiftData

struct HomeView: View {
    /// Hoisted to ContentView so the floating tab bar knows when a detail
    /// view is open and can morph into a "New Moment" button.
    @Binding var path: [Connection]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(CircleSettings.self) private var circleSettings
    @Environment(BackupStatus.self) private var backupStatus
    @Query(sort: \Connection.name, order: .forward)
    private var connections: [Connection]

    @State private var isPresentingNewConnection = false
    @State private var connectionToDelete: Connection?
    @State private var isConfirmingDelete = false
    @State private var exportDocument: CSVDocument?
    /// "Now" for the backup line. Refreshed whenever the app comes forward:
    /// the body alone doesn't re-run as days pass with Nook in the background.
    @State private var now = Date.now

    private var groupedConnections: [(circle: Circle, items: [Connection])] {
        Circle.allCases.compactMap { circle in
            let items = connections.filter { $0.circle == circle }
            return items.isEmpty ? nil : (circle, items)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color.nookCream
                    .ignoresSafeArea()

                if connections.isEmpty {
                    emptyState
                } else {
                    listContent
                }
            }
            // No title over the empty state — the welcome message is the
            // headline there, and "Nook" crowding it read as visual noise.
            .navigationTitle(connections.isEmpty ? "" : "Nook")
            .navigationDestination(for: Connection.self) { connection in
                // Its own identity per person: a tapped notification can swap
                // one profile for another in place, and the Vault's drafts
                // must not carry over.
                ConnectionDetailView(connection: connection)
                    .id(connection.persistentModelID)
            }
            .sheet(isPresented: $isPresentingNewConnection) {
                NewConnectionSheet()
            }
            .journalExporter(document: $exportDocument)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { now = .now }
            }
            .alert(
                "Delete connection?",
                isPresented: $isConfirmingDelete,
                presenting: connectionToDelete
            ) { connection in
                Button("Delete", role: .destructive) {
                    delete(connection)
                }
                Button("Cancel", role: .cancel) {}
            } message: { connection in
                Text("This removes \(connection.name) and all of their moments. It can’t be undone.")
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            NookMark()
                .frame(width: 120)
                .padding(.bottom, 8)

            Text("Welcome to Nook")
                .font(.nookConnectionTitle())
                .foregroundStyle(Color.nookForestGreen)

            Text("Start by adding someone you’d like to be more intentional about staying in touch with.")
                .font(.body)
                .foregroundStyle(Color.nookMuted)

            Button {
                isPresentingNewConnection = true
            } label: {
                Text("Add your first connection")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Color.nookForestGreen)
                    .foregroundStyle(Color.nookCream)
                    .clipShape(Capsule())
            }
            .padding(.top, 8)

            Spacer()
        }
        .padding(24)
    }

    private var listContent: some View {
        let showsBackupLine = backupStatus.isReminderDue(for: connections, now: now)
        let groups = groupedConnections

        return List {
            if showsBackupLine {
                Section {
                    BackupReminderRow(
                        lastExportAt: backupStatus.lastExportAt,
                        onBackUp: { exportDocument = .journal(in: modelContext) },
                        onDismiss: { withAnimation { backupStatus.dismissReminder() } }
                    )
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 8))
                    .listRowBackground(Color.clear)
                }
            }

            ForEach(groups, id: \.circle.id) { group in
                Section {
                    ForEach(group.items) { connection in
                        NavigationLink(value: connection) {
                            ConnectionRow(connection: connection)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // Plain button tinted red (not role: .destructive) so the row
                            // isn't optimistically removed before the alert is confirmed.
                            Button {
                                connectionToDelete = connection
                                isConfirmingDelete = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(.red)
                        }
                    }
                } header: {
                    circleHeader(for: group.circle, count: group.items.count)
                        .modifier(SnugListHeader(
                            opensList: !showsBackupLine && group.circle == groups.first?.circle
                        ))
                }
            }
        }
        .listSectionSpacing(24)
        .environment(\.defaultMinListHeaderHeight, 0)
        .scrollContentBackground(.hidden)
        .background(Color.nookCream)
        .contentMargins(.bottom, NookTheme.tabBarClearance, for: .scrollContent)
    }

    /// The circle's name, sitting right on top of its card: with the system's
    /// header spacing it floated between two cards, attached to neither.
    private func circleHeader(for circle: Circle, count: Int) -> some View {
        HStack(spacing: 8) {
            CircleDot(color: circleSettings.color(for: circle))
            Text(circleSettings.label(for: circle))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.nookForestGreen)
            Spacer()
            Text("\(count)")
                .font(.subheadline)
                .foregroundStyle(Color.nookMuted)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func delete(_ connection: Connection) {
        modelContext.deleteWithMoments(connection)
        modelContext.saveLoggingErrors()
        connectionToDelete = nil
    }
}

/// Pulls a section header down onto its card, clearly closer to it than to the
/// card above. Before iOS 26 the list adds its own padding below a header and
/// squeezes the space above it, so both insets make up for that.
private struct SnugListHeader: ViewModifier {
    /// Nothing above it but the page title, where the list adds no spacing of
    /// its own.
    let opensList: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            // Vertical only: the side insets then match the rows' own.
            content
                .listRowInsets(.top, opensList ? 18 : 0)
                .listRowInsets(.bottom, 8)
        } else {
            content.listRowInsets(EdgeInsets(
                top: 16, leading: 16,
                bottom: opensList ? 6 : -6, trailing: 16
            ))
        }
    }
}

#Preview {
    HomeView(path: .constant([]))
        .modelContainer(SampleData.previewContainer())
        .environment(CircleSettings())
        .environment(BackupStatus())
}

