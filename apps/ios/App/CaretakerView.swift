import SwiftUI
import CryptoKit
import WebKit

/// Caretaker iPad mode (v0.100.27, basics v0.100.30,
/// full-avatar lock v0.100.30, Glenn 2026-12-29):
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
/// Check-ins save on this device first. When this device
/// is signed in with Google (Cloud account), the check-in
/// also posts to the family cloud (identity service
/// POST /api/checkins, synthetic only) so the daughter's
/// family account can see it under Settings → Cloud
/// account → Family check-ins. When a family board row
/// is configured and the board is connected, the summary
/// also posts to that row (Portal /post_update, the same
/// write shape the Mac board tools use). The end card
/// combines all three honestly — saved here, family
/// cloud posted or saved-only, board row posted or not —
/// and a network failure never blocks the check-in.
/// No doctor portal, no health-record claims, no diagnosis
/// or treatment advice — reminders, check-ins, and family
/// visibility only. Help means family + 911 guidance; GUS
/// is never an emergency service.

enum CaretakerSettings {
    static let enabledKey = "gus.caretaker.enabled"
    static let familyNameKey = "gus.caretaker.familyName"
    static let familyContactKey = "gus.caretaker.familyContact" // legacy single field, migrated
    static let familyPhoneKey = "gus.caretaker.familyPhone"
    static let familyFaceTimeKey = "gus.caretaker.familyFaceTime"
    static let nurseNameKey = "gus.caretaker.nurseName"
    static let nursePhoneKey = "gus.caretaker.nursePhone"
    static let nurseFaceTimeKey = "gus.caretaker.nurseFaceTime"
    static let pinHashKey = "gus.caretaker.pinHash"
    static let visionKey = CaretakerLock.visionKey
    static let priorPromptKey = "gus.caretaker.priorPrompt"

    /// v0.100.30 migration: the old single "phone or
    /// FaceTime email" field confused texting (Glenn field
    /// test). Split it: contains @ -> FaceTime field,
    /// otherwise -> phone field, then clear the legacy key.
    static func migrateLegacyContact() {
        let defaults = UserDefaults.standard
        let legacy = (defaults.string(forKey: familyContactKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard !legacy.isEmpty else { return }
        let phone = defaults.string(forKey: familyPhoneKey) ?? ""
        let facetime = defaults.string(forKey: familyFaceTimeKey) ?? ""
        if phone.isEmpty && facetime.isEmpty {
            if legacy.contains("@") {
                defaults.set(legacy, forKey: familyFaceTimeKey)
            } else {
                defaults.set(legacy, forKey: familyPhoneKey)
            }
        }
        defaults.removeObject(forKey: familyContactKey)
    }
    static let boardRowKey = "gus.caretaker.boardRowID"
    static let readAloudKey = "gus.caretaker.readAloudConsent"
    /// Admin: ask check-in questions during Talk
    /// too (v0.100.33). Default off — plain Talk
    /// is never interrupted; Daily check-in always
    /// carries its questions into the call.
    static let askInTalkKey = "gus.caretaker.askCheckInInTalk"
    /// Admin check-in style (v0.100.38, Glenn):
    /// "ask" (patient chooses Text or Voice each
    /// time, default), "text" (locked text-only),
    /// "voice" (locked voice call popups).
    static let checkInModeKey = "gus.caretaker.checkInMode"
    /// Read each check-in question aloud in the
    /// caretaker voice (v0.100.38). Default on in
    /// voice check-in; replay button always there.
    static let readQuestionsKey = "gus.caretaker.readQuestionsAloud"
    static var checkInMode: String {
        UserDefaults.standard.string(forKey: checkInModeKey) ?? "ask"
    }
    static var readQuestionsAloud: Bool {
        UserDefaults.standard.object(forKey: readQuestionsKey) as? Bool ?? true
    }
    static let checkInsKey = "gus.caretaker.checkIns"

    static let privacyLine =
        "Check-ins are shared only with the family cloud account and family board you set up. " +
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
    /// Entertainment (v0.100.30 add-on, Glenn): admin-
    /// configurable easy apps, in-app web panels only —
    /// Guided Access locks the iPad to GUS, so external
    /// apps cannot open; each panel is domain-allowlisted
    /// to its configured host with a big Back button.
    struct EntertainmentItem: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let defaultURL: String
        let defaultOn: Bool
        var enabledKey: String { "gus.caretaker.ent.\(id).enabled" }
        var urlKey: String { "gus.caretaker.ent.\(id).url" }
        var isEnabled: Bool {
            UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? defaultOn
        }
        var urlString: String {
            let saved = UserDefaults.standard.string(forKey: urlKey) ?? ""
            return saved.isEmpty ? defaultURL : saved
        }
    }
    /// Admin menu buttons (v0.100.30, Glenn): family
    /// can enable/disable each of the 8 home buttons
    /// in Settings (PIN-gated) — 8 may be too much.
    /// Exit is never in this list: always visible.
    struct MenuButton: Identifiable {
        let id: String
        let title: String
        var enabledKey: String { "gus.caretaker.button.\(id).enabled" }
        var isEnabled: Bool {
            UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
        }
    }
    static let menuButtons: [MenuButton] = [
        .init(id: "ok", title: "I'm OK"),
        .init(id: "checkin", title: "Daily check-in"),
        .init(id: "talk", title: "Talk with AI Caretaker"),
        .init(id: "nurse", title: "Call Nurse"),
        .init(id: "callFamily", title: "Call family"),
        .init(id: "textFamily", title: "Text family"),
        .init(id: "help", title: "I need help"),
        .init(id: "entertainment", title: "Entertainment"),
    ]
    static func buttonEnabled(_ id: String) -> Bool {
        menuButtons.first { $0.id == id }?.isEnabled ?? true
    }
    static let entertainment: [EntertainmentItem] = [
        .init(id: "facebook", title: "Facebook", symbol: "person.2.fill",
              defaultURL: "https://www.facebook.com", defaultOn: true),
        .init(id: "reels", title: "Reels", symbol: "play.rectangle.fill",
              defaultURL: "https://www.instagram.com/reels", defaultOn: true),
        .init(id: "instagram", title: "Instagram", symbol: "camera.fill",
              defaultURL: "https://www.instagram.com", defaultOn: true),
        .init(id: "streaming", title: "Streaming", symbol: "tv.fill",
              defaultURL: "", defaultOn: false),
        .init(id: "search", title: "Web search", symbol: "magnifyingglass",
              defaultURL: "https://duckduckgo.com", defaultOn: true),
        .init(id: "muse", title: "Muse", symbol: "sparkles",
              defaultURL: "https://muse.ai", defaultOn: true),
    ]
}

/// Optional family PIN (v0.100.30): gates family setup
/// changes and exiting Caretaker Mode. Stored only as a
/// salted SHA-256 hash — never plain, never logged.
/// Failsafe so nobody is stranded: press and hold the
/// exit button for 10 seconds, then confirm, clears the
/// PIN and exits; the reset is noted on the device.
enum CaretakerPIN {
    static var isSet: Bool {
        !(UserDefaults.standard.string(forKey: CaretakerSettings.pinHashKey) ?? "").isEmpty
    }
    static func hash(_ pin: String) -> String {
        let data = Data("gus.caretaker.pin.v1:\(pin)".utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func verify(_ pin: String) -> Bool {
        isSet && hash(pin) == UserDefaults.standard.string(forKey: CaretakerSettings.pinHashKey)
    }
    static func set(_ pin: String) {
        UserDefaults.standard.set(hash(pin), forKey: CaretakerSettings.pinHashKey)
    }
    static func clear() {
        UserDefaults.standard.removeObject(forKey: CaretakerSettings.pinHashKey)
    }
    static func isValidFormat(_ pin: String) -> Bool {
        (4...6).contains(pin.count) && pin.allSatisfy { $0.isNumber }
    }
}

struct CaretakerCheckIn: Codable, Identifiable {
    var id: String
    var at: String
    var answers: [String: String]
    var wouldLikeContact: Bool
    var summary: String
    var boardPosted: Bool
    /// Posted to the family cloud (v0.100.42). Optional
    /// with no default: check-ins saved by older builds
    /// decode as nil, and the memberwise init still
    /// takes it (a defaulted property would drop out).
    var cloudPosted: Bool?
}

/// Which follow-ups a finished check-in earns
/// (v0.100.38), shared by text and voice flows.
enum CaretakerFollowUps {
    static func kinds(answers: [String: String]) -> [String] {
        var kinds: [String] = []
        if answers["feeling"] == "Not great" { kinds.append("why") }
        if answers["contact"] == "Yes please" { kinds.append("family") }
        if answers["meds"] == "No" || answers["meds"] == "Not yet" {
            kinds.append("meds")
        }
        return kinds
    }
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
        // Replace by id: record() saves locally first,
        // then saves again once cloud/board answers land.
        if let index = all.firstIndex(where: { $0.id == checkIn.id }) {
            all[index] = checkIn
        } else {
            all.append(checkIn)
        }
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: CaretakerSettings.checkInsKey)
        }
    }

