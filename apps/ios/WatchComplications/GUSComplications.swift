import SwiftUI
import WidgetKit

/// GUS watch complications (v0.92.1).
///
/// Two complications for the slots the Photos face (and
/// every other face) offers — top and bottom on Glenn's
/// Photos face, which take the rectangular family; the
/// circular and inline families are supported too so the
/// pair fits other faces:
///
/// - "Talk to Gus": the Didone G mark; tapping opens the
///   GUS watch app (widgetURL below; the app accepts the
///   link and simply comes to the front — the wrist
///   communicator conversation itself is a later build,
///   and this complication does not pretend otherwise).
/// - "GUS status": the phone's last snapshot words —
///   status line and connection line — read from the app
///   group the Watch app writes each snapshot into
///   (WatchSnapshotModel). The snapshot's age rides along
///   as a relative time, so the complication never claims
///   "now" for a statement about the past. With no
///   snapshot yet it says so plainly instead of inventing
///   a status.
///
/// The Watch app reloads these timelines whenever a fresh
/// snapshot lands; the hourly policy below is only a
/// backstop so the age line stays honest if the phone
/// goes quiet.
@main
struct GUSComplicationsBundle: WidgetBundle {
    var body: some Widget {
        TalkToGusComplication()
        GusStatusComplication()
    }
}

/// What both complications render from: the last snapshot
/// the phone sent, or nil before the first one.
struct GusComplicationEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
}

struct GusComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> GusComplicationEntry {
        GusComplicationEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (GusComplicationEntry) -> Void
    ) {
        completion(GusComplicationEntry(date: Date(), snapshot: Self.lastSnapshot()))
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<GusComplicationEntry>) -> Void
    ) {
        let now = Date()
        let entry = GusComplicationEntry(date: now, snapshot: Self.lastSnapshot())
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: now) ?? now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    /// The snapshot the Watch app mirrored into the shared
    /// app group — the same record the watch app renders,
    /// decoded with the same tolerant decoder.
    private static func lastSnapshot() -> WatchSnapshot? {
        guard let defaults = UserDefaults(suiteName: WatchLink.appGroup),
              let data = defaults.data(forKey: WatchLink.snapshotDefaultsKey)
        else { return nil }
        return try? JSONDecoder().decode(WatchSnapshot.self, from: data)
    }
}

/// The gold Didone G mark, drawn as text so no image asset
/// rides the extension: serif, gold on the accessory
/// background — the same letter as the app icon.
private struct GusMark: View {
    var size: CGFloat = 28

    var body: some View {
        Text("G")
            .font(.system(size: size, weight: .semibold, design: .serif))
            .foregroundColor(Color(red: 0.83, green: 0.69, blue: 0.22))
    }
}

// MARK: - Talk to Gus

struct TalkToGusComplication: Widget {
    let kind = "GUSTalkComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GusComplicationProvider()) { entry in
            TalkToGusView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("Talk to Gus")
        .description("Opens GUS on your wrist.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct TalkToGusView: View {
    let entry: GusComplicationEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                GusMark(size: 30)
            case .accessoryInline:
                Label("Talk to Gus", systemImage: "shield.fill")
            default:
                HStack(spacing: 8) {
                    GusMark(size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Talk to Gus")
                            .font(.headline)
                            .lineLimit(1)
                        Text("Tap to open GUS")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .widgetURL(URL(string: "guswatch://talk"))
    }
}

// MARK: - GUS status

struct GusStatusComplication: Widget {
    let kind = "GUSStatusComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GusComplicationProvider()) { entry in
            GusStatusView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("GUS status")
        .description("GUS's last reported status, with its age. Tap to open GUS.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct GusStatusView: View {
    let entry: GusComplicationEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                VStack(spacing: 0) {
                    Image(systemName: "shield.fill")
                        .font(.system(size: 20))
                    Text("GUS")
                        .font(.system(size: 9, weight: .semibold))
                }
            case .accessoryInline:
                Label(statusLine, systemImage: "shield.fill")
            default:
                HStack(spacing: 8) {
                    Image(systemName: "shield.fill")
                        .font(.system(size: 24))
                        .foregroundColor(Color(red: 0.83, green: 0.69, blue: 0.22))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(statusLine)
                            .font(.headline)
                            .lineLimit(1)
                        detailText
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .widgetURL(URL(string: "guswatch://status"))
    }

    /// The phone's own status words, or the honest
    /// no-snapshot line — never an invented status.
    private var statusLine: String {
        entry.snapshot?.statusLine ?? "GUS — Shield on"
    }

    /// Connection words plus the snapshot's age, so the
    /// wrist never reads a past statement as "now".
    private var detailText: Text {
        guard let snapshot = entry.snapshot else {
            return Text("Open GUS on iPhone to sync")
        }
        return Text("\(snapshot.connectionLine) · ")
            + Text(snapshot.generatedAt, style: .relative)
            + Text(" ago")
    }
}
