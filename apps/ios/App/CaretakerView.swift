import SwiftUI

/// Caretaker iPad mode (v0.100.27, Glenn 2026-12-29):
/// an elderly companion on a dedicated iPad (iPhone works
/// too), separate from the patient's own phone. One locked
/// persona, huge type, few choices. Toggle-gated from
/// Settings → Caretaker (searchable, permanent home) and
/// reversible from inside the mode itself — never stranded.
///
/// Honest Apple limits, in the UI words too: GUS cannot
/// turn on Guided Access / Single App Mode itself (Settings
/// gives the steps), cannot auto-answer calls, and never
/// auto-records — recording or notes need an explicit
/// consent tap. Family contact opens FaceTime / phone /
/// Messages links; the person taps to connect.
///
/// Check-ins save on this device. When a family board row
/// is configured and the board is connected, the summary
/// posts to that row (Portal /post_update, the same write
/// shape the Mac board tools use) so family can see it.
/// No doctor portal, no health-record claims, no diagnosis
/// or treatment advice — reminders, check-ins, and family
/// visibility only. Help means family + 911 guidance; GUS
/// is never an emergency service.

enum CaretakerSettings {
    static let enabledKey = "gus.caretaker.enabled"
    static let familyNameKey = "gus.caretaker.familyName"
    static let familyContactKey = "gus.caretaker.familyContact"
    static let boardRowKey = "gus.caretaker.boardRowID"
    static let readAloudKey = "gus.caretaker.readAloudConsent"
    static let checkInsKey = "gus.caretaker.checkIns"

    static let privacyLine =
        "Check-ins are shared only with the family board you set up. " +
        "Nothing is sold. You can delete check-ins any time in Settings → Caretaker. " +
        "Recording or notes happen only when you tap to allow them — never automatically."

    static let questions: [(id: String, text: String, options: [String])] = [
        ("meds", "Did you take your medicines?", ["Yes", "Not yet", "No"]),
        ("ate", "Did you eat today?", ["Yes", "Not yet", "No"]),
        ("bathroom", "Did you go to the bathroom?", ["Yes", "No"]),
        ("shower", "Did you shower or wash up?", ["Yes", "Not yet", "No"]),
        ("bandage", "Did you change your bandage, if you have one?", ["Yes", "No bandage", "No"]),
        ("feeling", "How are you feeling?", ["Good", "Okay", "Not great"]),
        ("contact", "Would you like family to say hi today?", ["Yes please", "No thank you"]),
    ]
}

struct CaretakerCheckIn: Codable, Identifiable {
    var id: String
    var at: String
    var answers: [String: String]
    var wouldLikeContact: Bool
    var summary: String
    var boardPosted: Bool
}

enum CaretakerStore {
    static func load() -> [CaretakerCheckIn] {
        guard let data = UserDefaults.standard.data(forKey: CaretakerSettings.checkInsKey),
              let decoded = try? JSONDecoder().decode([CaretakerCheckIn].self, from: data)
        else { return [] }
        return decoded
    }

    static func save(_ checkIn: CaretakerCheckIn) {
        var all = load()
        all.append(checkIn)
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: CaretakerSettings.checkInsKey)
        }
    }

    static func deleteAll() {
        UserDefaults.standard.removeObject(forKey: CaretakerSettings.checkInsKey)
    }

    static func summary(answers: [String: String], wouldLikeContact: Bool) -> String {
        let parts = CaretakerSettings.questions.compactMap { q -> String? in
            guard let a = answers[q.id] else { return nil }
            return "\(q.text) \(a)."
        }
        var text = "Caretaker check-in: " + parts.joined(separator: " ")
        if wouldLikeContact {
            text += " Would like family contact today."
        }
        return text
    }
}

struct CaretakerView: View {
    @AppStorage(CaretakerSettings.enabledKey) private var enabled = false
    @AppStorage(CaretakerSettings.familyNameKey) private var familyName = ""
    @AppStorage(CaretakerSettings.familyContactKey) private var familyContact = ""
    @AppStorage(CaretakerSettings.boardRowKey) private var boardRowID = 0
    @State private var step = -1 // -1 home, 0..<questions, last = done
    @State private var answers: [String: String] = [:]
    @State private var statusLine = ""
    @State private var showCall = false
    @State private var showHelp = false
    @State private var confirmExit = false

