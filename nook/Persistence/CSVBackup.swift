import Foundation
import SwiftData

/// Plain-file backup: the whole journal as one CSV, exported and re-imported
/// from Settings. Keeps the app 100% local — the user owns the file and
/// decides where it goes.
///
/// Format: one header row, then one row per moment with its connection's
/// fields repeated; a connection without moments gets a single row with the
/// moment columns empty. Import groups rows back into connections by
/// (name, created_at) and merges instead of duplicating — re-importing a
/// backup, or importing into a journal that already holds part of the data,
/// never creates copies. Someone renamed or a moment reworded since the backup
/// is recognized by its timestamp and keeps its current text. Matched
/// connections keep their current vault fields; import only ever adds.
///
/// Import resolves columns **by header name**, not position: only
/// `requiredColumns` must be present, a missing optional column reads as
/// empty, and unknown columns are ignored. Backups from any version — older
/// ones lack columns added since — keep importing forever, so new columns
/// can be added freely (at the end of the connection fields, by convention).
enum CSVBackup {
    static let header = [
        "name", "circle", "birthday", "partner", "how_we_met",
        "custom_field_label", "custom_field_value", "created_at",
        "nudges_muted", "last_contact_at",
        "custom_field_2_label", "custom_field_2_value",
        "custom_field_3_label", "custom_field_3_value",
        "moment_date", "moment_content", "follow_up_topic", "follow_up_date",
    ]

    /// What makes a file a Nook backup; every other column is optional.
    static let requiredColumns: Set<String> = ["name", "circle"]

    struct ImportSummary: Equatable {
        var connectionsAdded = 0
        var momentsAdded = 0
        var rowsSkipped = 0
    }

    enum ImportError: Error, LocalizedError {
        case unrecognizedHeader

        var errorDescription: String? {
            "This file doesn't look like a Nook backup."
        }
    }

    /// Round-tripped timestamps lose sub-millisecond precision, so equality
    /// checks against stored dates use this tolerance instead of `==`.
    private static let timestampTolerance: TimeInterval = 1

    /// Exports carry milliseconds. Matching on the timestamp alone gets no
    /// more slack than that: people imported together are created moments apart.
    private static let exportPrecision: TimeInterval = 0.002

    // MARK: - Export

