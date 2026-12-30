import SwiftUI
import SwiftData
import Combine

enum AppTab {
    case home, settings
}

/// Everything ContentView presents, as one sheet item: changing the item
/// swaps sheets cleanly (SwiftUI dismisses the open one first), which routed
/// requests rely on when something is already showing.
enum ActiveSheet: Identifiable {
    case newConnection
    /// The moment composer; `nil` lets the user pick the connection.
    case newMoment(Connection?)

    var id: String {
        switch self {
        case .newConnection: return "newConnection"
        case .newMoment(let connection): return "newMoment." + (connection?.reminderKey ?? "picker")
        }
    }

    /// What a routed request opens; `nil` when there's nothing sensible to
    /// show — a connection deleted since its banner or link was made, where
    /// just opening the app is fine.
    static func resolving(_ route: AppRouter.Route, in context: ModelContext) -> ActiveSheet? {
        switch route {
        case .newMoment(let connectionKey?):
            return context.connection(withReminderKey: connectionKey).map { .newMoment($0) }
        case .newMoment(nil):
            // The widgets and quick action can't grey out like the Add menu
            // does: with nobody to attribute a moment to, add someone first.
            let count = (try? context.fetchCount(FetchDescriptor<Connection>())) ?? 0
            return count > 0 ? .newMoment(nil) : .newConnection
        case .newConnection:
            return .newConnection
        case .profile:
            return nil // Navigation, not a sheet (see ContentView.openPendingRoute).
        }
    }
}

struct ContentView: View {
    @Environment(CircleSettings.self) private var circleSettings
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(NotificationScheduler.self) private var scheduler
    @Environment(AppRouter.self) private var router

    @State private var selectedTab: AppTab = .home
    @State private var activeSheet: ActiveSheet?
    @State private var homePath: [Connection] = []
    @State private var isAddMenuOpen = false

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

            // While the Add menu is open, a tap anywhere else closes it; the
            // light dim says so and keeps the list from being scrolled or
            // tapped underneath.
            if isAddMenuOpen {
                Color.black.opacity(0.1)
                    .ignoresSafeArea()
                    .onTapGesture { isAddMenuOpen = false }
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }

