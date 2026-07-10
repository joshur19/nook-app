import SwiftUI

struct SettingsView: View {
    @Environment(CircleSettings.self) private var settings

    /// Friendly cadence choices; `nil` means manual-only (no heartbeats).
    private static let intervalOptions: [Int?] = [nil, 7, 14, 30, 60, 90, 180, 365]

    var body: some View {
        NavigationStack {
            Form {
                // One row per circle — color, name, and nudge cadence side by
                // side — instead of a whole section each; the footer carries
                // the explanation once.
                Section {
                    ForEach(Circle.allCases) { circle in
                        circleRow(for: circle)
                    }
                } header: {
                    // "Nudges" sits over the cadence menus so the bare
                    // dropdowns don't need per-row labels.
                    HStack {
                        Text("Circles")
                        Spacer()
                        Text("Nudges")
                    }
                } footer: {
                    Text("Nook nudges you to reach out at roughly these rhythms — a few days of natural drift keeps it human. Logging a moment resets the clock.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.nookCream.ignoresSafeArea())
            .contentMargins(.bottom, NookTheme.tabBarClearance, for: .scrollContent)
            .navigationTitle("Settings")
        }
    }

    @ViewBuilder
    private func circleRow(for circle: Circle) -> some View {
        HStack(spacing: 12) {
            ColorPicker("", selection: colorBinding(for: circle))
                .labelsHidden()
                .frame(width: 28)

            TextField(circle.displayName, text: labelBinding(for: circle))

            Spacer(minLength: 8)

            Picker("Nudges", selection: intervalBinding(for: circle)) {
                ForEach(Self.intervalOptions, id: \.self) { option in
                    Text(Self.intervalLabel(option)).tag(option)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private static func intervalLabel(_ days: Int?) -> String {
        switch days {
        case nil: return "Manual"
        case 7: return "Weekly"
        case 14: return "Every 2 weeks"
        case 30: return "Monthly"
        case 60: return "Every 2 months"
        case 90: return "Every 3 months"
        case 180: return "Every 6 months"
        case 365: return "Yearly"
        case let value?: return "Every \(value) days"
        }
    }

    private func intervalBinding(for circle: Circle) -> Binding<Int?> {
        Binding(
            get: { settings.heartbeatDays(for: circle) },
            set: { value in
                switch circle {
                case .inner:        settings.innerIntervalDays        = value
                case .frequent:     settings.frequentIntervalDays     = value
                case .distant:      settings.distantIntervalDays      = value
                case .acquaintance: settings.acquaintanceIntervalDays = value
                }
            }
        )
    }

    private func colorBinding(for circle: Circle) -> Binding<Color> {
        Binding(
            get: { settings.color(for: circle) },
            set: { color in
                switch circle {
                case .inner:        settings.innerColorHex        = color.hexString
                case .frequent:     settings.frequentColorHex     = color.hexString
                case .distant:      settings.distantColorHex      = color.hexString
                case .acquaintance: settings.acquaintanceColorHex = color.hexString
                }
            }
        )
    }

    private func labelBinding(for circle: Circle) -> Binding<String> {
        Binding(
            // Reads the raw stored value (not label(for:), which falls back to the
            // default) so clearing the field doesn't snap back while editing.
            get: {
                switch circle {
                case .inner:        return settings.innerLabel
                case .frequent:     return settings.frequentLabel
                case .distant:      return settings.distantLabel
                case .acquaintance: return settings.acquaintanceLabel
                }
            },
            set: { value in
                switch circle {
                case .inner:        settings.innerLabel        = value
                case .frequent:     settings.frequentLabel     = value
                case .distant:      settings.distantLabel      = value
                case .acquaintance: settings.acquaintanceLabel = value
                }
            }
        )
    }
}

#Preview {
    SettingsView()
        .environment(CircleSettings())
}
