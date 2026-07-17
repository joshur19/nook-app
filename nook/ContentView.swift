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
    @State private var homePath: [Connection] = []
    @State private var momentComposerConnection: Connection?
    @State private var scheduler = NotificationScheduler()

    @Query private var connections: [Connection]

    /// The connection whose detail view is on top of the Home stack, if any —
    /// while one is visible the tab bar morphs into a "New Moment" button.
    private var detailConnection: Connection? {
        guard selectedTab == .home else { return nil }
        return homePath.last
    }

    var body: some View {
        @Bindable var scheduler = scheduler
        ZStack(alignment: .bottom) {
            // Global base — shows through any transparent system container backgrounds
            Color.nookCream.ignoresSafeArea()

            // Both views stay alive so HomeView's navigation stack is preserved on tab switch
            // Bar clearance lives on each scroll surface as a content margin
            // (NookTheme.tabBarClearance) — a safeAreaInset out here doesn't
            // reach List/Form inside the NavigationStacks.
            ZStack {
                HomeView(path: $homePath)
                    .opacity(selectedTab == .home ? 1 : 0)
                    .allowsHitTesting(selectedTab == .home)

                SettingsView()
                    .opacity(selectedTab == .settings ? 1 : 0)
                    .allowsHitTesting(selectedTab == .settings)
            }

            BottomBar(
                selectedTab: $selectedTab,
                canAddMoment: !connections.isEmpty,
                detailConnection: detailConnection,
                onAdd: { activeAddSheet = $0 },
                onNewMoment: { momentComposerConnection = $0 }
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
        .sheet(item: $momentComposerConnection) { connection in
            MomentComposerView(connection: connection)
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
        // The why-notifications explainer, shown before the system permission
        // dialog ever appears (see NotificationScheduler.ensureAuthorization).
        // Purely informational — one button, no choice: the iOS prompt that
        // follows is the single decision point, so declining is one honest
        // "Don't Allow" (which iOS remembers, and which puts Nook in iOS
        // Settings → Notifications for a later change of heart). Attached here
        // at the root so it covers every flow that can trigger the ask —
        // first saved connection, CSV import, launch with data.
        .alert(
            "Why Nook notifies",
            isPresented: $scheduler.isPermissionExplainerPresented
        ) {
            Button("Continue") {
                Task {
                    await scheduler.requestPermission(
                        context: modelContext, settings: circleSettings
                    )
                }
            }
        } message: {
            Text("Nook works by reminding you to reach out — a quiet nudge when it's been a while, follow-ups you planned, birthdays. These notifications are the app's whole purpose. Everything stays on your device; no marketing, ever.\n\niOS will ask for your decision next.")
        }
    }
}

// MARK: - Bottom Bar

/// The floating tab bar — except while a connection detail view is open, when
/// it morphs into one long "New Moment" button. Tabs make no sense mid-stack
/// (switching away and back used to strand you on the detail view), and the
/// bottom of the screen is where a log button belongs for one-handed use.
private struct BottomBar: View {
    @Binding var selectedTab: AppTab
    let canAddMoment: Bool
    let detailConnection: Connection?
    let onAdd: (AddSheet) -> Void
    let onNewMoment: (Connection) -> Void

    private var isDetail: Bool { detailConnection != nil }

    var body: some View {
        ZStack {
            if let connection = detailConnection {
                newMomentButton(for: connection)
            } else {
                tabBar
            }
        }
        // One capsule shared by both states (contents crossfade over it), so
        // the switch reads as the bar morphing rather than being swapped out.
        .background {
            ZStack {
                GlassCapsule().opacity(isDetail ? 0 : 1)
                Capsule()
                    .fill(Color.nookForestGreen)
                    .opacity(isDetail ? 1 : 0)
            }
        }
        .padding(.horizontal, isDetail ? 24 : 44)
        .padding(.bottom, 8)
        .animation(.spring(duration: 0.35), value: isDetail)
    }

    private func newMomentButton(for connection: Connection) -> some View {
        Button {
            onNewMoment(connection)
        } label: {
            Label("New Moment", systemImage: "plus.bubble.fill")
                .font(.headline)
                .foregroundStyle(Color.nookCream)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .contentShape(Capsule())
        }
        .transition(.opacity)
        .accessibilityLabel("Log a new moment")
    }

    private var tabBar: some View {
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
        .transition(.opacity)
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
private struct GlassCapsule: View {
    var body: some View {
        if #available(iOS 26, *) {
            Color.clear
                .glassEffect(.regular, in: Capsule())
        } else {
            Capsule()
                .fill(.thinMaterial)
                .shadow(color: .black.opacity(0.08), radius: 20, y: 6)
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(SampleData.previewContainer())
        .environment(CircleSettings())
}