    static func deleteAll() {
        UserDefaults.standard.removeObject(forKey: CaretakerSettings.checkInsKey)
    }

    /// Save locally, post to the family cloud when
    /// signed in with Google, and board-post when a row
    /// is set up (v0.100.42; shared by home flow and
    /// in-call popup so both land identically). The
    /// local save happens FIRST and nothing here throws:
    /// a cloud or board failure only changes the plain
    /// words returned for the end card, never blocks or
    /// loses the check-in.
    static func record(
        answers: [String: String], contact: Bool, label: String,
        notes: [String] = []
    ) async -> String {
        let summary = summary(answers: answers, wouldLikeContact: contact,
                              notes: notes)
        var checkIn = CaretakerCheckIn(
            id: UUID().uuidString,
            at: ISO8601DateFormatter().string(from: Date()),
            answers: answers,
            wouldLikeContact: contact,
            summary: summary,
            boardPosted: false,
            cloudPosted: false)
        save(checkIn)
        var parts = ["\(label) saved on this iPad."]

        // Family cloud: only when a Google cloud identity
        // is signed in on this device. The check-in id
        // doubles as the idempotency key, so a retry can
        // never double-post Mom's check-in.
        switch await CloudIdentityStore.shared.postFamilyCheckIn(
            answers: answers, summary: summary,
            wouldLikeContact: contact,
            idempotencyKey: checkIn.id) {
        case .posted(let mirrorWords):
            checkIn.cloudPosted = true
            parts.append(
                "Posted to the family cloud, so family signed in with Google can see it.")
            if let mirrorWords { parts.append(mirrorWords) }
        case .signedOut:
            parts.append(
                "This iPad is not paired/signed in, so it was not posted to the family cloud — saved only here. Pair it under Settings, Cloud account, Patient iPad pairing.")
        case .failed:
            parts.append(
                "The family cloud did not answer, so family can't see it there yet — saved only here for now.")
        }

        let boardRowID = UserDefaults.standard.integer(
            forKey: CaretakerSettings.boardRowKey)
        if boardRowID > 0, BoardSettings.isConnected {
            do {
                _ = try await BoardClient().write(
                    "/post_update",
                    body: ["id": boardRowID, "text": summary])
                checkIn.boardPosted = true
                parts.append("Also posted to the family board row.")
            } catch {
                parts.append(
                    "The family board row did not answer, so it was not posted there yet.")
            }
        } else if boardRowID > 0 {
            parts.append(
                "The family board is not connected, so it was not posted to the board row yet.")
        } else {
            parts.append("No family board row is set up.")
        }
        save(checkIn)
        return parts.joined(separator: " ")
    }

