import SwiftUI
import WidgetKit

/// A launcher and nothing more: one tap into the moment composer (or New
/// Connection), for when Nook lives in a folder. It reads no data — no App
/// Group, no shared store — so no names ever show on the Home Screen or the
/// Lock Screen. Taps reach the app as `nook://` URLs (`DeepLink`, compiled
/// into both targets).
struct QuickCaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickCapture", provider: QuickCaptureProvider()) { _ in
            QuickCaptureView()
        }
        .configurationDisplayName("Quick Capture")
        .description("Log a moment in one tap. No names on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

/// Static content: a single entry that never needs refreshing.
private struct QuickCaptureProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date: Date
    }

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

private struct QuickCaptureView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                // Lock Screen: one tap (and an unlock) from the composer.
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "plus.bubble.fill")
                        .font(.title2)
                }
                .widgetURL(DeepLink.newMoment)
                .accessibilityLabel("New Moment")
            case .systemMedium:
                HStack(spacing: 10) {
                    Link(destination: DeepLink.newMoment) {
                        CaptureTile(title: "New Moment", systemImage: "plus.bubble.fill", isPrimary: true)
                    }
                    Link(destination: DeepLink.newConnection) {
                        CaptureTile(title: "New Connection", systemImage: "person.badge.plus", isPrimary: false)
                    }
                }
            default:
                CaptureTile(title: "New Moment", systemImage: "plus.bubble.fill", isPrimary: true)
                    .widgetURL(DeepLink.newMoment)
            }
        }
        .containerBackground(for: .widget) { Color.white }
    }
}

/// One tap target: an icon badge over a serif title, on a cream tile whose
/// corners run concentric with the widget's. Cream on white, green accents —
/// the tile is the app's surface, so each action reads as a piece of Nook.
private struct CaptureTile: View {
    let title: String
    let systemImage: String
    /// A filled green badge, like the app's + button; the secondary action
    /// gets a soft green-tinted one.
    let isPrimary: Bool

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        VStack(alignment: .leading) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isPrimary ? Color.nookCream : Color.nookForestGreen)
                .frame(width: 44, height: 44)
                .background(badgeFill, in: SwiftUI.Circle())
                .widgetAccentable()
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text(title)
                .font(.nookHeadline())
                .foregroundStyle(Color.nookForestGreen)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(tileFill, in: ContainerRelativeShape())
    }

    // Tinted and clear Home Screens drop hue but keep opacity: opaque fills
    // would swallow the symbols and labels on top of them there.

    private var tileFill: Color {
        renderingMode == .fullColor ? .nookCream : .white.opacity(0.15)
    }

    private var badgeFill: Color {
        guard renderingMode == .fullColor else { return .white.opacity(0.2) }
        return isPrimary ? .nookForestGreen : .nookForestGreen.opacity(0.12)
    }
}

#Preview(as: .systemSmall) {
    QuickCaptureWidget()
} timeline: {
    QuickCaptureProvider.Entry(date: .now)
}

#Preview(as: .systemMedium) {
    QuickCaptureWidget()
} timeline: {
    QuickCaptureProvider.Entry(date: .now)
}

#Preview(as: .accessoryCircular) {
    QuickCaptureWidget()
} timeline: {
    QuickCaptureProvider.Entry(date: .now)
}
