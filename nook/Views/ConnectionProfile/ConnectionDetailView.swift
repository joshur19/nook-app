import SwiftUI
import SwiftData

struct ConnectionDetailView: View {
    @Bindable var connection: Connection

    @State private var isPresentingNewMoment = false

    var body: some View {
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
        }
        .sheet(isPresented: $isPresentingNewMoment) {
            MomentComposerView(connection: connection)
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

