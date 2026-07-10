import SwiftUI
import SwiftData

struct ConnectionDetailView: View {
    @Bindable var connection: Connection

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var isPresentingNewMoment = false
    @State private var isConfirmingDelete = false

    var body: some View {
        // Guard: after a deletion the view can still be alive during the pop
        // animation; never touch the model's properties once it's gone.
        if connection.isDeleted {
            Color.nookCream.ignoresSafeArea()
        } else {
            content
        }
    }

    private var content: some View {
        ZStack {
            Color.nookCream
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    VaultView(connection: connection)
                    TimelineView(connection: connection)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
            // Vault fields are single-line (Return dismisses); dragging the
            // timeline is the other natural way to put the keyboard away.
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle(connection.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPresentingNewMoment = true
                } label: {
                    Label("New Moment", systemImage: "plus.bubble.fill")
                }
                .accessibilityLabel("Log a new moment")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label("Delete Connection", systemImage: "trash")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $isPresentingNewMoment) {
            MomentComposerView(connection: connection)
        }
        .alert("Delete \(connection.name)?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) {
                deleteConnection()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes \(connection.name) and all of their moments. It can’t be undone.")
        }
    }

    private func deleteConnection() {
        dismiss()
        // Deleting on the next run-loop tick lets the pop begin first, so the
        // detail view doesn't re-render mid-animation against purged data.
        Task {
            modelContext.deleteWithMoments(connection)
            modelContext.saveLoggingErrors()
        }
    }
}

#Preview {
    let container = SampleData.previewContainer()
    let context = container.mainContext
    let descriptor = FetchDescriptor<Connection>()
    let connections = (try? context.fetch(descriptor)) ?? []
    let connection = connections.first ?? Connection(name: "Alex", circle: .frequent)

    return NavigationStack {
        ConnectionDetailView(connection: connection)
    }
    .modelContainer(container)
    .environment(CircleSettings())
}
