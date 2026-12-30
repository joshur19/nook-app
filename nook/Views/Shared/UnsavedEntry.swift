import SwiftUI

extension View {
    /// Protects a sheet that holds something typed but not saved: swiping it
    /// away does nothing (Cancel asks first, see `CancelEntryButton`), and
    /// routes from outside wait instead of replacing it.
    func guardsUnsavedEntry(_ hasChanges: Bool) -> some View {
        modifier(UnsavedEntryGuard(hasChanges: hasChanges))
    }

    /// Shown when saving failed; the sheet stays open with everything in it.
    func saveFailedAlert(isPresented: Binding<Bool>) -> some View {
        alert("Couldn’t save", isPresented: isPresented) {
            Button("OK") {}
        } message: {
            Text("Nothing is lost, it’s all still here. Make sure your iPhone has free storage, then try again.")
        }
    }
}

private struct UnsavedEntryGuard: ViewModifier {
    let hasChanges: Bool
    /// Optional so previews work without one.
    @Environment(AppRouter.self) private var router: AppRouter?

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges)
            .onChange(of: hasChanges, initial: true) { router?.hasUnsavedEntry = hasChanges }
            .onDisappear { router?.hasUnsavedEntry = false }
    }
}

/// A sheet's Cancel button, asking before it throws anything away.
struct CancelEntryButton: View {
    let hasChanges: Bool
    let onCancel: () -> Void

    @State private var isConfirming = false

    var body: some View {
        Button("Cancel") {
            if hasChanges { isConfirming = true } else { onCancel() }
        }
        .confirmationDialog("Discard what you wrote?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: onCancel)
            Button("Keep Writing", role: .cancel) {}
        }
    }
}
