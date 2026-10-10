import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(CircleSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext

    @State private var exportDocument: CSVDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var importMessage: String?

    /// Friendly cadence choices; `nil` means Off (no heartbeats).
    private static let intervalOptions: [Int?] = [nil, 7, 14, 30, 60, 90, 180, 365]

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                // The master switch, under a header of its own so it doesn't
                // float above the circles unexplained. Its footer also points
                // at the per-person mute — muting existed long before anyone
                // could find it.
                Section {
                    Toggle("Check-in nudges", isOn: $settings.checkInNudgesEnabled)
                        .tint(Color.nookForestGreen)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Gentle reminders to reach out, at each circle's rhythm below. Birthdays and follow-ups you planned arrive either way. To quiet one person, use ⋯ on their page.")
                }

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
                    Text("Nook nudges you to reach out at roughly these rhythms — a few days of natural drift keeps it human. Logging a moment, or answering a nudge with “We've talked”, resets the clock.")
                }

                Section {
                    Button("Export CSV", action: beginExport)
                    Button("Import CSV") { isImporting = true }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Your journal as a single CSV file. It never leaves this device unless you share it; importing adds what's missing and never duplicates.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.nookCream.ignoresSafeArea())
            .contentMargins(.bottom, NookTheme.tabBarClearance, for: .scrollContent)
            .navigationTitle("Settings")
            .fileExporter(
                isPresented: $isExporting,
                document: exportDocument,
                contentType: .commaSeparatedText,
                defaultFilename: Self.exportFilename()
            ) { _ in }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.commaSeparatedText, .plainText]
            ) { result in
                handleImport(result)
            }
            .alert(
                "Import",
                isPresented: Binding(
                    get: { importMessage != nil },
                    set: { if !$0 { importMessage = nil } }
                )
            ) {
                Button("OK") {}
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    // MARK: - Backup

    private func beginExport() {
        let connections = (try? modelContext.fetch(FetchDescriptor<Connection>())) ?? []
        exportDocument = CSVDocument(text: CSVBackup.export(connections))
        isExporting = true
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let summary = try CSVBackup.importCSV(text, into: modelContext)
            importMessage = Self.importMessage(for: summary)
        } catch {
            importMessage = "Couldn't read that file. Make sure it's a CSV exported from Nook."
        }
    }

    private static func exportFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "Nook Backup \(formatter.string(from: .now))"
    }

    private static func importMessage(for summary: CSVBackup.ImportSummary) -> String {
        var message: String
        if summary.connectionsAdded == 0 && summary.momentsAdded == 0 {
            message = "Nothing new — everything in that file is already here."
        } else {
            message = "Added \(summary.connectionsAdded) connection(s) and \(summary.momentsAdded) moment(s)."
        }
        if summary.rowsSkipped > 0 {
            message += " Skipped \(summary.rowsSkipped) unreadable row(s)."
        }
        return message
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
            // Keeps its choice while the master switch is off, just inert.
            .disabled(!settings.checkInNudgesEnabled)
        }
    }

    private static func intervalLabel(_ days: Int?) -> String {
        switch days {
        case nil: return "Off"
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

/// Thin `FileDocument` wrapper so `fileExporter` can hand the CSV to Files,
/// AirDrop, iCloud Drive — wherever the user points it.
struct CSVDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        let data = configuration.file.regularFileContents ?? Data()
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

#Preview {
    SettingsView()
        .environment(CircleSettings())
}
