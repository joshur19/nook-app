import SwiftUI
import SwiftData
import UniformTypeIdentifiers

extension View {
    /// Presents the system file exporter while `document` is set — the user
    /// picks where the backup goes — and records a successful export in
    /// `BackupStatus`. Shared by Settings and Home's backup card.
    func journalExporter(document: Binding<CSVDocument?>) -> some View {
        modifier(JournalExporter(document: document))
    }
}

private struct JournalExporter: ViewModifier {
    @Binding var document: CSVDocument?
    @Environment(BackupStatus.self) private var backupStatus

    func body(content: Content) -> some View {
        content.fileExporter(
            isPresented: Binding(
                get: { document != nil },
                set: { if !$0 { document = nil } }
            ),
            document: document,
            contentType: .commaSeparatedText,
            defaultFilename: Self.filename()
        ) { result in
            // Cancelling (or a failed write) leaves the last backup as it was.
            if case .success = result {
                withAnimation { backupStatus.recordExport() }
            }
        }
    }

    private static func filename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "Nook Backup \(formatter.string(from: .now))"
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

    /// The whole journal, ready to export. (`FileDocument` makes the type
    /// nonisolated; the store is read on the main actor.)
    @MainActor
    static func journal(in context: ModelContext) -> CSVDocument {
        let connections = (try? context.fetch(FetchDescriptor<Connection>())) ?? []
        return CSVDocument(text: CSVBackup.export(connections))
    }

    init(configuration: ReadConfiguration) throws {
        let data = configuration.file.regularFileContents ?? Data()
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
