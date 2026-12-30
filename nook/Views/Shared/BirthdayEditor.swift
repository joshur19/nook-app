import SwiftUI

/// A birthday as the editors handle it: month and day, plus the year when
/// the user knows it.
struct BirthdayParts: Equatable {
    var month: Int
    var day: Int
    var year: Int?
}

/// How the birthday editor takes input.
enum BirthdayEntryMode {
    case wheels
    case keyboard
}

/// The keyboard alternative to the wheels: day, month and an optional year
/// as separate number fields, ordered the way the locale writes dates. Never
/// a free-text date — "3/12" is March 12 in one locale and 3 December in the
/// next.
struct TypedBirthday: Equatable {
    enum Field: Hashable {
        case day, month, year
    }

    var day = ""
    var month = ""
    var year = ""

    init() {}

    init(_ parts: BirthdayParts) {
        day = String(parts.day)
        month = String(parts.month)
        year = parts.year.map { String($0) } ?? ""
    }

    subscript(field: Field) -> String {
        get {
            switch field {
            case .day: day
            case .month: month
            case .year: year
            }
        }
        set {
            switch field {
            case .day: day = newValue
            case .month: month = newValue
            case .year: year = newValue
            }
        }
    }

    /// The fields in the locale's date order: month–day–year for en_US,
    /// day–month–year for de_DE, year–month–day for ja_JP.
    static func fieldOrder(for locale: Locale) -> [Field] {
        let pattern = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? ""
        // Quoted literals are text, not fields; drop them before searching.
        let unquoted = pattern
            .split(separator: "'", omittingEmptySubsequences: false)
            .enumerated()
            .filter { $0.offset.isMultiple(of: 2) }
            .map(\.element)
            .joined()
        let positions = [(Field.day, Character("d")), (.month, "M"), (.year, "y")]
            .compactMap { field, symbol in unquoted.firstIndex(of: symbol).map { (field, $0) } }
        guard positions.count == 3 else { return [.day, .month, .year] }
        return positions.sorted { $0.1 < $1.1 }.map(\.0)
    }

    static func maxLength(of field: Field) -> Int {
        field == .year ? 4 : 2
    }

    /// ASCII digits only (number pads in some locales type other digit
    /// scripts), at most the field's length.
    static func sanitized(_ text: String, for field: Field) -> String {
        let digits = text.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }
        return digits.prefix(maxLength(of: field)).map(String.init).joined()
    }

    /// Whether `field` can't take another digit, so typing moves on: it's
    /// full, or its first digit can't start a two-digit value (day 4–9,
    /// month 2–9).
    func isFilled(_ field: Field) -> Bool {
        let text = self[field]
        guard text.count < Self.maxLength(of: field) else { return true }
        guard text.count == 1, let digit = Int(text) else { return false }
        switch field {
        case .day: return digit >= 4
        case .month: return digit >= 2
        case .year: return false
        }
    }

    /// Day and month entered, and the year either left out or complete —
    /// the point where a wrong date is worth pointing out.
    var isComplete: Bool {
        !day.isEmpty && !month.isEmpty && (year.isEmpty || year.count == 4)
    }

    /// The entered date when it's a real one: a month 1–12, a day that month
    /// has (Feb 29 only without a year or in a leap year), a year from
    /// `BirthdayDate.earliestYear` to now.
    func resolved(now: Date = .now, calendar: Calendar = .current) -> BirthdayParts? {
        guard isComplete, let month = Int(month), let day = Int(day), (1...12).contains(month) else {
            return nil
        }
        let year = Int(year)
        if let year, !BirthdayDate.selectableYears(now: now, calendar: calendar).contains(year) {
            return nil
        }
        guard (1...BirthdayDate.daysInMonth(month, year: year, calendar: calendar)).contains(day) else {
            return nil
        }
        return BirthdayParts(month: month, day: day, year: year)
    }
}

/// Edits a birthday: month and day, plus an optional year. Always opens on
/// the wheels; typing is a choice made each time (the toolbar toggle), never
/// remembered. Edits are held locally and committed on Done, so a
/// swipe-dismiss changes nothing.
struct BirthdayEditorSheet: View {
    @Binding var birthday: Date?
    @Binding var birthYear: Int?

    @Environment(\.dismiss) private var dismiss
    @State private var mode: BirthdayEntryMode = .wheels

    /// The wheels' selection.
    @State private var parts: BirthdayParts
    /// The typed fields' text.
    @State private var typed = TypedBirthday()
    @FocusState private var focusedField: TypedBirthday.Field?
    /// What the wheels opened on: unchanged and no birthday yet means the
    /// typed fields start blank rather than on today's date.
    private let initialParts: BirthdayParts
    private let isNewBirthday: Bool

    private let fieldOrder = TypedBirthday.fieldOrder(for: .current)

