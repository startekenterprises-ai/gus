import SwiftUI

/// Recovery Companion locked mode (v0.100.53, Glenn
/// 2026-12-31): the third Locked persona, for people
/// staying in a care facility — some in detox or
/// withdrawal, some living with conditions staff
/// manage. The UI never labels a person by diagnosis;
/// staff pick a program type in Settings only, and
/// the home screen just says Recovery Companion.
/// Same Locked / Permissive / Full levels, shared
/// PIN, exit always visible, 10-second hold failsafe.
///
/// CRITICAL SAFETY: withdrawal can be a medical
/// emergency. Chest pain, seizure, hallucinations,
/// severe shaking or sweating, confusion, thoughts of
/// self-harm, harming others, or feeling unsafe mean
/// get staff NOW — call nurse, or 911 if no staff can
/// come. The "I feel unsafe" button is always on the
/// home screen and leads with that instruction. This
/// companion never diagnoses, never gives detox or
/// medical advice, never argues with delusions or
/// confirms persecutory beliefs, and never offers
/// reassurance that delays staff. Calm grounding plus
/// staff escalation is the whole job. Staff may see
/// check-ins — said plainly, no secrets from the care
/// team. Synthetic/demo only until a lawyer and BAA
/// are in place; no HIPAA claim is made.

enum RecoverySettings {
    static let enabledKey = "gus.recovery.enabled"
    static let controlLevelKey = "gus.recovery.controlLevel"
    /// Staff-only program type. Never shown on the
    /// patient home screen, never a diagnosis label.
    static let programTypeKey = "gus.recovery.programType"
    static let staffNameKey = "gus.recovery.staffName"
    static let staffPhoneKey = "gus.recovery.staffPhone"
    static let staffFaceTimeKey = "gus.recovery.staffFaceTime"
    static let familyEnabledKey = "gus.recovery.familyEnabled"
    static let familyNameKey = "gus.recovery.familyName"
    static let familyPhoneKey = "gus.recovery.familyPhone"
    static let familyFaceTimeKey = "gus.recovery.familyFaceTime"
    static let entertainmentKey = "gus.recovery.entertainmentEnabled"
    static let boardRowKey = "gus.recovery.boardRowID"
    static let priorPromptKey = "gus.recovery.priorPrompt"
    static let checkInsKey = "gus.recovery.checkIns"
    static let concernsKey = "gus.recovery.concerns"
    /// Check-in schedule: staff pick how often.
    static let scheduleKey = "gus.recovery.checkInSchedule"

    static var controlLevel: String {
        UserDefaults.standard.string(forKey: controlLevelKey) ?? "locked"
    }
    static var isFullControl: Bool { controlLevel == "full" }
    static var isPermissive: Bool { controlLevel == "permissive" }
    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }
    /// Admin button toggles (v0.100.54, Glenn):
    /// Talk and Check-in can be hidden by staff.
    /// I need staff and I feel unsafe are NEVER
    /// toggleable — no keys exist for them.
    static func buttonKey(_ id: String) -> String {
        "gus.recovery.button.\(id).enabled"
    }
    static func buttonEnabled(_ id: String) -> Bool {
        UserDefaults.standard.object(forKey: buttonKey(id)) as? Bool ?? true
    }
    static var familyEnabled: Bool {
        UserDefaults.standard.bool(forKey: familyEnabledKey)
    }
    static var entertainmentEnabled: Bool {
        UserDefaults.standard.bool(forKey: entertainmentKey)
    }
    static var schedule: String {
        UserDefaults.standard.string(forKey: scheduleKey) ?? "daily"
    }
    static var scheduleWords: String {
        switch schedule {
        case "twice": return "morning and evening"
        case "thrice": return "morning, afternoon and evening"
        default: return "once a day"
        }
    }

    /// Plain-words check-in. No diagnosis words, no
    /// medical advice anywhere in the flow. The
    /// safety question is last and any concerning
    /// answer escalates to staff immediately.
    static let questions: [(id: String, text: String, options: [String])] = [
        ("feeling", "How are you feeling right now?",
         ["Good", "Okay", "Not great", "Bad"]),
        ("sleep", "How did you sleep?",
         ["Well", "Okay", "Poorly", "Hardly at all"]),
        ("ate", "Have you eaten today?",
         ["Yes", "A little", "Not yet"]),
        ("meds", "Did you take the medicine staff gave you?",
         ["Yes", "Not yet", "Staff haven't brought it"]),
        ("cravings", "Any cravings or urges right now?",
         ["None", "A little", "Strong"]),
        ("discomfort", "Any shaking, sweating, nausea, or feeling very unwell?",
         ["No", "A little", "A lot"]),
        ("distress", "Feeling anxious, on edge, or worried people mean you harm?",
         ["No", "A little", "A lot"]),
        ("want", "Would you like staff or family?",
         ["I'm fine", "Staff please", "Family please"]),
        ("safety", "Do you feel safe right now?",
         ["Yes, I feel safe", "Not sure", "No, I don't feel safe"]),
    ]

    /// Answers that mean get staff now, in plain
    /// words. Withdrawal red flags and safety answers
    /// both escalate — no reassurance first.
    static func needsStaffNow(_ answers: [String: String]) -> Bool {
        answers["safety"] == "No, I don't feel safe"
            || answers["discomfort"] == "A lot"
            || answers["feeling"] == "Bad"
    }
    static func isConcern(_ answers: [String: String]) -> Bool {
        needsStaffNow(answers)
            || answers["safety"] == "Not sure"
            || answers["cravings"] == "Strong"
            || answers["distress"] == "A lot"
            || answers["want"] == "Staff please"
    }

    static let emergencyWords =
        "Please get staff right now. Tap Call nurse below, or press your call button, or call out for staff. If no staff can come and you feel very unwell or unsafe, call 911. Chest pain, a seizure, seeing or hearing things others don't, severe shaking or sweating, confusion, or thoughts of hurting yourself or someone else are emergencies — staff first, right away. I am an AI companion, not staff, and I can't help with emergencies."
}

