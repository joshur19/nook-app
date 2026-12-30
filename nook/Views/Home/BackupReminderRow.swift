import SwiftUI

/// Home's gentle "your backup is getting old" line (see
/// `BackupStatus.isReminderDue`). Never a notification, so it doesn't compete
/// with nudges about people, and no card either, so it doesn't outshout them
/// on Home. Dismissing it snoozes it.
struct BackupReminderRow: View {
    let lastExportAt: Date?
    let onBackUp: () -> Void
    let onDismiss: () -> Void

    private var message: String {
        guard let lastExportAt else { return "Your journal isn’t backed up yet" }
        return "Last backup was \(lastExportAt.formatted(.relative(presentation: .named)))"
    }

    var body: some View {
        // One line; stacked once large text no longer fits it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                label
                Spacer(minLength: 8)
                buttons
            }
            VStack(alignment: .leading, spacing: 0) {
                label.fixedSize(horizontal: false, vertical: true)
                buttons
            }
        }
        // Borderless, so each button takes its own taps — a List row
        // otherwise fires every button in it on any tap.
        .buttonStyle(.borderless)
    }

    private var label: some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(Color.nookMuted)
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            Button(action: onBackUp) {
                Text("Back Up")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.nookForestGreen)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.nookMuted)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Not now")
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        BackupReminderRow(lastExportAt: nil, onBackUp: {}, onDismiss: {})
        BackupReminderRow(
            lastExportAt: .now.addingTimeInterval(-60 * 60 * 24 * 45),
            onBackUp: {},
            onDismiss: {}
        )
    }
    .padding()
    .background(Color.nookCream)
}