    private var familyLabel: String {
        familyName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "family" : familyName
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                PersonaAvatarView(face: .girl, side: 180)
                Text("Hello, I'm your Caretaker.")
                    .font(.system(size: 40, weight: .bold))
                    .multilineTextAlignment(.center)
                if step < 0 {
                    homeButtons
                } else if step < CaretakerSettings.questions.count {
                    checkInStep
                } else {
                    doneStep
                }
                if !statusLine.isEmpty {
                    Text(statusLine)
                        .font(.system(size: 24))
                        .multilineTextAlignment(.center)
                }
                Text(CaretakerSettings.privacyLine)
                    .font(.system(size: 18))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button("Family setup / Exit Caretaker Mode") {
                    confirmExit = true
                }
                .font(.system(size: 20))
            }
            .padding(32)
            .frame(maxWidth: 900)
        }
        .onAppear {
            // Locked persona: entering the mode picks the
            // Caretaker starter; no persona/model pickers
            // are shown inside the mode.
            if let starter = LocalBrain.starter(id: "caretaker") {
                LocalBrain.customPrompt = starter.effectivePrompt
            }
        }
        .fullScreenCover(isPresented: $showCall) {
            CallView(autoStart: true)
        }
        .confirmationDialog(
            "Exit Caretaker Mode? Settings → Caretaker can turn it back on.",
            isPresented: $confirmExit, titleVisibility: .visible
        ) {
            Button("Exit Caretaker Mode", role: .destructive) { enabled = false }
            Button("Stay", role: .cancel) {}
        }
        .alert("I need help", isPresented: $showHelp) {
            Button("Call \(familyLabel)") { openFamilyCall() }
            Button("Call 911", role: .destructive) { openURL("tel:911") }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("GUS is not an emergency service. If this is an emergency, call 911. Otherwise, call \(familyLabel) — you tap to connect; nothing is recorded automatically.")
        }
    }

    @ViewBuilder
    private var homeButtons: some View {
        bigButton("I'm OK", symbol: "checkmark.circle.fill") {
            Task { await record(answers: ["feeling": "Good"], contact: false,
                                 label: "I'm OK") }
        }
        bigButton("Daily check-in", symbol: "list.bullet.clipboard") {
            answers = [:]
            step = 0
        }
        bigButton("Talk with Caretaker", symbol: "waveform.circle.fill") {
            showCall = true
        }
        bigButton("Call \(familyLabel)", symbol: "video.fill") {
            openFamilyCall()
        }
        bigButton("Text \(familyLabel)", symbol: "message.fill") {
            openFamilyText()
        }
        bigButton("I need help", symbol: "exclamationmark.circle.fill") {
            showHelp = true
        }
    }

    @ViewBuilder
    private var checkInStep: some View {
        let question = CaretakerSettings.questions[step]
        Text(question.text)
            .font(.system(size: 36, weight: .semibold))
            .multilineTextAlignment(.center)
        ForEach(question.options, id: \.self) { option in
            bigButton(option, symbol: "hand.tap.fill") {
                answers[question.id] = option
                if step + 1 < CaretakerSettings.questions.count {
                    step += 1
                } else {
                    let contact = answers["contact"] == "Yes please"
                    step = CaretakerSettings.questions.count
                    Task { await record(answers: answers, contact: contact,
                                         label: "Check-in") }
                }
            }
        }
        Button("Stop check-in") { step = -1 }
            .font(.system(size: 22))
    }

    @ViewBuilder
    private var doneStep: some View {
        Text("Thank you. Your family can see this check-in on the board you set up.")
            .font(.system(size: 30))
            .multilineTextAlignment(.center)
        bigButton("Back", symbol: "house.fill") { step = -1 }
    }

    private func bigButton(_ title: String, symbol: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 32, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 84)
        }
        .buttonStyle(.borderedProminent)
    }

    private func record(answers: [String: String], contact: Bool,
                        label: String) async {
        let summary = CaretakerStore.summary(
            answers: answers, wouldLikeContact: contact)
        var checkIn = CaretakerCheckIn(
            id: UUID().uuidString,
            at: ISO8601DateFormatter().string(from: Date()),
            answers: answers,
            wouldLikeContact: contact,
            summary: summary,
            boardPosted: false)
        if boardRowID > 0, BoardSettings.isConnected {
            do {
                _ = try await BoardClient().write(
                    "/post_update",
                    body: ["id": boardRowID, "text": summary])
                checkIn.boardPosted = true
                statusLine = "\(label) saved and posted to the family board."
            } catch {
                statusLine = "\(label) saved on this iPad. The family board did not answer, so it was not posted yet."
            }
        } else {
            statusLine = "\(label) saved on this iPad. No family board row is set up yet, so nothing was posted."
        }
        CaretakerStore.save(checkIn)
    }

    private func openFamilyCall() {
        let contact = familyContact.trimmingCharacters(in: .whitespaces)
        guard !contact.isEmpty else {
            statusLine = "No family contact is set up yet. Family can add one in Settings → Caretaker."
            return
        }
        // FaceTime for an email/Apple ID, phone for a number.
        // The person taps to connect — no auto-answer.
        if contact.contains("@") {
            openURL("facetime://\(contact)")
        } else {
            openURL("tel:\(contact.filter { $0.isNumber || $0 == "+" })")
        }
    }

    private func openFamilyText() {
        let contact = familyContact.trimmingCharacters(in: .whitespaces)
        guard !contact.isEmpty, !contact.contains("@") else {
            statusLine = "Texting needs a family phone number in Settings → Caretaker."
            return
        }
        let body = "Hi, this is me on my Caretaker iPad. Could you say hi today?"
        let encoded = body.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? body
        openURL("sms:\(contact.filter { $0.isNumber || $0 == "+" })&body=\(encoded)")
    }

    private func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url) { _ in }
    }
}