    init(birthday: Binding<Date?>, birthYear: Binding<Int?>) {
        _birthday = birthday
        _birthYear = birthYear
        let existing = birthday.wrappedValue
        let today = BirthdayDate.gregorian(like: .current).dateComponents([.month, .day], from: .now)
        let (month, day) = existing.map(BirthdayDate.monthDay) ?? (today.month ?? 1, today.day ?? 1)
        let parts = BirthdayParts(
            month: month,
            day: day,
            year: existing != nil ? birthYear.wrappedValue : nil
        )
        _parts = State(initialValue: parts)
        initialParts = parts
        isNewBirthday = existing == nil
    }

    private var selection: BirthdayParts? {
        switch mode {
        case .wheels: parts
        case .keyboard: typed.resolved()
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .wheels:
                    MonthDayPicker(month: $parts.month, day: $parts.day, year: $parts.year)
                        .padding(.horizontal)
                case .keyboard:
                    typedFields
                }
            }
            .navigationTitle("Birthday")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        birthday = nil
                        birthYear = nil
                        dismiss()
                    }
                    .foregroundStyle(Color.nookTerracotta)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        mode = mode == .wheels ? .keyboard : .wheels
                    } label: {
                        Image(systemName: mode == .wheels ? "keyboard" : "calendar")
                    }
                    .accessibilityLabel(mode == .wheels ? "Type the date" : "Use the wheels")
                }
                if #available(iOS 26, *) {
                    // Glass capsules of their own: sharing one, the toggle
                    // and Done read as a single button.
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: commit)
                        .disabled(selection == nil)
                }
            }
        }
        // Fixed detents that hug the content instead of .medium's half
        // screen: wheels are ~216pt + inline nav bar + home indicator; the
        // typed fields are shorter and ride on top of the keyboard.
        .presentationDetents([mode == .wheels ? .height(320) : .height(190)])
        // Opaque: the system sheet material lets the green New Moment bar
        // behind bleed through.
        .presentationBackground(Color.nookCream)
        .onChange(of: mode) { _, newMode in
            switch newMode {
            case .keyboard:
                // A new birthday the wheels never moved for types into blank
                // fields: clearing today's date first would be a chore.
                let untouched = isNewBirthday && parts == initialParts
                typed = untouched ? TypedBirthday() : TypedBirthday(parts)
                focusedField = fieldOrder.first
            case .wheels:
                if let resolved = typed.resolved() { parts = resolved }
                focusedField = nil
            }
        }
    }

    private var typedFields: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(fieldOrder, id: \.self) { field in
                    VStack(spacing: 6) {
                        Text(title(for: field))
                            .font(.caption)
                            .foregroundStyle(Color.nookMuted)
                        TextField(placeholder(for: field), text: $typed[field])
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.center)
                            .font(.title2.monospacedDigit())
                            .focused($focusedField, equals: field)
                            .padding(.vertical, 10)
                            .frame(width: field == .year ? 96 : 64)
                            .background(RoundedRectangle(cornerRadius: 12).fill(.background))
                            .accessibilityLabel(title(for: field))
                    }
                }
            }

            Text(isTypedDateWrong ? "That date doesn't look right." : "The year is optional.")
                .font(.footnote)
                .foregroundStyle(isTypedDateWrong ? Color.nookTerracotta : Color.nookMuted)
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Sanitized here rather than in a custom binding: a TextField doesn't
        // redraw when its setter rejects a keystroke and the state stays put.
        .onChange(of: typed) { old, new in
            for field in fieldOrder {
                let clean = TypedBirthday.sanitized(new[field], for: field)
                if clean != new[field] { typed[field] = clean }
            }
            // A field that just took its last digit hands over to the next —
            // a turn later: focus set while the field is still applying the
            // keystroke is ignored, and the next digits land in the old field.
            if let field = focusedField,
               typed[field].count > old[field].count,
               typed.isFilled(field),
               let index = fieldOrder.firstIndex(of: field),
               index + 1 < fieldOrder.count {
                let next = fieldOrder[index + 1]
                Task { focusedField = next }
            }
        }
    }

    private var isTypedDateWrong: Bool {
        typed.isComplete && typed.resolved() == nil
    }

    private func title(for field: TypedBirthday.Field) -> String {
        switch field {
        case .day: "Day"
        case .month: "Month"
        case .year: "Year"
        }
    }

    private func placeholder(for field: TypedBirthday.Field) -> String {
        switch field {
        case .day: "DD"
        case .month: "MM"
        case .year: "YYYY"
        }
    }

    private func commit() {
        guard let selection else { return }
        birthday = BirthdayDate.storageDate(month: selection.month, day: selection.day)
        birthYear = selection.year
        dismiss()
    }
}

#Preview {
    Text("Vault")
        .sheet(isPresented: .constant(true)) {
            BirthdayEditorSheet(birthday: .constant(nil), birthYear: .constant(nil))
        }
}
