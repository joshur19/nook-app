import SwiftUI

/// Home's gentle "your backup is getting old" card (see
/// `BackupStatus.isReminderDue`). A card rather than a notification, so it
/// never competes with nudges about people; dismissing it snoozes it.
struct BackupReminderCard: View {
    let lastExportAt: Date?
    let onBackUp: () -> Void
    let onDismiss: () -> Void

    private var message: String {
        guard let lastExportAt else {
            return "Your journal lives only on this iPhone. Save a copy somewhere else, like iCloud Drive."
        }
        let age = lastExportAt.formatted(.relative(presentation: .named))
        return "Your last backup was \(age). Save a fresh copy somewhere off this iPhone, like iCloud Drive."
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "externaldrive.badge.icloud")
                .font(.title3)
                .foregroundStyle(Color.nookForestGreen)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.nookForestGreen.opacity(0.12))
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Back up your journal")
                    .font(.nookHeadline())
                    .foregroundStyle(Color.nookForestGreen)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onBackUp) {
                    Text("Back Up Now")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.nookCream)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.nookForestGreen))
                }
                .padding(.top, 6)
            }

            Spacer(minLength: 0)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    // A plain gray, not the button tint: secondary to "Back Up Now".
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Not now")
        }
        // Borderless, so each button takes its own taps — a List row
        // otherwise fires every button in it on any tap.
        .buttonStyle(.borderless)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: NookTheme.cardCornerRadius)
                .fill(Color.white.opacity(0.9))
        )
    }
}

#Preview {
    VStack(spacing: 16) {
        BackupReminderCard(lastExportAt: nil, onBackUp: {}, onDismiss: {})
        BackupReminderCard(
            lastExportAt: .now.addingTimeInterval(-60 * 60 * 24 * 45),
            onBackUp: {},
            onDismiss: {}
        )
    }
    .padding()
    .background(Color.nookCream)
}