/// Settings → Caretaker: the mode's permanent, searchable
/// home. The toggle here is the way in and the way back
/// out; the mode also carries its own exit button.
struct CaretakerSettingsSection: View {
    @AppStorage(CaretakerSettings.enabledKey) private var enabled = false
    @AppStorage(CaretakerSettings.familyNameKey) private var familyName = ""
    @AppStorage(CaretakerSettings.familyContactKey) private var familyContact = ""
    @AppStorage(CaretakerSettings.boardRowKey) private var boardRowID = 0
    @AppStorage(CaretakerSettings.readAloudKey) private var readAloud = false
    @State private var deleted = false

    var body: some View {
        Section {
            Toggle("Caretaker Mode (elderly companion iPad)", isOn: $enabled)
            Text("When on, GUS opens into the Caretaker surface: one locked persona, huge type, few choices — I'm OK, Daily check-in, Talk, Call family, I need help. No persona or model pickers inside the mode. Turn it off here, or with the exit button in the mode itself.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Family name (for example, Daughter)", text: $familyName)
            TextField("Family phone or FaceTime email", text: $familyContact)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Text("Call family opens FaceTime or the phone; Text opens Messages. The person taps to connect — GUS never auto-answers and never auto-records.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Family board row number (0 = none)", text: Binding(
                get: { boardRowID == 0 ? "" : String(boardRowID) },
                set: { boardRowID = Int($0.filter { $0.isNumber }) ?? 0 }))
                .keyboardType(.numberPad)
            Text("With a board row set and the Endeavor board connected, each check-in posts its summary to that row for family to see, including a would-like-contact-today flag. Without it, check-ins stay on this device and the mode says so.")
                .font(.caption).foregroundColor(.secondary)
            Toggle("Allow reading family texts aloud", isOn: $readAloud)
            Text("Consent switch only in this build: GUS has no path that reads incoming family texts yet, so nothing is read aloud until that ships — this records the family's choice ahead of it.")
                .font(.caption).foregroundColor(.secondary)
        } header: {
            Text("Caretaker Mode")
        }
        Section {
            Text("To lock the iPad to GUS: open iPad Settings → Accessibility → Guided Access, turn it on, set a passcode, then in GUS triple-click the side button and tap Start. Supervised iPads can use Single App Mode instead. GUS cannot turn Guided Access on itself — Apple keeps that switch with the family.")
                .font(.caption).foregroundColor(.secondary)
            Text(CaretakerSettings.privacyLine)
                .font(.caption).foregroundColor(.secondary)
            Text("Caretaker gives reminders and check-ins, never diagnosis or treatment advice, and is not an emergency service — emergencies are 911. A lawyer should check health-data handling before any real deployment.")
                .font(.caption).foregroundColor(.secondary)
            Button("Delete check-ins on this device", role: .destructive) {
                CaretakerStore.deleteAll()
                deleted = true
            }
            if deleted {
                Text("Check-ins deleted from this device.")
                    .font(.caption).foregroundColor(.secondary)
            }
        } header: {
            Text("Guided Access, privacy, consent")
        }
    }
}
