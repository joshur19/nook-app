import SwiftUI

// The Vault's building blocks, shared by the profile (`VaultView`) and
// `NewConnectionSheet` so creating someone looks like the profile it
// produces: labels stay visible on the left instead of vanishing
// placeholders, values sit on the right.

/// A vault row: a fixed label on the left, its value on the right.
struct VaultRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .foregroundStyle(Color.nookMuted)

            Spacer(minLength: 16)

            content
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// A single-line text row; empty text is stored as `nil`. Single-line on
/// purpose: vault facts should be a few words, and Return doubling as
/// keyboard dismissal depends on it.
struct VaultTextRow: View {
    let label: String
    let placeholder: String
    @Binding var text: String?

    var body: some View {
        VaultRow(label: label) {
            TextField(
                placeholder,
                text: Binding(
                    get: { text ?? "" },
                    set: { text = $0.isEmpty ? nil : $0 }
                )
            )
            .multilineTextAlignment(.trailing)
            .submitLabel(.done)
        }
    }
}

/// The birthday row: "Mar 12", or "Mar 12, 1990 · 36" when the year is
/// known. Tapping opens `BirthdayEditorSheet`.
struct BirthdayRow: View {
    @Binding var birthday: Date?
    @Binding var birthYear: Int?
    /// Runs when the editor closes, whatever happened in it.
    var onDismiss: () -> Void = {}

    @State private var isEditing = false

    var body: some View {
        VaultRow(label: "Birthday") {
            Button {
                isEditing = true
            } label: {
                if let birthday {
                    Text(Self.text(for: birthday, year: birthYear))
                        .foregroundStyle(.primary)
                } else {
                    // The placeholder tone of the text rows around it.
                    Text("Add birthday")
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $isEditing, onDismiss: onDismiss) {
            BirthdayEditorSheet(birthday: $birthday, birthYear: $birthYear)
        }
    }

    /// Month and day, plus year and current age when the year is known.
    static func text(
        for birthday: Date, year: Int?, now: Date = .now, calendar: Calendar = .current
    ) -> String {
        guard let year, let birthDate = BirthdayDate.fullDate(birthday: birthday, year: year, calendar: calendar) else {
            let day = BirthdayDate.fullDate(birthday: birthday, year: BirthdayDate.referenceYear, calendar: calendar)
            return (day ?? birthday).formatted(.dateTime.month(.abbreviated).day())
        }
        let date = birthDate.formatted(.dateTime.month(.abbreviated).day().year())
        guard let age = BirthdayDate.age(birthday: birthday, year: year, at: now, calendar: calendar) else {
            return date
        }
        return "\(date) · \(age)"
    }
}

/// The user-defined rows (up to `CustomField.maxCount`): same layout as
/// `VaultRow`, but the label itself is editable, so each connection can
/// carry details Nook didn't predict ("Kids", "Allergies", "Favorite tea").
/// Naming a row reveals its value input and the next empty "Add a field"
/// row. Unlike the fixed rows, a long value wraps onto more lines — it's the
/// place for free-form detail ("Mia (Mar 12), Tom (Aug 3)") — but it never
/// holds line breaks: Return puts the keyboard away, as in every other row,
/// so the card can't grow tall with blank lines.
///
/// Clearing a row's label hides its value input but keeps the value while
/// editing goes on (retyping a label loses nothing). Once editing leaves
/// these rows, a row left without a label is removed and the rows below move
/// up (`CustomField.tidied`).
struct CustomFieldRows: View {
    enum Layout {
        /// Stacked with the Vault card's spacing.
        case card
        /// Separated by dividers like form rows (the whole block sits in one
        /// form row, keeping the row's default insets).
        case list
    }

    /// Exactly `CustomField.maxCount` slots (see `Connection.customFields`).
    @Binding var fields: [CustomField]
    var layout: Layout = .card

    private struct Slot: Hashable {
        let index: Int
        let isLabel: Bool
    }

    @FocusState private var focus: Slot?
    /// Set while editing; tidying only follows an edit, so merely viewing a
    /// profile never rewrites it.
    @State private var hasEdited = false
    /// Bumped when a line break is taken out of a value, rebuilding the value
    /// fields: a text view that briefly grew a line keeps its scroll offset
    /// (seen in form rows) and shows the text cut off at the top.
    @State private var valueFieldGeneration = 0

    /// The first row always shows; each later one once the row above is
    /// named, or while it still holds something.
    private var visibleIndices: [Int] {
        fields.indices.filter { index in
            index == 0 || fields[index - 1].isNamed || !fields[index].isBlank
        }
    }

    var body: some View {
        // A container, not a bare ForEach: modifiers on a ForEach would
        // attach to every row, and a hiding row would run onDisappear.
        VStack(alignment: .leading, spacing: layout == .card ? 12 : 0) {
            ForEach(visibleIndices, id: \.self) { index in
                if layout == .list && index > 0 {
                    // The gap a form row's own insets would leave.
                    Divider().padding(.vertical, 11)
                }
                row(at: index)
            }
        }
        // A line break ends the field instead of entering it (`LineBreaks`;
        // not `returnEndsEditing`, as these fields share one focus state).
        .onChange(of: fields) { old, new in
            for index in new.indices where new[index].value != old[index].value {
                guard let cleaned = LineBreaks.removed(
                    from: new[index].value ?? "", before: old[index].value ?? ""
                ) else { continue }
                fields[index].value = cleaned.text.isEmpty ? nil : cleaned.text
                focus = nil
                valueFieldGeneration += 1
            }
        }
        .onChange(of: focus) { _, newFocus in
            if newFocus != nil {
                hasEdited = true
            } else {
                tidy()
            }
        }
        // Leaving the screen mid-edit doesn't always report the focus loss.
        .onDisappear(perform: tidy)
    }

    private func row(at index: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            TextField(
                "Add a field",
                text: Binding(
                    get: { fields[index].label ?? "" },
                    set: { fields[index].label = $0.isEmpty ? nil : $0 }
                )
            )
            .foregroundStyle(Color.nookMuted)
            .focused($focus, equals: Slot(index: index, isLabel: true))
            .submitLabel(.next)
            .onSubmit {
                if fields[index].isNamed { focus = Slot(index: index, isLabel: false) }
            }

            Spacer(minLength: 16)

            if fields[index].isNamed {
                TextField(
                    "Add detail",
                    text: Binding(
                        get: { fields[index].value ?? "" },
                        set: { fields[index].value = $0.isEmpty ? nil : $0 }
                    ),
                    axis: .vertical
                )
                .multilineTextAlignment(.trailing)
                // Its full wrapped height: squeezed to the label's line (as
                // in a form row), the text view scrolls and cuts text off.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .focused($focus, equals: Slot(index: index, isLabel: false))
                .submitLabel(.done)
                .id(valueFieldGeneration)
            }
        }
    }

    private func tidy() {
        guard hasEdited else { return }
        hasEdited = false
        let tidied = CustomField.tidied(fields)
        if tidied != fields { fields = tidied }
    }
}

extension View {
    /// The Vault's card: padded, white like the timeline's cards, Nook's
    /// corner radius.
    func vaultCard() -> some View {
        padding(20)
            .background(
                RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                    .fill(Color.white.opacity(0.9))
            )
    }
}
