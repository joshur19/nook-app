import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(CircleSettings.self) private var settings
    @Environment(BackupStatus.self) private var backupStatus
    @Environment(NotificationScheduler.self) private var scheduler
    @Environment(\.openURL) private var openURL
    @Environment(\.modelContext) private var modelContext

    @State private var exportDocument: CSVDocument?
    @State private var isImporting = false
    @State private var importMessage: String?

    /// Friendly cadence choices; `nil` means Off (no heartbeats).
    private static let intervalOptions: [Int?] = [nil, 7, 14, 30, 60, 90, 180, 365]

    private static let privacyURL = URL(string: "https://joshur19.github.io/nook-app/privacy")!
    private static let supportURL = URL(string: "https://joshur19.github.io/nook-app/support")!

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
                    // Without this the switch reads as on while iOS drops
                    // everything Nook schedules.
                    if scheduler.isBlockedBySystem {
                        Button("Allow in iOS Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    if scheduler.isBlockedBySystem {
                        Text("Notifications are off for Nook, so no reminders can arrive.")
                    } else {
                        Text("Gentle reminders to reach out, at each circle's rhythm below. To quiet one person, use ⋯ on their page.")
                    }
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
                    Text("Nook nudges you to reach out at roughly these rhythms. Logging a moment, or answering a nudge with “We've talked”, resets the clock.")
                }

                Section {
                    LabeledContent("Last backup", value: lastBackupText)
                    Button("Export CSV") { exportDocument = .journal(in: modelContext) }
                    Button("Import CSV") { isImporting = true }
                } header: {
                    Text("Backup")
                } footer: {
                    // Nook is local-only: this file is the one copy that
                    // survives a lost phone or a deleted app.
                    Text("Your whole journal as one CSV file. Keep it somewhere off this iPhone, like iCloud Drive. Importing only adds what's missing.")
                }

                // App Review requires the privacy policy to be reachable from
                // inside the app. The pages live in docs/ (GitHub Pages).
                Section {
                    Link("Privacy Policy", destination: Self.privacyURL)
                    Link("Support", destination: Self.supportURL)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.nookCream.ignoresSafeArea())
            .contentMargins(.bottom, NookTheme.tabBarClearance, for: .scrollContent)
            .navigationTitle("Settings")
            .journalExporter(document: $exportDocument)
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

    private var lastBackupText: String {
        backupStatus.lastExportAt?.formatted(date: .abbreviated, time: .omitted) ?? "Never"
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
                .submitLabel(.done)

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

#Preview {
    SettingsView()
        .environment(CircleSettings())
        .environment(BackupStatus())
        .environment(NotificationScheduler())
}
