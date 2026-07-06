import SwiftUI

struct SettingsView: View {
    @Environment(CircleSettings.self) private var settings

    /// Friendly cadence choices; `nil` means manual-only (no heartbeats).
    private static let intervalOptions: [Int?] = [nil, 7, 14, 30, 60, 90, 180, 365]

    var body: some View {
        NavigationStack {
            Form {
                ForEach(Circle.allCases) { circle in
                    Section {
                        circleRow(for: circle)
                        intervalRow(for: circle)
                    } header: {
                        Text(settings.label(for: circle))
                    } footer: {
                        if circle == Circle.allCases.last {
                            Text("Nook nudges you to reach out at roughly these rhythms — a few days of natural drift keeps it human. Logging a moment resets the clock.")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.nookCream.ignoresSafeArea())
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
        }
    }

    @ViewBuilder
    private func intervalRow(for circle: Circle) -> some View {
        Picker("Nudges", selection: intervalBinding(for: circle)) {
            ForEach(Self.intervalOptions, id: \.self) { option in
                Text(Self.intervalLabel(option)).tag(option)
            }
        }
    }

    private static func intervalLabel(_ days: Int?) -> String {
        switch days {
        case nil: return "Manual only"
        case 7: return "Roughly every week"
        case 14: return "Roughly every 2 weeks"
        case 30: return "Roughly every month"
        case 60: return "Roughly every 2 months"
        case 90: return "Roughly every 3 months"
        case 180: return "Roughly every 6 months"
        case 365: return "Roughly every year"
        case let value?: return "Roughly every \(value) days"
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
