import EventKit
import ShieldKit
import SwiftUI

/// Morning brief (v0.96.0): GUS's first on-phone
/// automation, deliberately low-security and inside
/// Apple's doors. One tap reads today's calendar
/// events and due reminders (EventKit, read-only,
/// permission asked in context), composes a spoken +
/// written brief on-device, and proposes ONE follow-up
/// reminder that is created only after the operator's
/// confirm tap. No messages or mail are sent, nothing
/// runs in the background, nothing leaves the phone.
/// Every run leaves a Shield-style receipt: what was
/// read, what was created, and that no model was
/// needed (the brief is composed from the operator's
/// own calendar, not generated).
struct MorningBriefReceipt: Codable {
    let at: Date
    let eventsRead: Int
    let remindersRead: Int
    let createdReminder: String?
    let shieldVerdict: String
    let model: String
}

@MainActor
final class MorningBriefModel: ObservableObject {
    @Published var brief: String?
    @Published var note: String?
    @Published var denied = false
    @Published var working = false
    @Published var proposedReminder: String?
    @Published var receipt: MorningBriefReceipt?
    private let store = EKEventStore()
    private var speaker: SpeechEngine?

    func run(speak: Bool = true) {
        guard !working else { return }
        working = true
        note = nil
        Task {
            let eventsOK = await requestEvents()
            let remindersOK = await requestReminders()
            guard eventsOK || remindersOK else {
                denied = true
                working = false
                note = "Calendar and Reminders access were not granted, so there is nothing to brief from. Allow them in iPhone Settings → GUS, then tap again. Nothing was read or created."
                return
            }
            denied = false
            let events = eventsOK ? todaysEvents() : []
            let reminders = remindersOK ? await dueReminders() : []
            let text = Self.compose(events: events, reminders: reminders)
            brief = text
            proposedReminder = Self.proposal(events: events, reminders: reminders)
            let scan = ShieldScanner.scan(text, posture: .standard)
            receipt = MorningBriefReceipt(
                at: Date(), eventsRead: events.count,
                remindersRead: reminders.count,
                createdReminder: nil,
                shieldVerdict: scan.verdict.rawValue,
                model: "none — composed on-device from your calendar")
            persistReceipt()
            working = false
            if speak { speakBrief(text) }
        }
    }