enum RecoveryStore {
    static func saveLocal(key: String, summary: String) {
        var all = UserDefaults.standard.stringArray(forKey: key) ?? []
        all.append("\(ISO8601DateFormatter().string(from: Date())) \(summary)")
        UserDefaults.standard.set(Array(all.suffix(200)), forKey: key)
    }

    /// Save locally first, then board-post when a row
    /// is configured and connected, so staff see
    /// check-ins and concern flags on the org/board
    /// row. Plain words either way — never faked.
    static func record(key: String, summary: String,
                       label: String) async -> String {
        saveLocal(key: key, summary: summary)
        var parts = ["\(label) saved on this device. Staff may see check-ins."]
        let rowID = UserDefaults.standard.integer(
            forKey: RecoverySettings.boardRowKey)
        if rowID > 0, BoardSettings.isConnected {
            do {
                _ = try await BoardClient().write(
                    "/post_update",
                    body: ["id": rowID, "text": summary])
                parts.append("Also posted to the staff board row.")
            } catch {
                parts.append("The staff board row did not answer, so it was not posted there yet — please tell staff in person.")
            }
        } else if rowID > 0 {
            parts.append("The board is not connected, so it was not posted to the staff row yet — please tell staff in person.")
        } else {
            parts.append("No staff board row is set up yet, so staff can't see it from here.")
        }
        return parts.joined(separator: " ")
    }
}

struct RecoveryView: View {
    @AppStorage(RecoverySettings.enabledKey) private var enabled = false
    @AppStorage(RecoverySettings.staffNameKey) private var staffName = ""
    @AppStorage(RecoverySettings.staffPhoneKey) private var staffPhone = ""
    @AppStorage(RecoverySettings.staffFaceTimeKey) private var staffFaceTime = ""
    @AppStorage(RecoverySettings.familyNameKey) private var familyName = ""
    @AppStorage(RecoverySettings.familyPhoneKey) private var familyPhone = ""
    @AppStorage(RecoverySettings.familyFaceTimeKey) private var familyFaceTime = ""
    @State private var step = -1 // -1 home, -2 unsafe, -3 entertainment, 0..<q check-in
    @State private var answers: [String: String] = [:]
    @State private var statusLine = ""
    @State private var showCall = false
    @State private var confirmExit = false
    @State private var showPINEntry = false
    @State private var confirmFailsafe = false
    @State private var entertainmentItem: CaretakerSettings.EntertainmentItem?

