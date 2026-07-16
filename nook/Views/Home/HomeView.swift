import SwiftUI
import SwiftData

struct HomeView: View {
    /// Hoisted to ContentView so the floating tab bar knows when a detail
    /// view is open and can morph into a "New Moment" button.
    @Binding var path: [Connection]

    @Environment(\.modelContext) private var modelContext
    @Environment(CircleSettings.self) private var circleSettings
    @Query(sort: \Connection.name, order: .forward)
    private var connections: [Connection]

    @State private var isPresentingNewConnection = false
    @State private var connectionToDelete: Connection?
    @State private var isConfirmingDelete = false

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
                ConnectionDetailView(connection: connection)
            }
            .sheet(isPresented: $isPresentingNewConnection) {
                NewConnectionSheet()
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
            Text("Welcome to Nook")
                .font(.nookConnectionTitle())
                .foregroundStyle(Color.nookForestGreen)

            Text("Start by adding someone you’d like to be more intentional about staying in touch with.")
                .font(.body)
                .foregroundStyle(.secondary)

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
        List {
            ForEach(groupedConnections, id: \.circle.id) { group in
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
                    HStack {
                        Text(circleSettings.label(for: group.circle))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.nookForestGreen)
                        Spacer()
                        Text("\(group.items.count)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.nookCream)
        .contentMargins(.bottom, NookTheme.tabBarClearance, for: .scrollContent)
    }

    private func delete(_ connection: Connection) {
        modelContext.deleteWithMoments(connection)
        modelContext.saveLoggingErrors()
        connectionToDelete = nil
    }
}

#Preview {
    HomeView(path: .constant([]))
        .modelContainer(SampleData.previewContainer())
        .environment(CircleSettings())
}

