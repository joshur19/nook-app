import SwiftUI
import SwiftData

struct ConnectionDetailView: View {
    @Bindable var connection: Connection

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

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
            }
            .contentMargins(.bottom, NookTheme.tabBarClearance, for: .scrollContent)
            // Vault fields are single-line (Return dismisses); dragging the
            // timeline is the other natural way to put the keyboard away.
            .scrollDismissesKeyboard(.interactively)
        }
        // No title: the Vault's serif name heads the page, and a centered
        // copy above it was redundant ("Nook" there read twice on iOS 17–25,
        // next to the "‹ Nook" back button). Inline keeps the bar slim
        // instead of inheriting Home's empty large-title band.
        .navigationBarTitleDisplayMode(.inline)
        // "New Moment" lives in the floating bottom bar (ContentView), which
        // morphs from tab bar to log button while this view is on the stack.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // Saved explicitly: autosave alone doesn't post the
                    // change signal, and the mute moves the reminder queue.
                    Button {
                        connection.nudgesMuted.toggle()
                        modelContext.saveLoggingErrors()
                    } label: {
                        if connection.nudgesMuted {
                            Label("Unmute Nudges", systemImage: "bell")
                        } else {
                            Label("Mute Nudges", systemImage: "bell.slash")
                        }
                    }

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
