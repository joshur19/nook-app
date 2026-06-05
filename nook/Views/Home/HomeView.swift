import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Connection.name, order: .forward)
    private var connections: [Connection]

    @State private var isPresentingNewConnection = false

    private var groupedConnections: [(circle: Circle, items: [Connection])] {
        Circle.allCases.compactMap { circle in
            let items = connections.filter { $0.circle == circle }
            return items.isEmpty ? nil : (circle, items)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.nookCream
                    .ignoresSafeArea()

                if connections.isEmpty {
                    emptyState
                } else {
                    listContent
                }
            }
            .navigationTitle("Nook")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isPresentingNewConnection = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.nookForestGreen)
                    }
                    .accessibilityLabel("Add connection")
                }
            }
            .sheet(isPresented: $isPresentingNewConnection) {
                NewConnectionSheet()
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
                        NavigationLink {
                            ConnectionDetailView(connection: connection)
                        } label: {
                            ConnectionRow(connection: connection)
                        }
                    }
                } header: {
                    HStack {
                        Text(group.circle.displayName)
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
    }
}

#Preview {
    HomeView()
        .modelContainer(SampleData.previewContainer())
}