    static func summary(answers: [String: String], wouldLikeContact: Bool,
                        notes: [String] = []) -> String {
        let parts = CaretakerSettings.questions.compactMap { q -> String? in
            guard let a = answers[q.id] else { return nil }
            return "\(q.text) \(a)."
        }
        var text = "Caretaker check-in: " + parts.joined(separator: " ")
        if wouldLikeContact {
            text += " Would like family contact today."
        }
        for note in notes where !note.isEmpty {
            text += " " + note
        }
        return text
    }
}

struct CaretakerView: View {
    @AppStorage(CaretakerSettings.enabledKey) private var enabled = false
    @AppStorage(CaretakerSettings.familyNameKey) private var familyName = ""
    @AppStorage(CaretakerSettings.familyPhoneKey) private var familyPhone = ""
    @AppStorage(CaretakerSettings.familyFaceTimeKey) private var familyFaceTime = ""
    @AppStorage(CaretakerSettings.nurseNameKey) private var nurseName = ""
    @AppStorage(CaretakerSettings.nursePhoneKey) private var nursePhone = ""
    @AppStorage(CaretakerSettings.nurseFaceTimeKey) private var nurseFaceTime = ""
    @AppStorage(CaretakerSettings.boardRowKey) private var boardRowID = 0
    @AppStorage(CaretakerSettings.visionKey) private var visionOn = true
    @State private var step = -1 // -1 home, 0..<questions, last = done
    @State private var answers: [String: String] = [:]
    @State private var statusLine = ""
    @State private var showCall = false
    @State private var callCheckIn = false
    @State private var showHelp = false
    @State private var confirmExit = false
    @State private var showPINEntry = false
    @State private var confirmFailsafe = false
    @State private var entertainmentItem: CaretakerSettings.EntertainmentItem?
    @State private var followUps: [String] = []
    @State private var followUpIndex = 0
    @State private var followUpNotes: [String] = []
    @State private var whyDraft = ""

    private var familyLabel: String {
        familyName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "family" : familyName
    }
    private var nurseLabel: String {
        nurseName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Nurse" : nurseName
    }