    static func export(_ connections: [Connection]) -> String {
        let sorted = connections.sorted {
            ($0.createdAt, $0.name) < ($1.createdAt, $1.name)
        }
        var rows = [encodeRow(header)]
        for connection in sorted {
            let fields = connection.customFields
            let base = [
                connection.name,
                connection.circle.displayName.lowercased(),
                connection.birthday.map {
                    birthdayString(for: $0, year: connection.birthYear)
                } ?? "",
                connection.partnerName ?? "",
                connection.howWeMet ?? "",
                fields[0].label ?? "",
                fields[0].value ?? "",
                timestampString(for: connection.createdAt),
                connection.nudgesMuted ? "true" : "false",
                connection.lastContactAt.map(timestampString) ?? "",
                fields[1].label ?? "",
                fields[1].value ?? "",
                fields[2].label ?? "",
                fields[2].value ?? "",
            ]
            let moments = connection.moments.sorted { $0.date < $1.date }
            if moments.isEmpty {
                rows.append(encodeRow(base + ["", "", "", ""]))
                continue
            }
            for moment in moments {
                rows.append(encodeRow(base + [
                    timestampString(for: moment.date),
                    moment.content,
                    moment.followUpTopic ?? "",
                    moment.followUpDate.map(timestampString) ?? "",
                ]))
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }

    // MARK: - Import

    /// Parses `text` and merges its rows into `context`. Rows that can't be
    /// read (wrong column count, unknown circle, missing name) are counted and
    /// skipped rather than failing the whole import. Saves at the end when
    /// anything changed, which also re-syncs the notification schedule.
    @discardableResult
    static func importCSV(
        _ text: String, into context: ModelContext, calendar: Calendar = .current
    ) throws -> ImportSummary {
        let rows = parse(text)
        guard let headerRow = rows.first else { throw ImportError.unrecognizedHeader }
        // First occurrence wins should a column appear twice.
        var columns: [String: Int] = [:]
        for (index, name) in headerRow.map(normalized).enumerated() where columns[name] == nil {
            columns[name] = index
        }
        guard requiredColumns.isSubset(of: columns.keys) else {
            throw ImportError.unrecognizedHeader
        }

        // Linear matching keeps the tolerance-based comparison simple; the
        // data volumes here (hundreds of connections at most) don't need more.
        var known = (try? context.fetch(FetchDescriptor<Connection>())) ?? []
        var summary = ImportSummary()
        var updatedExisting = false

        // What the file itself contains, to tell "renamed since the backup"
        // from "someone else created at the same instant" (see the matching).
        func column(_ name: String, of row: [String]) -> String {
            guard row.count == headerRow.count, let index = columns[name] else { return "" }
            return row[index]
        }
        let namesInFile = Set(rows.dropFirst().map {
            column("name", of: $0).trimmingCharacters(in: .whitespacesAndNewlines)
        })
        let contentsInFile = Set(rows.dropFirst().map { column("moment_content", of: $0) })
        /// Moments that already stand for a row, so two rows never share one.
        var claimedMoments: Set<ObjectIdentifier> = []

        for row in rows.dropFirst() {
            // A row narrower or wider than its own header is misaligned
            // (broken quoting, hand edits) — no column can be trusted.
            guard row.count == headerRow.count else {
                if row.contains(where: { !$0.isEmpty }) { summary.rowsSkipped += 1 }
                continue
            }
            func field(_ name: String) -> String { column(name, of: row) }

            let name = field("name").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, let circle = parseCircle(field("circle")) else {
                summary.rowsSkipped += 1
                continue
            }
            let createdAt = parseTimestamp(field("created_at"))
            let lastContactAt = parseTimestamp(field("last_contact_at"))

            let connection: Connection
            let sameName = known.first { candidate in
                candidate.name == name && (createdAt.map {
                    abs(candidate.createdAt.timeIntervalSince($0)) < timestampTolerance
                } ?? true)
            }
            // Renamed since the backup: created at the same instant, under a
            // name the file doesn't know. Anything ambiguous counts as new.
            let renamed = createdAt.flatMap { createdAt -> Connection? in
                let candidates = known.filter {
                    abs($0.createdAt.timeIntervalSince(createdAt)) < exportPrecision
                        && !namesInFile.contains($0.name)
                }
                return candidates.count == 1 ? candidates[0] : nil
            }
            if let existing = sameName ?? renamed {
                connection = existing
                // Vault fields stay as they are, but a later "We've talked"
                // is a fact like a moment: the newer contact date wins.
                if let lastContactAt, lastContactAt > (existing.lastContactAt ?? .distantPast) {
                    existing.lastContactAt = lastContactAt
                    updatedExisting = true
                }
            } else {
                let birthday = parseBirthday(field("birthday"), calendar: calendar)
                // Rows close up like in the Vault: a gap in the file (only
                // field 3 filled, say) doesn't leave empty rows above it.
                let customFields = CustomField.compacted(
                    ["custom_field", "custom_field_2", "custom_field_3"].map { prefix in
                        CustomField(
                            label: optional(field(prefix + "_label")),
                            value: optional(field(prefix + "_value"))
                        )
                    }
                )
                connection = Connection(
                    name: name,
                    birthday: birthday?.date,
                    birthYear: birthday?.year,
                    circle: circle,
                    partnerName: optional(field("partner")),
                    howWeMet: optional(field("how_we_met")),
                    customFields: customFields,
                    nudgesMuted: parseBool(field("nudges_muted")),
                    lastContactAt: lastContactAt,
                    createdAt: createdAt ?? .now
                )
                // Ground rule: insert before linking any moment to it.
                context.insert(connection)
                known.append(connection)
                summary.connectionsAdded += 1
            }

            guard let momentDate = parseTimestamp(field("moment_date")) else { continue }
            let content = field("moment_content")
            let sameInstant = connection.moments.filter {
                abs($0.date.timeIntervalSince(momentDate)) < timestampTolerance
            }
            // The same words, or reworded since the backup: text the file
            // doesn't know, on a moment no other row stands for.
            if let logged = sameInstant.first(where: { $0.content == content })
                ?? sameInstant.first(where: {
                    !contentsInFile.contains($0.content) && !claimedMoments.contains(ObjectIdentifier($0))
                }) {
                claimedMoments.insert(ObjectIdentifier(logged))
                continue
            }

            // The follow-up invariant: topic and date together or not at all.
            let topic = optional(field("follow_up_topic"))
            let followUpDate = parseTimestamp(field("follow_up_date"))
            let followUpIsComplete = topic != nil && followUpDate != nil
            let moment = Moment(
                date: momentDate,
                content: content,
                followUpTopic: followUpIsComplete ? topic : nil,
                followUpDate: followUpIsComplete ? followUpDate : nil,
                connection: connection
            )
            context.insert(moment)
            claimedMoments.insert(ObjectIdentifier(moment))
            summary.momentsAdded += 1
        }

        if summary.connectionsAdded > 0 || summary.momentsAdded > 0 || updatedExisting {
            context.saveLoggingErrors()
        }
        return summary
    }

    // MARK: - CSV encoding (RFC 4180)

    private static func encodeRow(_ fields: [String]) -> String {
        fields.map(encodeField).joined(separator: ",")
    }

    private static func encodeField(_ value: String) -> String {
        guard value.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" })
        else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Minimal RFC 4180 parser: quoted fields may contain commas, doubled
    /// quotes, and newlines; rows end at LF, CR, or CRLF. Works on Unicode
    /// scalars, not characters: Swift reads CRLF as a single character that
    /// equals neither half, so a file re-saved by a spreadsheet once parsed as
    /// one giant header row and "imported" nothing.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false

        func endField() {
            row.append(String(field))
            field.removeAll()
        }

        let scalars = text.unicodeScalars
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            let next = scalars.index(after: index)
            let nextScalar = next < scalars.endIndex ? scalars[next] : nil
            index = next

            if inQuotes {
                if scalar != "\"" {
                    field.append(scalar)
                } else if nextScalar == "\"" {
                    field.append(scalar)
                    index = scalars.index(after: next)
                } else {
                    inQuotes = false
                }
                continue
            }
            switch scalar {
            case "\"":
                inQuotes = true
            case ",":
                endField()
            case "\n", "\r":
                if scalar == "\r", nextScalar == "\n" { index = scalars.index(after: next) }
                endField()
                rows.append(row)
                row = []
            default:
                field.append(scalar)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            endField()
            rows.append(row)
        }
        return rows
    }

    // MARK: - Field formats

    private static let fractionalTimestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainTimestampFormatter = ISO8601DateFormatter()

    private static func timestampString(for date: Date) -> String {
        fractionalTimestampFormatter.string(from: date)
    }

    /// Accepts ISO 8601 with or without fractional seconds, so hand-edited
    /// files import as well as exported ones.
    private static func parseTimestamp(_ raw: String) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        return fractionalTimestampFormatter.date(from: value)
            ?? plainTimestampFormatter.date(from: value)
    }

    /// Birthdays are year-less in the model (stored against reference year
    /// 2000), so the CSV carries them as "MM-dd" — or "yyyy-MM-dd" when the
    /// birth year is known.
    private static func birthdayString(for date: Date, year: Int?) -> String {
        let (month, day) = BirthdayDate.monthDay(of: date)
        let monthDay = String(format: "%02d-%02d", month, day)
        return year.map { String(format: "%04d-", $0) + monthDay } ?? monthDay
    }

    /// Reads "MM-dd" or "yyyy-MM-dd" (every export before birth years wrote
    /// "MM-dd", so a year in the file is a real one). A day that doesn't
    /// exist makes the birthday unreadable; a year that can't hold the day
    /// (Feb 29 in a common year) or lies outside the pickers' range is
    /// dropped, and the month and day still import.
    private static func parseBirthday(_ raw: String, calendar: Calendar) -> (date: Date, year: Int?)? {
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: "-").map(String.init)
        guard parts.count == 2 || parts.count == 3,
              let month = Int(parts[parts.count - 2]), let day = Int(parts[parts.count - 1]),
              (1...12).contains(month),
              (1...BirthdayDate.daysInMonth(month, year: nil, calendar: calendar)).contains(day),
              let date = BirthdayDate.storageDate(month: month, day: day)
        else { return nil }
        let year = parts.count == 3 ? Int(parts[0]) : nil
        guard let year,
              BirthdayDate.selectableYears(calendar: calendar).contains(year),
              BirthdayDate.fullDate(month: month, day: day, year: year, calendar: calendar) != nil
        else { return (date, nil) }
        return (date, year)
    }

    /// Circle names exported before the July 2026 rename (Inner/Frequent/
    /// Distant/Acquaintance → Everyday/Often/Sometimes/Rarely) must keep
    /// importing, so old backups never rot.
    private static let legacyCircleNames: [String: Circle] = [
        "inner": .inner,
        "frequent": .frequent,
        "distant": .distant,
        "acquaintance": .acquaintance,
    ]

    private static func parseCircle(_ raw: String) -> Circle? {
        let value = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if let match = Circle.allCases.first(where: { $0.displayName.lowercased() == value }) {
            return match
        }
        if let legacy = legacyCircleNames[value] { return legacy }
        if let rawValue = Int(value) { return Circle(rawValue: rawValue) }
        return nil
    }

    /// Lenient on purpose — hand-edited files may say "yes" or "1".
    private static func parseBool(_ raw: String) -> Bool {
        ["true", "yes", "1"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
    }

    private static func optional(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Header comparison ignores case, stray whitespace, and a UTF-8 BOM.
    private static func normalized(_ field: String) -> String {
        field
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
    }
}