    private var staffLabel: String {
        staffName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "nurse" : staffName
    }
    private var familyLabel: String {
        familyName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "family" : familyName
    }
    private var hasFamilyContact: Bool {
        RecoverySettings.familyEnabled
            && (!familyPhone.trimmingCharacters(in: .whitespaces).isEmpty
                || !familyFaceTime.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let compact = geo.size.height < 760 || geo.size.width < 500
            let avatarH = portrait ? geo.size.height * 0.24 : 0
            ZStack {
                PersonaAvatarView(
                    face: .girl,
                    side: portrait
                        ? min(geo.size.width * 0.56,
                              geo.size.height * 0.24)
                        : min(geo.size.width, geo.size.height) * 0.92)
                    .frame(width: geo.size.width,
                           height: portrait ? avatarH : geo.size.height,
                           alignment: .top)
                    .frame(width: geo.size.width,
                           height: geo.size.height,
                           alignment: .top)
                    .accessibilityHidden(true)
                Color.black.opacity(0.18).ignoresSafeArea()
                VStack(spacing: compact ? 8 : 16) {
                    if portrait { Color.clear.frame(height: avatarH) }
                    Text("Hi, I'm your AI companion. I'm not staff — staff are here for your care.")
                        .font(.system(size: compact ? 23 : 34, weight: .bold))
                        .foregroundColor(.white).shadow(radius: 6)
                        .multilineTextAlignment(.center)
                        .lineLimit(3).minimumScaleFactor(0.7)
                    if step == -2 {
                        unsafeStep(compact: compact)
                    } else if step == -3 {
                        entertainmentMenu(compact: compact)
                    } else if step < 0 {
                        homeButtons(compact: compact)
                    } else if step < RecoverySettings.questions.count {
                        checkInStep(compact: compact)
                    } else {
                        doneStep(compact: compact)
                    }
                    if !statusLine.isEmpty {
                        Text(statusLine)
                            .font(.system(size: compact ? 17 : 21))
                            .foregroundColor(.white).shadow(radius: 4)
                            .multilineTextAlignment(.center)
                            .lineLimit(6).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                    Text("I'm an AI companion, not a doctor, therapist, or staff member. I don't diagnose or give medical advice. Staff may see your check-ins. Feeling very unwell or unsafe: get staff now, or call 911.")
                        .font(.system(size: compact ? 12 : 14))
                        .foregroundColor(.white.opacity(0.9)).shadow(radius: 4)
                        .multilineTextAlignment(.center)
                        .lineLimit(4).minimumScaleFactor(0.8)
                    exitButton
                }
                .padding(compact ? 16 : 28)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .onAppear {
            if let starter = LocalBrain.starter(id: "recovery-companion") {
                let defaults = UserDefaults.standard
                if defaults.string(forKey: RecoverySettings.priorPromptKey) == nil,
                   LocalBrain.customPrompt != starter.effectivePrompt {
                    defaults.set(LocalBrain.customPrompt ?? "",
                                 forKey: RecoverySettings.priorPromptKey)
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
                     caretakerLocked: !RecoverySettings.isFullControl,
                     caretakerPermissive: RecoverySettings.isPermissive,
                     recoveryTalk: true)
        }
        .fullScreenCover(item: $entertainmentItem) { item in
            CaretakerWebPanel(item: item) { entertainmentItem = nil }
        }
        .sheet(isPresented: $showPINEntry) {
            CaretakerPINEntryView { exitMode() }
        }
        .confirmationDialog(
            "Exit Recovery Companion Mode? Settings → Locked personas can turn it back on.",
            isPresented: $confirmExit, titleVisibility: .visible
        ) {
            Button("Exit Recovery Companion Mode", role: .destructive) { exitMode() }
            Button("Stay", role: .cancel) {}
        }
        .confirmationDialog(
            "Forgot the PIN? This clears the PIN and exits Recovery Companion Mode. The reset is noted on this device.",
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
    }

    private func exitMode() {
        let defaults = UserDefaults.standard
        if let prior = defaults.string(
            forKey: RecoverySettings.priorPromptKey) {
            LocalBrain.customPrompt = prior.isEmpty ? nil : prior
            defaults.removeObject(forKey: RecoverySettings.priorPromptKey)
        }
        enabled = false
    }

    private var exitButton: some View {
        Button("Staff setup / Exit Recovery Companion Mode") {
            if CaretakerPIN.isSet { showPINEntry = true }
            else { confirmExit = true }
        }
        .font(.system(size: 18, weight: .semibold))
        .foregroundColor(.white).shadow(radius: 4)
        .onLongPressGesture(minimumDuration: 10) {
            confirmFailsafe = true
        }
    }

    @ViewBuilder
    private func homeButtons(compact: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                  spacing: compact ? 10 : 16) {
            if RecoverySettings.buttonEnabled("talk") { bigButton("Talk with AI companion",
                      symbol: "waveform.circle.fill", compact: compact) {
                showCall = true
            } }
            if RecoverySettings.buttonEnabled("checkin") { bigButton("Check in now",
                      symbol: "list.bullet.clipboard",
                      subtitle: "Staff ask \(RecoverySettings.scheduleWords)",
                      compact: compact) {
                answers = [:]; statusLine = ""; step = 0
            } }
            bigButton("I need staff — call \(staffLabel)",
                      symbol: "phone.fill", compact: compact) {
                openStaffContact()
            }
            bigButton("I feel unsafe",
                      symbol: "exclamationmark.triangle.fill",
                      compact: compact, urgent: true) {
                statusLine = ""; step = -2
                recordConcern("Patient tapped I feel unsafe on the home screen.")
            }
            if hasFamilyContact {
                bigButton("Call/text \(familyLabel)", symbol: "person.fill",
                          compact: compact) { openFamilyContact() }
            }
            if RecoverySettings.entertainmentEnabled {
                bigButton("Entertainment", symbol: "tv.fill",
                          compact: compact) { step = -3 }
            }
        }
        Text("Check-ins are shared with your care team — no secrets from staff, so they can help you.")
            .font(.system(size: compact ? 14 : 17))
            .foregroundColor(.white.opacity(0.9)).shadow(radius: 4)
            .multilineTextAlignment(.center)
    }

    /// The unsafe screen leads with staff, always.
    /// Calm grounding comes after the instruction,
    /// never instead of it.
    @ViewBuilder
    private func unsafeStep(compact: Bool) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(RecoverySettings.emergencyWords)
                    .font(.system(size: compact ? 21 : 27, weight: .semibold))
                    .foregroundColor(.white).shadow(radius: 6)
                    .multilineTextAlignment(.center)
                choiceButton("Call \(staffLabel) now", symbol: "phone.fill") {
                    openStaffContact()
                }
                choiceButton("Call 911", symbol: "phone.arrow.up.right") {
                    openURL("tel:911")
                }
                Text("While staff come: sit down if you can, breathe slowly, and stay where staff can find you. You did the right thing telling someone.")
                    .font(.system(size: compact ? 18 : 22))
                    .foregroundColor(.white).shadow(radius: 4)
                    .multilineTextAlignment(.center)
                Button("Back") { step = -1 }
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white).shadow(radius: 4)
                    .frame(minHeight: 52)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func entertainmentMenu(compact: Bool) -> some View {
        Text("Entertainment")
            .font(.system(size: compact ? 28 : 36, weight: .bold))
            .foregroundColor(.white).shadow(radius: 6)
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()),
                                GridItem(.flexible())],
                      spacing: 10) {
                ForEach(CaretakerSettings.entertainment.filter { $0.isEnabled }) { item in
                    bigButton(item.title, symbol: item.symbol,
                              compact: compact) {
                        entertainmentItem = item
                    }
                }
            }
        }
        Button("Back") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    @ViewBuilder
    private func checkInStep(compact: Bool) -> some View {
        let question = RecoverySettings.questions[step]
        Text("Check-in \(step + 1) of \(RecoverySettings.questions.count)")
            .font(.headline).foregroundColor(.white).shadow(radius: 4)
        Text(question.text)
            .font(.system(size: compact ? 27 : 35, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 6)
            .multilineTextAlignment(.center)
            .lineLimit(3).minimumScaleFactor(0.7)
        ScrollView {
            VStack(spacing: 14) {
                ForEach(question.options, id: \.self) { option in
                    choiceButton(option, symbol: "hand.tap.fill") {
                        answers[question.id] = option
                        if step + 1 < RecoverySettings.questions.count {
                            step += 1
                        } else {
                            finishCheckIn()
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

    private func finishCheckIn() {
        let saved = answers
        let parts = RecoverySettings.questions.compactMap { q -> String? in
            guard let a = saved[q.id] else { return nil }
            return "\(q.text) \(a)."
        }
        var summary = "Recovery check-in: " + parts.joined(separator: " ")
        if RecoverySettings.needsStaffNow(saved) {
            summary += " CONCERN — staff now: patient reported feeling unsafe, severe discomfort, or feeling bad. AI gave get-staff-now / 911 words, no medical advice."
        } else if RecoverySettings.isConcern(saved) {
            summary += " CONCERN flag for staff review (strong cravings, high distress, unsure about safety, or staff requested)."
        }
        let urgent = RecoverySettings.needsStaffNow(saved)
        step = urgent ? -2 : RecoverySettings.questions.count
        Task {
            statusLine = await RecoveryStore.record(
                key: RecoverySettings.checkInsKey,
                summary: summary, label: "Check-in")
            if urgent {
                statusLine = RecoverySettings.emergencyWords + " " + statusLine
            } else if RecoverySettings.isConcern(saved) {
                statusLine += " Please also tell staff how you're feeling — they can help more than I can."
            }
        }
    }

    private func recordConcern(_ note: String) {
        Task {
            statusLine = await RecoveryStore.record(
                key: RecoverySettings.concernsKey,
                summary: "Recovery CONCERN — staff now: \(note) AI showed get-staff-now / 911 words, no medical advice.",
                label: "Concern note")
        }
    }

    @ViewBuilder
    private func doneStep(compact: Bool) -> some View {
        Text("Thank you for checking in. The note below says where this check-in went. Staff may see it.")
            .font(.system(size: compact ? 23 : 29))
            .foregroundColor(.white).shadow(radius: 6)
            .multilineTextAlignment(.center)
        bigButton("Back", symbol: "house.fill", compact: compact) {
            step = -1
        }
    }

    private func choiceButton(_ title: String, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 26, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 70)
        }
        .buttonStyle(.borderedProminent)
    }

    private func bigButton(_ title: String, symbol: String,
                           subtitle: String? = nil, compact: Bool,
                           urgent: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 20 : 26, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 19 : 27, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.72)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: compact ? 12 : 16))
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: compact ? 62 : 82)
            .background(urgent ? Color.red : Color.accentColor)
            .cornerRadius(18)
        }
        .buttonStyle(.plain)
    }

