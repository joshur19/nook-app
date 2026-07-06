import SwiftUI

struct SettingsView: View {
    @Environment(CircleSettings.self) private var settings

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Circle.allCases) { circle in
                        circleRow(for: circle)
                    }
                } header: {
                    Text("Circles")
                } footer: {
                    Text("These labels and colors appear throughout the app.")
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