    /// The one write this automation can make, and only
    /// from the operator's confirm tap.
    func confirmReminder() {
        guard let title = proposedReminder else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = store.defaultCalendarForNewReminders()
        let tomorrow9 = Calendar.current.date(
            byAdding: .day, value: 1,
            to: Calendar.current.startOfDay(for: Date()))
            .map { Calendar.current.date(byAdding: .hour, value: 9, to: $0) } ?? nil
        if let tomorrow9 {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: tomorrow9)
        }
        do {
            try store.save(reminder, commit: true)
            proposedReminder = nil
            note = "Reminder created: “\(title)” for tomorrow at 9 AM. That's the only change this automation made."
            if let old = receipt {
                receipt = MorningBriefReceipt(
                    at: old.at, eventsRead: old.eventsRead,
                    remindersRead: old.remindersRead,
                    createdReminder: title,
                    shieldVerdict: old.shieldVerdict, model: old.model)
                persistReceipt()
            }
        } catch {
            note = "The reminder couldn't be created: \(error.localizedDescription). Nothing else changed."
        }
    }

    func declineReminder() {
        proposedReminder = nil
        note = "No reminder created. The brief changed nothing."
    }

    private func persistReceipt() {
        guard let receipt,
              let data = try? JSONEncoder().encode(receipt) else { return }
        UserDefaults.standard.set(data, forKey: "gus.automation.morningBriefReceipt")
    }

    private func speakBrief(_ text: String) {
        guard KokoroRuntime.shared.isReady else { return }
        if speaker == nil { speaker = SpeechEngineResolver.resolve() }
        speaker?.speak(text) {}
    }

    private func requestEvents() async -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                store.requestFullAccessToEvents { granted, _ in
                    cont.resume(returning: granted)
                }
            }
        default: return false
        }
    }

    private func requestReminders() async -> Bool {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                store.requestFullAccessToReminders { granted, _ in
                    cont.resume(returning: granted)
                }
            }
        default: return false
        }
    }

    private func todaysEvents() -> [String] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 1, to: start)
        else { return [] }
        let predicate = store.predicateForEvents(
            withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(8)
            .map { event in
                let when = event.isAllDay
                    ? "all day"
                    : event.startDate.formatted(date: .omitted, time: .shortened)
                return "\(when) — \(event.title ?? "Untitled event")"
            }
    }

    private func dueReminders() async -> [String] {
        let cal = Calendar.current
        guard let end = cal.date(
            byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))
        else { return [] }
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: end, calendars: nil)
        let found: [EKReminder] = await withCheckedContinuation { cont in
            store.fetchReminders(matching: predicate) { reminders in
                cont.resume(returning: reminders ?? [])
            }
        }
        return found.prefix(8).map { $0.title ?? "Untitled reminder" }
    }

    static func compose(events: [String], reminders: [String]) -> String {
        var lines: [String] = []
        let day = Date().formatted(date: .complete, time: .omitted)
        lines.append("Morning brief for \(day).")
        if events.isEmpty {
            lines.append("No calendar events today.")
        } else {
            lines.append("Today: " + events.joined(separator: "; ") + ".")
        }
        if reminders.isEmpty {
            lines.append("No reminders due.")
        } else {
            lines.append("Due: " + reminders.joined(separator: "; ") + ".")
        }
        return lines.joined(separator: " ")
    }

    static func proposal(events: [String], reminders: [String]) -> String {
        if let first = reminders.first {
            return "Follow up: \(first)"
        }
        if let first = events.first {
            return "Prepare for \(first)"
        }
        return "Review tomorrow's calendar"
    }
}

/// The automation's room: one tap, the brief, the
/// confirm door, the receipt. Used from Self-Test &
/// Demos and staged by the Presenter full run.
struct MorningBriefView: View {
    @StateObject private var model = MorningBriefModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("One tap: GUS reads today's calendar and due reminders on this iPhone, speaks your brief, and proposes one follow-up reminder — created only if you confirm. Nothing is sent anywhere; nothing runs in the background.")
                .font(.callout)
                .foregroundColor(.secondary)
            Button {
                model.run()
            } label: {
                Label(model.working ? "Reading your day…" : "Run morning brief",
                      systemImage: "sunrise")
                    .font(.headline)
            }
            .disabled(model.working)
            if let brief = model.brief {
                Text(brief)
                    .font(.callout)
                    .textSelection(.enabled)
            }
            if let proposed = model.proposedReminder {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Create this reminder for tomorrow 9 AM?")
                        .fontWeight(.semibold)
                    Text("“\(proposed)”")
                    HStack(spacing: 16) {
                        Button("Create reminder") { model.confirmReminder() }
                            .buttonStyle(.borderedProminent)
                        Button("No thanks") { model.declineReminder() }
                    }
                }
            }
            if model.denied {
                Link("Open iPhone Settings for GUS",
                     destination: URL(string: UIApplication.openSettingsURLString)!)
            }
            if let note = model.note {
                Text(note).font(.caption).foregroundColor(.secondary)
            }
            if let receipt = model.receipt {
                receiptView(receipt)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func receiptView(_ receipt: MorningBriefReceipt) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Automation receipt", systemImage: "receipt")
                .font(.caption).fontWeight(.semibold)
            Text("Read \(receipt.eventsRead) events, \(receipt.remindersRead) reminders · created: \(receipt.createdReminder ?? "nothing") · Shield: \(receipt.shieldVerdict) · model: \(receipt.model)")
                .font(.caption.monospaced())
                .foregroundColor(.secondary)
                .textSelection(.enabled)
        }
    }
}