    // One full screen, no scrolling (Glenn 2026-12-29):
    // compact avatar + 2-column button grid sized from the
    // actual height so every control stays visible on the
    // smallest iPhone and on iPad.
    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let compact = geo.size.height < 760 || geo.size.width < 500
            let avatarH = portrait ? geo.size.height * 0.30 : 0
            ZStack {
                // Full-avatar mode (v0.100.30): the
                // caretaker fills the screen; controls
                // ride as a bottom overlay panel.
                // v0.100.32 fit, never fill-crop: whole
                // face visible with safe margin.
                // Portrait (v0.100.38, Glenn iPhone
                // shots): avatar owns the upper area,
                // face visible above the buttons —
                // never behind them. Landscape keeps
                // the full-screen avatar that worked.
                PersonaAvatarView(
                    face: .girl,
                    side: portrait
                        ? min(geo.size.width * 0.62,
                              geo.size.height * 0.30)
                        : min(geo.size.width, geo.size.height) * 0.92)
                    .frame(width: geo.size.width,
                           height: portrait ? avatarH : geo.size.height,
                           alignment: .top)
                    .frame(width: geo.size.width,
                           height: geo.size.height,
                           alignment: .top)
                    .accessibilityHidden(true)
                Color.black.opacity(0.18)
                    .ignoresSafeArea()
            VStack(spacing: compact ? 8 : 16) {
                if portrait {
                    Color.clear.frame(height: avatarH)
                }
                Text("Hello, I'm your AI Caretaker.")
                    .font(.system(size: compact ? 25 : 38, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(radius: 6)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if step == -3 {
                    checkInChoice(compact: compact)
                } else if step == -2 {
                    entertainmentMenu(compact: compact)
                } else if step < 0 {
                    homeButtons(compact: compact)
                } else if step < CaretakerSettings.questions.count {
                    checkInStep(compact: compact)
                } else if followUpIndex < followUps.count {
                    followUpStep(compact: compact)
                } else {
                    doneStep(compact: compact)
                }
                if !statusLine.isEmpty {
                    Text(statusLine)
                        .font(.system(size: compact ? 18 : 22))
                        .foregroundColor(.white)
                        .shadow(radius: 4)
                        .multilineTextAlignment(.center)
                        .lineLimit(6)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                Text(CaretakerSettings.privacyLine)
                    .font(.system(size: compact ? 12 : 14))
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(radius: 4)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                exitButton
            }
            .padding(compact ? 16 : 28)
            .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .onAppear {
            CaretakerSettings.migrateLegacyContact()
            // Locked persona + voice (v0.100.30):
            // entering forces the Caretaker starter and
            // its voice whatever was picked before; the
            // prior prompt is stored once and restored
            // on exit. No persona/voice/model pickers
            // or settings inside the mode — Vision
            // on/off is the only in-mode option.
            if let starter = LocalBrain.starter(id: "caretaker") {
                let defaults = UserDefaults.standard
                if defaults.string(forKey: CaretakerSettings.priorPromptKey) == nil,
                   LocalBrain.customPrompt != starter.effectivePrompt {
                    defaults.set(LocalBrain.customPrompt ?? "",
                                 forKey: CaretakerSettings.priorPromptKey)
                }
                LocalBrain.customPrompt = starter.effectivePrompt
                if let voice = KokoroVoice.all.first(
                    where: { $0.id == starter.assignedVoiceID }) {
                    KokoroVoice.selected = voice
                }
            }
        }
        .fullScreenCover(isPresented: $showCall) {
            CallView(autoStart: true,
                     caretakerLocked: !CaretakerLock.isFullControl,
                     caretakerPermissive: CaretakerLock.isPermissive,
                     caretakerCheckIn: callCheckIn,
                     caretakerTalk: true)
        }
        .fullScreenCover(item: $entertainmentItem) { item in
            CaretakerWebPanel(item: item) { entertainmentItem = nil }
        }
        .sheet(isPresented: $showPINEntry) {
            CaretakerPINEntryView { exitMode() }
        }
        .confirmationDialog(
            "Exit Caretaker Mode? Settings → Caretaker can turn it back on.",
            isPresented: $confirmExit, titleVisibility: .visible
        ) {
            Button("Exit Caretaker Mode", role: .destructive) { exitMode() }
            Button("Stay", role: .cancel) {}
        }
        .confirmationDialog(
            "Forgot the PIN? This clears the family PIN and exits Caretaker Mode. The reset is noted on this device.",
            isPresented: $confirmFailsafe, titleVisibility: .visible
        ) {
            Button("Clear PIN and exit", role: .destructive) {
                CaretakerPIN.clear()
                UserDefaults.standard.set(
                    "PIN reset by 10-second hold \(ISO8601DateFormatter().string(from: Date()))",
                    forKey: "gus.caretaker.pinResetNote")
                exitMode()
            }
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

    /// Leaving restores the persona that was on before
    /// Caretaker Mode forced its own.
    private func exitMode() {
        let defaults = UserDefaults.standard
        if let prior = defaults.string(
            forKey: CaretakerSettings.priorPromptKey) {
            LocalBrain.customPrompt = prior.isEmpty ? nil : prior
            defaults.removeObject(
                forKey: CaretakerSettings.priorPromptKey)
        }
        enabled = false
    }

    private var exitButton: some View {
        Button("Family setup / Exit Caretaker Mode") {
            if CaretakerPIN.isSet {
                showPINEntry = true
            } else {
                confirmExit = true
            }
        }
        .font(.system(size: 18, weight: .semibold))
        .foregroundColor(.white)
        .shadow(radius: 4)
        // Failsafe: hold 10 seconds to clear a forgotten PIN.
        .onLongPressGesture(minimumDuration: 10) {
            confirmFailsafe = true
        }
    }

    @ViewBuilder
    private func homeButtons(compact: Bool) -> some View {
        // Admin-enabled buttons only (v0.100.30); the
        // grid adapts to fewer buttons, exit below is
        // always visible — never stranded.
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                  spacing: compact ? 10 : 16) {
            if CaretakerSettings.buttonEnabled("ok") {
            bigButton("I'm OK", symbol: "checkmark.circle.fill", compact: compact) {
                Task { await record(answers: ["feeling": "Good"], contact: false,
                                     label: "I'm OK") }
            }
            }
            if CaretakerSettings.buttonEnabled("checkin") {
            bigButton("Daily check-in", symbol: "list.bullet.clipboard", compact: compact) {
                // Text-only or voice call (v0.100.38):
                // family sets Ask / Text / Voice in
                // Settings; Ask shows big choices here.
                switch CaretakerSettings.checkInMode {
                case "text": startTextCheckIn()
                case "voice":
                    callCheckIn = true
                    showCall = true
                default: step = -3
                }
            }
            }
            if CaretakerSettings.buttonEnabled("talk") {
            bigButton("Talk with AI Caretaker", symbol: "waveform.circle.fill",
                      subtitle: visionOn
                        ? "She can see you when camera is on" : nil,
                      compact: compact) {
                callCheckIn = UserDefaults.standard.bool(
                    forKey: CaretakerSettings.askInTalkKey)
                showCall = true
            }
            }
            if CaretakerSettings.buttonEnabled("nurse") {
            bigButton("Call Nurse", symbol: "cross.case.fill", compact: compact) {
                openNurseCall()
            }
            }
            if CaretakerSettings.buttonEnabled("callFamily") {
            bigButton("Call \(familyLabel)", symbol: "video.fill", compact: compact) {
                openFamilyCall()
            }
            }
            if CaretakerSettings.buttonEnabled("textFamily") {
            bigButton("Text \(familyLabel)", symbol: "message.fill", compact: compact) {
                openFamilyText()
            }
            }
            if CaretakerSettings.buttonEnabled("help") {
            bigButton("I need help", symbol: "exclamationmark.circle.fill", compact: compact) {
                showHelp = true
            }
            }
            if CaretakerSettings.buttonEnabled("entertainment") {
            bigButton("Entertainment", symbol: "tv.fill", compact: compact) {
                step = -2
            }
            }
        }
    }

    private func startTextCheckIn() {
        answers = [:]; followUps = []; followUpIndex = 0
        followUpNotes = []; whyDraft = ""; statusLine = ""
        step = 0
    }

    /// Patient choice (v0.100.38): huge full-width
    /// buttons, one decision, Back always there.
    @ViewBuilder
    private func checkInChoice(compact: Bool) -> some View {
        Text("Daily check-in")
            .font(.system(size: compact ? 28 : 36, weight: .bold))
            .foregroundColor(.white).shadow(radius: 6)
        Text("How would you like to check in?")
            .font(.system(size: compact ? 22 : 28))
            .foregroundColor(.white).shadow(radius: 6)
            .multilineTextAlignment(.center)
        choiceButton("Text check-in", symbol: "text.bubble.fill") {
            startTextCheckIn()
        }
        choiceButton("Voice check-in", symbol: "waveform.circle.fill") {
            step = -1
            callCheckIn = true
            showCall = true
        }
        Button("Back") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    private func choiceButton(_ title: String, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 30, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 76)
        }
        .buttonStyle(.borderedProminent)
    }

    /// Follow-ups (v0.100.38): feeling not great ->
    /// why; family yes -> call/text offer; meds no
    /// -> gentle reminder. Notes save + board-post
    /// with the check-in. No medical advice.
    @ViewBuilder
    private func followUpStep(compact: Bool) -> some View {
        let kind = followUps[followUpIndex]
        ScrollView {
            VStack(spacing: 14) {
                if kind == "why" {
                    Text("I'm sorry you're not feeling great. Would you like to say why?")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.white).shadow(radius: 6)
                        .multilineTextAlignment(.center)
                    TextField("Type here, if you like", text: $whyDraft)
                        .font(.system(size: 24))
                        .padding(14)
                        .background(Color.white.opacity(0.92))
                        .cornerRadius(14)
                    choiceButton("Save note", symbol: "checkmark.circle.fill") {
                        let note = whyDraft.trimmingCharacters(in: .whitespaces)
                        if !note.isEmpty {
                            followUpNotes.append("Not feeling great because: \(note)")
                        }
                        advanceFollowUp()
                    }
                    Button("Skip") { advanceFollowUp() }
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.white).shadow(radius: 4)
                        .frame(minHeight: 52)
                } else if kind == "family" {
                    Text("Would you like me to try contacting \(familyLabel)?")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.white).shadow(radius: 6)
                        .multilineTextAlignment(.center)
                    choiceButton("Call \(familyLabel)", symbol: "video.fill") {
                        followUpNotes.append("Asked to call \(familyLabel) from check-in.")
                        openFamilyCall()
                        advanceFollowUp()
                    }
                    choiceButton("Text \(familyLabel)", symbol: "message.fill") {
                        followUpNotes.append("Asked to text \(familyLabel) from check-in.")
                        openFamilyText()
                        advanceFollowUp()
                    }
                    Button("Not now") { advanceFollowUp() }
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.white).shadow(radius: 4)
                        .frame(minHeight: 52)
                } else {
                    Text("A gentle reminder about your medicines, when you're ready.")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.white).shadow(radius: 6)
                        .multilineTextAlignment(.center)
                    choiceButton("OK, thank you", symbol: "checkmark.circle.fill") {
                        followUpNotes.append("Medicines not taken yet; gentle reminder shown.")
                        advanceFollowUp()
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func advanceFollowUp() {
        whyDraft = ""
        followUpIndex += 1
        if followUpIndex >= followUps.count {
            finishTextCheckIn()
        }
    }

    private func finishTextCheckIn() {
        let contact = answers["contact"] == "Yes please"
        let savedAnswers = answers
        let notes = followUpNotes
        step = CaretakerSettings.questions.count
        Task {
            statusLine = await CaretakerStore.record(
                answers: savedAnswers, contact: contact,
                label: "Check-in", notes: notes)
        }
    }

    @ViewBuilder
    private func entertainmentMenu(compact: Bool) -> some View {
        Text("Entertainment")
            .font(.system(size: compact ? 28 : 36, weight: .bold))
            .foregroundColor(.white)
            .shadow(radius: 6)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                  spacing: compact ? 10 : 16) {
            ForEach(CaretakerSettings.entertainment.filter { $0.isEnabled }) { item in
                bigButton(item.title, symbol: item.symbol, compact: compact) {
                    if item.urlString.isEmpty {
                        statusLine = "\(item.title) is not set up yet. Family can add its web address in Settings → Caretaker."
                    } else {
                        entertainmentItem = item
                    }
                }
            }
        }
        bigButton("Back to Caretaker", symbol: "house.fill", compact: compact) {
            step = -1
        }
    }

    @ViewBuilder
    private func checkInStep(compact: Bool) -> some View {
        let question = CaretakerSettings.questions[step]
        Text(question.text)
            .font(.system(size: compact ? 28 : 36, weight: .semibold))
            .foregroundColor(.white)
            .shadow(radius: 6)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
        ScrollView {
            VStack(spacing: 14) {
                ForEach(question.options, id: \.self) { option in
                    choiceButton(option, symbol: "hand.tap.fill") {
                        answers[question.id] = option
                        if step + 1 < CaretakerSettings.questions.count {
                            step += 1
                        } else {
                            followUps = CaretakerFollowUps.kinds(answers: answers)
                            followUpIndex = 0
                            step = CaretakerSettings.questions.count
                            if followUps.isEmpty { finishTextCheckIn() }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        Button("Stop check-in") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    @ViewBuilder
    private func doneStep(compact: Bool) -> some View {
        Text("Thank you. The note below says where this check-in went.")
            .font(.system(size: compact ? 24 : 30))
            .foregroundColor(.white)
            .shadow(radius: 6)
            .multilineTextAlignment(.center)
        bigButton("Back", symbol: "house.fill", compact: compact) { step = -1 }
    }

    private func bigButton(_ title: String, symbol: String,
                           subtitle: String? = nil, compact: Bool,
                           action: @escaping () -> Void) -> some View {
        // Compact rounded rectangle, not a giant pill
        // (v0.100.38 portrait fix): icon above words,
        // font sized so long words fit whole — no
        // mid-word wrap like "Entertainme/nt".
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 20 : 26, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 19 : 27, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: compact ? 12 : 16))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: compact ? 62 : 82)
            .background(Color.accentColor)
            .cornerRadius(18)
        }
        .buttonStyle(.plain)
    }

    private func record(answers: [String: String], contact: Bool,
                        label: String) async {
        statusLine = await CaretakerStore.record(
            answers: answers, contact: contact, label: label)
    }

    /// Call: FaceTime email if set, else phone number.
    /// The person taps to connect — no auto-answer.
    private func openCall(faceTime: String, phone: String,
                          missing: String) {
        let ft = faceTime.trimmingCharacters(in: .whitespaces)
        let ph = phone.trimmingCharacters(in: .whitespaces)
        if !ft.isEmpty {
            openURL("facetime://\(ft)")
        } else if !ph.isEmpty {
            openURL("tel:\(ph.filter { $0.isNumber || $0 == "+" })")
        } else {
            statusLine = missing
        }
    }

    private func openFamilyCall() {
        openCall(faceTime: familyFaceTime, phone: familyPhone,
                 missing: "No family phone number or FaceTime email is set up yet. Family can add them in Settings → Caretaker.")
    }

    private func openNurseCall() {
        openCall(faceTime: nurseFaceTime, phone: nursePhone,
                 missing: "No nurse is set up yet. Family can add the nurse name, phone number, or FaceTime email in Settings → Caretaker.")
    }

    private func openFamilyText() {
        let phone = familyPhone.trimmingCharacters(in: .whitespaces)
        guard !phone.isEmpty else {
            statusLine = "Texting needs a family phone number. Add it in Settings → Caretaker, in the Family phone number field — a FaceTime email cannot receive texts."
            return
        }
        let body = "Hi, this is me on my Caretaker iPad. Could you say hi today?"
        let encoded = body.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? body
        openURL("sms:\(phone.filter { $0.isNumber || $0 == "+" })&body=\(encoded)")
    }

    private func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url) { _ in }
    }
}

/// PIN gate for exiting Caretaker Mode when a family PIN
/// is set. Failsafe lives on the exit button itself:
/// hold 10 seconds, then confirm, clears the PIN.
struct CaretakerPINEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var wrong = false
    var onUnlock: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("Family PIN")
                .font(.system(size: 30, weight: .bold))
            Text("Enter the family PIN to exit Caretaker Mode. Forgot it? Go back and press and hold the exit button for 10 seconds.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            SecureField("PIN (4–6 digits)", text: $pin)
                .keyboardType(.numberPad)
                .font(.system(size: 28))
                .multilineTextAlignment(.center)
            if wrong {
                Text("That PIN did not match. Try again, or use the 10-second hold on the exit button.")
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }
            Button("Exit Caretaker Mode") {
                if CaretakerPIN.verify(pin) {
                    dismiss()
                    onUnlock()
                } else {
                    wrong = true
                    pin = ""
                }
            }
            .buttonStyle(.borderedProminent)
            .font(.system(size: 22, weight: .semibold))
            Button("Stay in Caretaker Mode", role: .cancel) { dismiss() }
        }
        .padding(28)
    }
}

