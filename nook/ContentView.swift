import SwiftUI
import SwiftData
import Combine

enum AppTab {
    case home, settings
}

private enum AddSheet: String, Identifiable {
    case newConnection
    case newMoment

    var id: String { rawValue }
}

struct ContentView: View {
    @Environment(CircleSettings.self) private var circleSettings
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: AppTab = .home
    @State private var activeAddSheet: AddSheet?
    @State private var scheduler = NotificationScheduler()

    @Query private var connections: [Connection]

    var body: some View {
        ZStack(alignment: .bottom) {
            // Global base — shows through any transparent system container backgrounds
            Color.nookCream.ignoresSafeArea()

            // Both views stay alive so HomeView's navigation stack is preserved on tab switch
            ZStack {
                HomeView()
                    .opacity(selectedTab == .home ? 1 : 0)
                    .allowsHitTesting(selectedTab == .home)

                SettingsView()
                    .opacity(selectedTab == .settings ? 1 : 0)
                    .allowsHitTesting(selectedTab == .settings)
            }
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 88)
            }

            FloatingTabBar(
                selectedTab: $selectedTab,
                canAddMoment: !connections.isEmpty,
                onAdd: { activeAddSheet = $0 }
            )
        }
        .sheet(item: $activeAddSheet) { sheet in
            switch sheet {
            case .newConnection:
                NewConnectionSheet()
            case .newMoment:
                MomentComposerView(connection: nil)
            }
        }
        .task {
            await scheduler.refresh(context: modelContext, settings: circleSettings)
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-sync when returning to the app and when leaving it, so the
            // pending queue reflects the latest data either way.
            guard phase == .active || phase == .background else { return }
            Task { await scheduler.refresh(context: modelContext, settings: circleSettings) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nookReminderInputsDidChange)) { _ in
            Task { await scheduler.refresh(context: modelContext, settings: circleSettings) }
        }
    }
}

// MARK: - Floating Tab Bar

private struct FloatingTabBar: View {
    @Binding var selectedTab: AppTab
    let canAddMoment: Bool
    let onAdd: (AddSheet) -> Void

    var body: some View {
        HStack(spacing: 0) {
            tabButton(icon: "house", filledIcon: "house.fill", label: "Connections", isSelected: selectedTab == .home) {
                selectedTab = .home
            }

            Menu {
                Button {
                    onAdd(.newMoment)
                } label: {
                    Label("New Moment", systemImage: "plus.bubble")
                }
                .disabled(!canAddMoment)

                Button {
                    onAdd(.newConnection)
                } label: {
                    Label("New Connection", systemImage: "person.badge.plus")
                }
            } label: {
                // A filled, bordered circle with no caption: reads as a
                // button living in the bar, not a third tab — the tabs own
                // the green selection tint, so this stays visually distinct.
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.nookCream)
                    .frame(width: 48, height: 48)
                    .background(SwiftUI.Circle().fill(Color.nookForestGreen))
                    .overlay(SwiftUI.Circle().strokeBorder(Color.nookCream, lineWidth: 2))
                    .frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Add")

            tabButton(icon: "gearshape", filledIcon: "gearshape.fill", label: "Settings", isSelected: selectedTab == .settings) {
                selectedTab = .settings
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .modifier(GlassBarBackground())
        .padding(.horizontal, 44)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func tabButton(
        icon: String,
        filledIcon: String,
        label: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: isSelected ? filledIcon : icon)
                    .font(.title3)
                Text(label)
                    .font(.caption2)
            }
            .foregroundStyle(isSelected ? Color.nookForestGreen : Color.secondary)
            .frame(maxWidth: .infinity)
        }
    }
}

// Liquid Glass on iOS 26+, thinMaterial capsule on earlier versions
private struct GlassBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.thinMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.08), radius: 20, y: 6)
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(SampleData.previewContainer())
        .environment(CircleSettings())
}
