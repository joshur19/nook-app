import SwiftUI

/// Nook's text fields end editing on Return (shown as Done, a checkmark on
/// iOS 26+) instead of breaking the line — short entries have no use for
/// one. A wrapping field (`axis: .vertical`) can't refuse the line break, so
/// it's taken back out after the fact.
enum LineBreaks {
    /// `text` without its line breaks, or `nil` when it has none. `old` is
    /// what the field held before the edit: if the only change is one typed
    /// break (Return, wherever the cursor was), `old` comes back exactly;
    /// anything else with breaks was pasted, and they become spaces.
    static func removed(from text: String, before old: String) -> (text: String, wasReturnKey: Bool)? {
        guard text.contains(where: \.isNewline) else { return nil }
        if text.filter({ !$0.isNewline }) == old {
            return (old, true)
        }
        return (text.split(whereSeparator: \.isNewline).joined(separator: " "), false)
    }
}

extension View {
    /// For a wrapping `TextField` bound to `text`: Done key, and a typed line
    /// break ends editing instead of entering the text.
    func returnEndsEditing(_ text: Binding<String>) -> some View {
        modifier(ReturnEndsEditing(text: text))
    }
}

private struct ReturnEndsEditing: ViewModifier {
    @Binding var text: String
    @FocusState private var isFocused: Bool
    /// Bumped to rebuild the field after a break is taken out: a text view
    /// that briefly grew a line keeps its scroll offset and cuts text off.
    @State private var generation = 0

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .submitLabel(.done)
            .id(generation)
            .onChange(of: text) { old, new in
                guard let cleaned = LineBreaks.removed(from: new, before: old) else { return }
                text = cleaned.text
                isFocused = false
                generation += 1
            }
    }
}