            BottomBar(
                selectedTab: $selectedTab,
                isAddMenuOpen: $isAddMenuOpen,
                canAddMoment: !connections.isEmpty,
                detailConnection: detailConnection,
                onAdd: { activeSheet = $0 },
                onNewMoment: { activeSheet = .newMoment($0) }
            )
        }
        .animation(.spring(duration: 0.3, bounce: 0.2), value: isAddMenuOpen)
        // Whatever opens a sheet (the menu itself, or a route from outside)
        // also closes the menu.
        .onChange(of: activeSheet?.id) { _, id in
            if id != nil { isAddMenuOpen = false }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .newConnection:
                NewConnectionSheet()
            case .newMoment(let connection):
                MomentComposerView(connection: connection)
            }
        }
        // Requests from outside the UI (a tapped notification, a quick action,
        // a nook:// URL), also picked up at first appearance when one arrived
        // before the scene, or once an unsaved entry is out of the way.
        .onChange(of: router.pendingRoute, initial: true) { openPendingRoute() }
        .onChange(of: router.hasUnsavedEntry) { openPendingRoute() }
        .onOpenURL { url in
            // Anything but one of Nook's own links just opens the app.
            if let route = AppRouter.Route(url: url) {
                router.pendingRoute = route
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

    private func openPendingRoute() {
        guard let route = router.pendingRoute, !router.hasUnsavedEntry else { return }
        router.pendingRoute = nil
        if case .profile(let connectionKey) = route {
            // Deleted since the banner was made: just opening the app is fine.
            guard let connection = modelContext.connection(withReminderKey: connectionKey) else { return }
            activeSheet = nil
            isAddMenuOpen = false
            selectedTab = .home
            if homePath.last !== connection { homePath = [connection] }
        } else if let sheet = ActiveSheet.resolving(route, in: modelContext) {
            activeSheet = sheet
        }
    }
}

// MARK: - Bottom Bar

/// The floating tab bar — except while a connection detail view is open, when
/// it morphs into one long "New Moment" button. Tabs make no sense mid-stack
/// (switching away and back used to strand you on the detail view), and the
/// bottom of the screen is where a log button belongs for one-handed use.
///
/// The bar hugs its items. The + only belongs with the journal: on Settings
/// the bar is just the two tabs, and the + springs back in between them on
/// the way back. Its menu rises above it as two capsules — the system `Menu`
/// grew out of the button and covered the bar.
private struct BottomBar: View {
    @Binding var selectedTab: AppTab
    @Binding var isAddMenuOpen: Bool
    let canAddMoment: Bool
    let detailConnection: Connection?
    let onAdd: (ActiveSheet) -> Void
    let onNewMoment: (Connection) -> Void

    /// Both tabs share one width so the + sits dead center; it grows with
    /// Dynamic Type up to a cap that keeps the bar on screen.
    @ScaledMetric(relativeTo: .caption2) private var tabWidth: CGFloat = 90
    /// The detail state's button keeps its own, slimmer height — the bar
    /// morphs to it rather than stretching the tab bar's.
    @ScaledMetric(relativeTo: .headline) private var newMomentHeight: CGFloat = 54

    private var isDetail: Bool { detailConnection != nil }
    private var showsAdd: Bool { selectedTab == .home }

    var body: some View {
        VStack(spacing: 12) {
            if isAddMenuOpen {
                AddMenu(canAddMoment: canAddMoment) { sheet in
                    isAddMenuOpen = false
                    onAdd(sheet)
                }
                .transition(
                    .scale(scale: 0.5, anchor: .bottom)
                        .combined(with: .offset(y: 24))
                        .combined(with: .opacity)
                )
            }
            bar
        }
        .padding(.bottom, 8)
        // While the menu is open, VoiceOver stays on it and the bar, and the
        // escape gesture closes it like a tap outside does.
        .accessibilityAddTraits(isAddMenuOpen ? .isModal : [])
        .accessibilityAction(.escape) { isAddMenuOpen = false }
        .sensoryFeedback(.impact(weight: .light), trigger: isAddMenuOpen) { _, isOpen in isOpen }
    }

    private var bar: some View {
        tabBar
            .opacity(isDetail ? 0 : 1)
            .allowsHitTesting(!isDetail)
            .accessibilityHidden(isDetail)
            // The detail state stretches the same capsule to full width; the
            // button lives in an overlay so it never sizes the bar itself.
            .frame(maxWidth: isDetail ? .infinity : nil)
            .frame(height: isDetail ? newMomentHeight : nil)
            .overlay {
                if let connection = detailConnection {
                    newMomentButton(for: connection)
                        .transition(.opacity)
                }
            }
            // One capsule shared by both states (contents crossfade over it),
            // so the switch reads as the bar morphing rather than being swapped out.
            .background {
                ZStack {
                    GlassCapsule(tint: 0.2).opacity(isDetail ? 0 : 1)
                    Capsule()
                        .fill(Color.nookForestGreen)
                        .opacity(isDetail ? 1 : 0)
                }
            }
            .padding(.horizontal, isDetail ? 24 : 0)
            .animation(.spring(duration: 0.35), value: isDetail)
            .animation(.bouncy(duration: 0.4), value: showsAdd)
    }

    private func newMomentButton(for connection: Connection) -> some View {
        Button {
            onNewMoment(connection)
        } label: {
            Label("New Moment", systemImage: "plus.bubble.fill")
                .font(.headline)
                .foregroundStyle(Color.nookCream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Capsule())
        }
        .accessibilityLabel("Log a new moment")
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            tabButton(icon: "house", filledIcon: "house.fill", label: "Connections", isSelected: selectedTab == .home) {
                isAddMenuOpen = false
                selectedTab = .home
            }

            if showsAdd {
                addButton
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }

            tabButton(icon: "gearshape", filledIcon: "gearshape.fill", label: "Settings", isSelected: selectedTab == .settings) {
                isAddMenuOpen = false
                selectedTab = .settings
            }
        }
        .padding(6)
    }

    private var addButton: some View {
        Button {
            isAddMenuOpen.toggle()
        } label: {
            // A filled, bordered circle with no caption: reads as a button
            // living in the bar, not a third tab — the tabs own the green
            // selection tint, so this stays visually distinct. It turns into
            // an × while its menu is open.
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.nookCream)
                .rotationEffect(.degrees(isAddMenuOpen ? 45 : 0))
                .frame(width: 52, height: 52)
                .background(SwiftUI.Circle().fill(Color.nookForestGreen))
                .overlay(SwiftUI.Circle().strokeBorder(Color.nookCream, lineWidth: 2))
                .padding(.horizontal, 7)
        }
        .accessibilityLabel(isAddMenuOpen ? "Close" : "Add")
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
            // Selected and unselected are two whole labels that fade into
            // each other, each flattened into one layer: fading only the icon
            // (or swapping its symbol) let it lag behind its caption while
            // the bar resized around the + coming and going.
            ZStack {
                tabLabel(icon: icon, label: label)
                    .foregroundStyle(Color.secondary)
                    .compositingGroup()
                    .opacity(isSelected ? 0 : 1)
                tabLabel(icon: filledIcon, label: label)
                    .foregroundStyle(Color.nookForestGreen)
                    .compositingGroup()
                    .opacity(isSelected ? 1 : 0)
            }
            .frame(width: min(tabWidth, 120), height: 52)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func tabLabel(icon: String, label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.title2)
            Text(label)
                .font(.caption2)
                .lineLimit(1)
        }
    }
}