/// Settings → Caretaker: the mode's permanent, searchable
/// home. The toggle here is the way in and the way back
/// out; the mode also carries its own exit button.
struct CaretakerSettingsSection: View {
    @AppStorage(CaretakerSettings.enabledKey) private var enabled = false
    @AppStorage(CaretakerSettings.familyNameKey) private var familyName = ""
    @AppStorage(CaretakerSettings.familyPhoneKey) private var familyPhone = ""
    @AppStorage(CaretakerSettings.familyFaceTimeKey) private var familyFaceTime = ""
    @AppStorage(CaretakerSettings.nurseNameKey) private var nurseName = ""
    @AppStorage(CaretakerSettings.nursePhoneKey) private var nursePhone = ""
    @AppStorage(CaretakerSettings.nurseFaceTimeKey) private var nurseFaceTime = ""
    @AppStorage(CaretakerSettings.boardRowKey) private var boardRowID = 0
    @AppStorage(CaretakerSettings.readAloudKey) private var readAloud = false
    @AppStorage(CaretakerLock.controlLevelKey) private var controlLevel = "locked"
    @AppStorage(CaretakerSettings.askInTalkKey) private var askInTalk = false
    @AppStorage(CaretakerSettings.checkInModeKey) private var checkInMode = "ask"
    @AppStorage(CaretakerSettings.readQuestionsKey) private var readQuestions = true
    @State private var deleted = false
    @State private var unlocked = false
    @State private var pinDraft = ""
    @State private var newPINDraft = ""
    @State private var pinMessage = ""