    private func openStaffContact() {
        let ft = staffFaceTime.trimmingCharacters(in: .whitespaces)
        let ph = staffPhone.trimmingCharacters(in: .whitespaces)
        if !ft.isEmpty {
            openURL("facetime://\(ft)")
        } else if !ph.isEmpty {
            openURL("tel:\(ph.filter { $0.isNumber || $0 == "+" })")
        } else {
            statusLine = "No staff phone is set up on this device. Please press your call button or call out for staff now. If you feel very unwell or unsafe and no staff can come, call 911."
            step = -2
        }
    }

    private func openFamilyContact() {
        let ft = familyFaceTime.trimmingCharacters(in: .whitespaces)
        let ph = familyPhone.trimmingCharacters(in: .whitespaces)
        if !ft.isEmpty {
            openURL("facetime://\(ft)")
        } else if !ph.isEmpty {
            let body = "Hi, checking in from my AI companion."
            let encoded = body.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed) ?? body
            openURL("sms:\(ph.filter { $0.isNumber || $0 == "+" })&body=\(encoded)")
        }
    }

    private func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url) { _ in }
    }
}

/// Settings → Locked personas → Recovery Companion.
/// Staff configure here; the patient home screen
/// never shows program type or any diagnosis label.
struct RecoverySettingsSection: View {
    @AppStorage(RecoverySettings.enabledKey) private var enabled = false
    @AppStorage(RecoverySettings.controlLevelKey) private var controlLevel = "locked"
    @AppStorage(RecoverySettings.programTypeKey) private var programType = "general"
    @AppStorage(RecoverySettings.scheduleKey) private var schedule = "daily"
    @AppStorage(RecoverySettings.staffNameKey) private var staffName = ""
    @AppStorage(RecoverySettings.staffPhoneKey) private var staffPhone = ""
    @AppStorage(RecoverySettings.staffFaceTimeKey) private var staffFaceTime = ""
    @AppStorage(RecoverySettings.familyEnabledKey) private var familyEnabled = false
    @AppStorage(RecoverySettings.familyNameKey) private var familyName = ""
    @AppStorage(RecoverySettings.familyPhoneKey) private var familyPhone = ""
    @AppStorage(RecoverySettings.familyFaceTimeKey) private var familyFaceTime = ""
    @AppStorage(RecoverySettings.entertainmentKey) private var entertainment = false
    @AppStorage(RecoverySettings.boardRowKey) private var boardRowID = 0
    @AppStorage("gus.recovery.button.talk.enabled") private var showTalk = true
    @AppStorage("gus.recovery.button.checkin.enabled") private var showCheckIn = true
    @State private var deleted = false