/// The Add menu: two capsules stacked above the +, New Moment nearest the
/// thumb. Equal widths with icons in one column, like a menu's rows.
private struct AddMenu: View {
    let canAddMoment: Bool
    let onSelect: (ActiveSheet) -> Void

    var body: some View {
        VStack(spacing: 10) {
            item("New Connection", systemImage: "person.badge.plus", sheet: .newConnection)
            item("New Moment", systemImage: "plus.bubble", sheet: .newMoment(nil))
                // Nobody to attribute a moment to yet.
                .disabled(!canAddMoment)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func item(_ title: String, systemImage: String, sheet: ActiveSheet) -> some View {
        Button {
            onSelect(sheet)
        } label: {
            MenuCapsuleLabel(title: title, systemImage: systemImage)
        }
        .buttonStyle(PressScaleButtonStyle())
    }
}

private struct MenuCapsuleLabel: View {
    let title: String
    let systemImage: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Label {
            Text(title)
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Color.nookForestGreen)
        }
        .font(.body.weight(.medium))
        .opacity(isEnabled ? 1 : 0.35)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .background(GlassCapsule())
        .contentShape(Capsule())
    }
}

/// A light press-down for the menu capsules, the same on every iOS version.
private struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// Liquid Glass on iOS 26+, tinted cream: plain `.regular` glass lets the
/// rows beneath show through as a dark smear (iOS 27 renders it no
/// differently, and its SDK adds no denser variant). The tint sets how much
/// shows: the bar keeps some see-through glass, the menu capsules — labels
/// sitting right on list rows — tint more. thinMaterial capsule on earlier
/// versions.
private struct GlassCapsule: View {
    var tint: Double = 0.7

    var body: some View {
        if #available(iOS 26, *) {
            Color.clear
                .glassEffect(.regular.tint(Color.nookCream.opacity(tint)), in: Capsule())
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
        .environment(BackupStatus())
        .environment(NotificationScheduler())
        .environment(AppRouter())
}