    private var setupLocked: Bool { CaretakerPIN.isSet && !unlocked }

    var body: some View {
        Section {
            Text("Caretaker")
                .font(.headline)
            if setupLocked {
                SecureField("Family PIN to change setup", text: $pinDraft)
                    .keyboardType(.numberPad)
                Button("Unlock family setup") {
                    if CaretakerPIN.verify(pinDraft) {
                        unlocked = true
                        pinDraft = ""
                        pinMessage = ""
                    } else {
                        pinMessage = "That PIN did not match."
                    }
                }
                Text("Family setup is PIN-protected. Forgot the PIN? In Caretaker Mode, press and hold the exit button for 10 seconds, then confirm — that clears the PIN so nobody is stranded, and the reset is noted on this device.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if !pinMessage.isEmpty {
                Text(pinMessage).font(.caption).foregroundColor(.red)
            }
            Group {
                Toggle("Caretaker Mode (elderly companion iPad)", isOn: $enabled)
                Picker("Control level", selection: $controlLevel) {
                    Text("Locked").tag("locked")
                    Text("Permissive").tag("permissive")
                    Text("Full control").tag("full")
                }
                Text("How much the patient can change. Locked (default): basic Talk controls only — Camera on/off, Front/back flip, Mute, End — for severe issues, dementia, or anyone who needs it fully locked down. Permissive: adds vision modes and quality in Talk, plus Entertainment and check-in — for tech-savvy patients; still no persona, voice, model, or settings. Full control: normal GUS controls in Talk (persona, voice, brain) starting as the Caretaker — for admin or a trusted, capable patient. Family sets this; PIN-gated with the rest of setup.")
                    .font(.caption).foregroundColor(.secondary)
                ForEach(CaretakerSettings.menuButtons) { button in
                    CaretakerMenuButtonSettingsRow(button: button)
                }
                Text("Show or hide each home button — 8 may be too much; fewer, bigger choices can be kinder. The exit button always shows, so nobody is stranded. Entertainment items have their own toggles below.")
                    .font(.caption).foregroundColor(.secondary)
                Text("When on, GUS opens into full-avatar Caretaker Mode on one full screen, no scrolling: the AI Caretaker fills the screen, persona, voice and model locked, huge type, few choices — I'm OK, Daily check-in, Talk with AI Caretaker, Call Nurse, Call family, Text family, I need help. Vision on/off lives inside Talk with AI Caretaker (Camera on/off; off means the camera never starts and no frames reach the model), and the Talk button says she can see you when camera is on. At Locked and Permissive levels there are no persona, voice or model pickers and no settings inside the mode; Full control restores normal GUS controls in Talk. Turn it off here, or with the exit button in the mode itself; leaving restores the persona that was on before.")
                    .font(.caption).foregroundColor(.secondary)
                TextField("Family name (for example, Daughter)", text: $familyName)
                TextField("Family phone number (for calls and texts)", text: $familyPhone)
                    .keyboardType(.phonePad)
                    .autocorrectionDisabled()
                TextField("Family FaceTime email (optional, Apple ID)", text: $familyFaceTime)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text("Two separate fields: the phone number is for calls and texts; the FaceTime email is only for FaceTime video. Call family uses FaceTime when an email is set, otherwise the phone number. Text family always needs the phone number — a FaceTime email cannot receive texts. The person taps to connect — GUS never auto-answers and never auto-records.")
                    .font(.caption).foregroundColor(.secondary)
                TextField("Nurse name (for example, Nurse Pat)", text: $nurseName)
                TextField("Nurse phone number", text: $nursePhone)
                    .keyboardType(.phonePad)
                    .autocorrectionDisabled()
                TextField("Nurse FaceTime email (optional)", text: $nurseFaceTime)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text("Call Nurse uses the nurse FaceTime email when set, otherwise the nurse phone number. Family sets this up; with nothing set, the button says so plainly. Talk with AI Caretaker is the AI companion — never the doctor or a real caretaker.")
                    .font(.caption).foregroundColor(.secondary)
                TextField("Family board row number (0 = none)", text: Binding(
                    get: { boardRowID == 0 ? "" : String(boardRowID) },
                    set: { boardRowID = Int($0.filter { $0.isNumber }) ?? 0 }))
                    .keyboardType(.numberPad)
                Text("With a board row set and the Endeavor board connected, each check-in also posts its summary to that row for family to see, including a would-like-contact-today flag. Separately, when this device is signed in with Google (Settings, Cloud account), each check-in posts to the family cloud so the family account (customer_admin) can see it under Family check-ins there; signed out or unreachable, the end card says saved-only in plain words. Synthetic/demo check-ins only — no real health data.")
                    .font(.caption).foregroundColor(.secondary)
                Picker("Daily check-in style", selection: $checkInMode) {
                    Text("Ask each time").tag("ask")
                    Text("Text only").tag("text")
                    Text("Voice only").tag("voice")
                }
                Text("Ask each time (default): Daily check-in offers big Text check-in / Voice check-in choices. Text only locks it to the tap-through questions on this screen; Voice only locks it to Talk with questions popping up over the avatar and read aloud. Inside Talk there is always a Start daily check-in button, so they can check in mid-conversation or again.")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("Read check-in questions aloud", isOn: $readQuestions)
                Text("In voice check-in the AI Caretaker speaks each question in her voice, with a Hear it again button. On by default; family can turn it off here.")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("Ask check-in questions during Talk", isOn: $askInTalk)
                Text("Voice check-in opens Talk with questions popping up one at a time over the avatar — big full-width answer buttons, or answer out loud; skip or stop any time. Follow-ups ask why when feeling not great, offer to call or text family when they would like contact, and gently remind about medicines not taken — notes save and post with the check-in, never medical advice. This toggle also starts those questions automatically in plain Talk; off (default), Talk is never interrupted, and the Start daily check-in button inside Talk is there whenever they want it. Answers save on this device first, post to the family cloud when this device is signed in with Google, and post to the family board row when set up; the end card combines all three — saved here, family cloud posted or saved-only, board row posted or not — in plain words, and a network failure never blocks the check-in. Family sees cloud check-ins under Settings, Cloud account, Family check-ins. Locked Talk is bare minimum: full avatar, Camera on/off, Front/back, Mute, End, plus Start daily check-in — End returns here. Permissive adds board/captions/vision modes; Full control is normal GUS.")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("Allow reading family texts aloud", isOn: $readAloud)
                ForEach(CaretakerSettings.entertainment) { item in
                    CaretakerEntertainmentSettingsRow(item: item)
                }
                Text("Entertainment opens inside GUS as a web panel locked to that site's address, with a big Back to Caretaker button — Guided Access keeps the iPad in GUS, so other apps cannot open. Family sets each address here; sign-ins happen on the site itself. Streaming starts off with no address until family adds one.")
                    .font(.caption).foregroundColor(.secondary)
                Text("Consent switch only in this build: GUS has no path that reads incoming family texts yet, so nothing is read aloud until that ships — this records the family's choice ahead of it.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .disabled(setupLocked)
        } header: {
            Text("Caretaker Mode")
        }
        Section {
            SecureField(CaretakerPIN.isSet ? "New family PIN (4–6 digits)" : "Family PIN (4–6 digits, optional)",
                        text: $newPINDraft)
                .keyboardType(.numberPad)
                .disabled(setupLocked)
            Button(CaretakerPIN.isSet ? "Change family PIN" : "Set family PIN") {
                if CaretakerPIN.isValidFormat(newPINDraft) {
                    CaretakerPIN.set(newPINDraft)
                    newPINDraft = ""
                    unlocked = true
                    pinMessage = "Family PIN saved. It now gates family setup changes and exiting Caretaker Mode. Stored hashed, never in plain text."
                } else {
                    pinMessage = "PIN must be 4 to 6 digits."
                }
            }
            .disabled(setupLocked)
            if CaretakerPIN.isSet {
                Button("Remove family PIN", role: .destructive) {
                    CaretakerPIN.clear()
                    pinMessage = "Family PIN removed."
                }
                .disabled(setupLocked)
            }
            Text("Optional. With a PIN set, changing family setup or exiting Caretaker Mode asks for it. Failsafe: in Caretaker Mode, press and hold the exit button for 10 seconds, then confirm — the PIN clears and the mode exits, noted on this device, so the patient and family are never stranded.")
                .font(.caption).foregroundColor(.secondary)
        } header: {
            Text("Family PIN")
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
            .disabled(setupLocked)
            if deleted {
                Text("Check-ins deleted from this device.")
                    .font(.caption).foregroundColor(.secondary)
            }
        } header: {
            Text("Guided Access, privacy, consent")
        }
        .onAppear { CaretakerSettings.migrateLegacyContact() }
    }
}


/// One home button's admin toggle (v0.100.30,
/// PIN-gated with family setup).
struct CaretakerMenuButtonSettingsRow: View {
    let button: CaretakerSettings.MenuButton
    @AppStorage private var enabled: Bool
    init(button: CaretakerSettings.MenuButton) {
        self.button = button
        _enabled = AppStorage(wrappedValue: true, button.enabledKey)
    }
    var body: some View {
        Toggle("Show button: \(button.title)", isOn: $enabled)
    }
}

/// One entertainment item's admin row (PIN-gated with
/// the rest of family setup): toggle + web address.
struct CaretakerEntertainmentSettingsRow: View {
    let item: CaretakerSettings.EntertainmentItem
    @AppStorage private var enabled: Bool
    @AppStorage private var url: String
    init(item: CaretakerSettings.EntertainmentItem) {
        self.item = item
        _enabled = AppStorage(wrappedValue: item.defaultOn, item.enabledKey)
        _url = AppStorage(wrappedValue: item.defaultURL, item.urlKey)
    }
    var body: some View {
        Toggle("Entertainment: \(item.title)", isOn: $enabled)
        TextField("\(item.title) web address", text: $url)
            .keyboardType(.URL)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }
}

/// In-app entertainment panel: big Back to Caretaker,
/// domain allowlist = configured host (+ subdomains).
/// Anything else is refused in plain words — the panel
/// cannot wander the web or open other apps.
struct CaretakerWebPanel: View {
    let item: CaretakerSettings.EntertainmentItem
    var onBack: () -> Void
    @State private var blockedNote = ""
    var body: some View {
        VStack(spacing: 0) {
            Button(action: onBack) {
                Label("Back to Caretaker", systemImage: "house.fill")
                    .font(.system(size: 26, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(.borderedProminent)
            .padding(12)
            if !blockedNote.isEmpty {
                Text(blockedNote)
                    .font(.system(size: 18))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            CaretakerWebView(urlString: item.urlString) { host in
                blockedNote = "That link goes to \(host), outside \(item.title), so it was not opened. Tap Back to Caretaker any time."
            }
        }
    }
}

struct CaretakerWebView: UIViewRepresentable {
    let urlString: String
    var onBlocked: (String) -> Void = { _ in }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var allowedHost = ""
        var onBlocked: (String) -> Void = { _ in }
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  let host = url.host else {
                decisionHandler(.allow)
                return
            }
            if host == allowedHost || host.hasSuffix("." + allowedHost) {
                decisionHandler(.allow)
            } else {
                DispatchQueue.main.async { self.onBlocked(host) }
                decisionHandler(.cancel)
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero,
                                configuration: WKWebViewConfiguration())
        context.coordinator.allowedHost =
            URL(string: urlString)?.host ?? ""
        context.coordinator.onBlocked = onBlocked
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }
    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onBlocked = onBlocked
    }
}