    var body: some View {
        Section {
            Toggle("Recovery Companion Mode (locked)", isOn: $enabled)
            Picker("Control level", selection: $controlLevel) {
                Text("Locked").tag("locked")
                Text("Permissive").tag("permissive")
                Text("Full control").tag("full")
            }
            Text("Third locked persona, for facility patients. Same Locked / Permissive / Full levels as Caretaker and Trainer; exit always shows, the shared PIN gates exit when set, 10-second hold failsafe. Home buttons (max 6): Talk with AI companion, Check in now, I need staff — call nurse, I feel unsafe (always shown, leads with get-staff-now / 911 words), Call/text family only when staff enable it below, Entertainment only when enabled.")
                .font(.caption).foregroundColor(.secondary)
            Text("Buttons staff allow (Caretaker parity): Talk and Check-in can be hidden; hidden buttons also leave the in-call pills. I need staff and I feel unsafe can never be hidden — they always show, home and in Talk.")
                .font(.caption).foregroundColor(.secondary)
            Toggle("Show Talk button", isOn: $showTalk)
            Toggle("Show Check in now button", isOn: $showCheckIn)
            Picker("Program type (staff only, never shown to patient)",
                   selection: $programType) {
                Text("General facility").tag("general")
                Text("Detox / withdrawal support").tag("detox")
                Text("Mental-health support").tag("mental-health")
                Text("Dual diagnosis support").tag("dual")
            }
            Text("Program type lives in Settings only. The patient screen never labels anyone by diagnosis — it just says Recovery Companion. Withdrawal can be a medical emergency: chest pain, seizure, hallucinations, severe shaking/sweating, confusion, self-harm or harm-to-others thoughts, or feeling unsafe all route to staff now / 911 in the app's words. No diagnosis, no detox or medical advice, no crisis counseling beyond calm grounding plus staff escalation.")
                .font(.caption).foregroundColor(.secondary)
            Picker("Check-in schedule", selection: $schedule) {
                Text("Daily").tag("daily")
                Text("Morning + evening").tag("twice")
                Text("Morning, afternoon, evening").tag("thrice")
            }
            Text("Check-in asks, in plain words: feeling, sleep, ate, medicine staff gave taken (never med advice), cravings/urges, shaking/sweating/nausea discomfort, anxiety or feeling people mean harm, want staff/family, and feeling safe. Concerning answers flag CONCERN on the staff board row; unsafe or severe answers open the get-staff-now screen immediately. Staff may see check-ins — the patient screen says so, no secrets from the care team.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Staff / nurse name (optional)", text: $staffName)
            TextField("Staff / nurse phone", text: $staffPhone)
                .keyboardType(.phonePad).autocorrectionDisabled()
            TextField("Staff / nurse FaceTime email (optional)", text: $staffFaceTime)
                .keyboardType(.emailAddress).autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Text("I need staff and the unsafe screen call this number (FaceTime email wins). With none set, the app says press the call button or call out, and 911 if no staff can come — it never pretends help was summoned.")
                .font(.caption).foregroundColor(.secondary)
            Toggle("Allow call/text family", isOn: $familyEnabled)
            if familyEnabled {
                TextField("Family name (optional)", text: $familyName)
                TextField("Family phone (for texts)", text: $familyPhone)
                    .keyboardType(.phonePad).autocorrectionDisabled()
                TextField("Family FaceTime email (optional)", text: $familyFaceTime)
                    .keyboardType(.emailAddress).autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            Toggle("Allow entertainment allowlist", isOn: $entertainment)
            Text("Entertainment reuses the Caretaker allowlist panels (domain-locked web views, big Back button). Off by default for this persona — staff decide.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Staff board row number (0 = none)", text: Binding(
                get: { boardRowID == 0 ? "" : String(boardRowID) },
                set: { boardRowID = Int($0.filter { $0.isNumber }) ?? 0 }))
                .keyboardType(.numberPad)
            Text("Check-ins and concern notes save on this device first, then post to this board/org row when connected, so staff see missed and concern flags. The end words say posted or saved-only honestly. Synthetic/demo only — no real patient data, no HIPAA claim, until a lawyer and BAA are in place.")
                .font(.caption).foregroundColor(.secondary)
            Button("Delete recovery check-ins and concern notes",
                   role: .destructive) {
                UserDefaults.standard.removeObject(
                    forKey: RecoverySettings.checkInsKey)
                UserDefaults.standard.removeObject(
                    forKey: RecoverySettings.concernsKey)
                deleted = true
            }
            if deleted {
                Text("Deleted on this device. Anything already posted to the staff board row stays there.")
                    .font(.caption).foregroundColor(.secondary)
            }
        } header: {
            Text("Recovery Companion")
        }
    }
}
