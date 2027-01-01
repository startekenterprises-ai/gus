import ShieldKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings: the core connection (transport — the address +
/// the Keychain-held token), the voice engine choice, and
/// sign-out. Deliberately small in the scaffold: everything
/// here is something the login flow or the call actually reads.
struct SettingsView: View {
    @ObservedObject var model: SessionModel
    @ObservedObject private var library = ModelLibrary.shared
    /// v0.69.0: the shelf's arrangement (PersonaShelf) and
    /// the created personas it arranges — observed so the
    /// Persona order list below moves the same beat a
    /// drag, a hide, or a create lands.
    @ObservedObject private var personaShelf = PersonaShelf.shared
    @ObservedObject private var customPersonas = CustomPersonaStore.shared
    @ObservedObject private var kokoro = KokoroRuntime.shared
    /// The voice audition's state (v0.33.0) — observed so
    /// a failed preview's words land under the voice list.
    @ObservedObject private var preview = VoicePreviewPlayer.shared
    @AppStorage("gus.board.enabled") private var boardEnabled = true
    @AppStorage("gus.defcon.level") private var defconLevel = 5
    @AppStorage("gus.board.wrapNotes") private var boardWrapNotes = true
    @AppStorage("gus.board.rowHeight") private var boardRowHeight = "compact"
    @AppStorage("gus.board.alwaysScrollbar") private var boardAlwaysScrollbar = true
    @AppStorage("gus.board.stickyFirstColumn") private var boardStickyFirstColumn = true
    @AppStorage("gus.board.columnPreset") private var boardColumnPreset = "readable"
    @AppStorage("gus.board.columnReset") private var boardColumnReset = ""
    /// v0.100.7 audit: Moves-button toggle lived only in the
    /// cheat sheet the button itself opens — off = no way back.
    @AppStorage("gus.avatar.showMovesButton") private var showMovesButton = true
    @State private var coreAddress = GUSSettings.baseURLString
    @State private var coreToken = GUSSettings.token
    @State private var engineKind: SpeechEngineKind = .preferred
    @State private var kokoroVoice: KokoroVoice = KokoroVoice.selected
    @State private var callMode: CallMode = CallMode.preferred
    @State private var demoPitch: Bool = LocalBrain.demoPitchEnabled
    /// v0.36.0: start-in-a-voice-call launch preference
    /// (StartInCall) — read once per cold launch by
    /// RootView; written here.
    @State private var startInCall: Bool = StartInCall.enabled
    /// v0.41.0: the call input mode (CallInputMode) —
    /// CallSession reads it once per call, in startCall;
    /// written here.
    @State private var callInputMode: CallInputMode = CallInputMode.preferred
    /// v0.91.6: the auto hang-up pick (AutoHangUp) —
    /// CallSession reads it once per on-device call, in
    /// startCall; written here.
    @State private var autoHangUp: AutoHangUp = AutoHangUp.preferred
    /// v0.42.0: the playback speed (KokoroSpeed) —
    /// read by KokoroRuntime at every synthesis, so
    /// this picker writes the preference and nothing
    /// else holds a copy.
    @State private var kokoroSpeed: Double = KokoroSpeed.selected
    /// v0.48.0: the on-device vision kill switch
    /// (VisionSettings) — read once when Settings opens,
    /// written on change; Chat's routing reads the setting
    /// itself at every photo turn.
    @State private var onDeviceVision: Bool = VisionSettings.enabled
    @State private var autoVisionOnCall: Bool = VisionSettings.autoStartOnCall
    /// v0.66.0: the Live Vision quality pick
    /// (WatchQuality) — read once when Settings opens,
    /// written on change; the call screen's own control
    /// writes the same preference, and the look loop
    /// reads it fresh at every look.
    @State private var watchQuality: WatchQuality = WatchQuality.current
    @State private var personaText: String = LocalBrain.customPrompt ?? ""
    @State private var stockAvatar: String = UserDefaults.standard.string(forKey: "gus.avatar.stock") ?? "boy"
    @State private var vrmAvatar: Bool = UserDefaults.standard.bool(forKey: "gus.avatar.vrm3d")
    /// v0.87.0: the imported 3D avatar — observed so the
    /// state line, problem note, and Remove button track
    /// the store; the picker flag and its error ride here.
    @ObservedObject private var customAvatar = CustomAvatarStore.shared
    @State private var customAvatarPicker = false
    @State private var customAvatarError: String?
    /// v0.94.0: the Avatar Creator sheet.
    @State private var avatarCreatorPresented = false
    /// v0.83.0: no-avatar mode — hide the avatar in
    /// calls (portrait and 3D alike) and the camera
    /// takes the stage. Same key discipline as the
    /// stock pair and the 3D switch; the call screen's
    /// control bar and stage tap cycle write it too.
    @State private var avatarHidden: Bool = UserDefaults.standard.bool(forKey: "gus.avatar.hidden")
    /// v0.84.0: hide the call transcript panel — the
    /// stage/camera takes the room. The words still land
    /// in the text chat; this folds only the call
    /// screen's copy. The call screen's control bar and
    /// the panel's minimize button write the same key.
    @State private var transcriptHidden: Bool = UserDefaults.standard.bool(forKey: "gus.transcript.hidden")
    /// Capture flash (v0.86.0): default ON.
    @State private var captureFlash: Bool = VisionMode.captureFlashEnabled
    @State private var shieldEnabled: Bool = ShieldSettings.enabled
    @State private var shieldPosture: ShieldPosture = ShieldSettings.posture
    /// v0.34.0: the delete-history confirm, and the line
    /// that says it landed.
    @State private var confirmDeleteHistory = false
    @State private var historyDeleted = false
    /// v0.59.0: the restore-all confirm, and the line
    /// that says it landed.
    @State private var confirmRestoreAll = false
    @State private var settingsRestored = false
    /// v0.69.0: the restore-the-shelf confirm, and the
    /// line that says it landed. A separate state from
    /// Restore all settings above: that one governs the
    /// per-persona voice/brain/answer-style keys, this
    /// one the shelf's order and hidden list only.
    @State private var confirmRestoreShelf = false
    @State private var shelfRestored = false
    /// Settings search (v0.92.19, Glenn: crowded —
    /// mimic the Mac shelves and make them findable).
    /// Shelves: Protection / Brain & Models /
    /// Communications / Voice / Devices & Data /
    /// General. Searching filters whole shelves by
    /// keyword; empty search shows everything.
    @State private var settingsQuery = ""
    /// Locked personas pull-downs (v0.100.54, Glenn):
    /// each persona minimized by default, one open
    /// at a time — no more long scroll.
    @State private var expandedLockedPersona: String? = nil
    @AppStorage("gus.call.tones") private var callTones = true
    /// Save/Done (v0.92.20, Glenn): Edit is gone —
    /// changes were always live — and a Save button
    /// gives the confidence tap on the way out.
    @Environment(\.dismiss) private var dismiss
    private var bundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }


    /// v0.93.6 (Glenn): Settings is a popup of 100%
    /// collapsed rooms — the main list is section rows
    /// only (icon + name + chevron, Muse's pattern),
    /// search pinned on the main list filters rooms,
    /// each room carries its own search, and an X
    /// top-right closes. No Save button: every change
    /// applies as made, connection fields included
    /// (written on change, refreshed on close).
    private struct Room: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let keywords: String
    }

    private var rooms: [Room] {
        [
            // v0.93.6 (Glenn): Muse's ordering leads —
            // Connectors first, then the GUS rooms, then
            // Browser / Computer use / File system /
            // Wallet / Secure store / Data controls.
            Room(id: "connectors", title: "Connectors",
                 symbol: "powerplug",
                 keywords: "connectors connected available gmail microsoft onedrive sharepoint outlook copilot calendar telegram twilio productivity messaging ai agents"),
            Room(id: "orchestration", title: "AI Agents Orchestration",
                 symbol: "point.3.connected.trianglepath.dotted",
                 keywords: "ai agents orchestration governance control tower owner permissions receipts workflows n8n muse dots grokbot hermes openclaw cowork shield"),
            Room(id: "communications", title: "Communications",
                 symbol: "antenna.radiowaves.left.and.right",
                 keywords: "communications connection core mode call hang token tailscale input"),
            Room(id: "caretaker", title: "Locked personas",
                 symbol: "lock.circle",
                 keywords: "locked personas caretaker elderly companion ipad guided access family check-in medicines wellness senior personal trainer workout exercise fitness plan"),
            Room(id: "personas", title: "Personas",
                 symbol: "person.2",
                 keywords: "personas starters prompt order shelf hide general personal trainer workout fitness exercise wellness goals check-in caretaker"),
            Room(id: "voice", title: "Voice & Avatar",
                 symbol: "waveform",
                 keywords: "voice kokoro avatar face tones speed call transcript"),
            Room(id: "brains", title: "Brains",
                 symbol: "brain",
                 keywords: "brain models download vision smarter uncensored everyday advanced storage"),
            Room(id: "protection", title: "Protection",
                 symbol: "shield",
                 keywords: "protection shield security delete history data"),
            Room(id: "watch", title: "Watch",
                 symbol: "applewatch",
                 keywords: "watch face board song image devices"),
            Room(id: "browser", title: "Browser",
                 symbol: "globe",
                 keywords: "browser web internet browse pages shield"),
            Room(id: "computerUse", title: "Computer use",
                 symbol: "desktopcomputer",
                 keywords: "computer use screen observation mac drive apps"),
            Room(id: "fileSystem", title: "File system access",
                 symbol: "folder.badge.gearshape",
                 keywords: "file system access files folders work directories jail"),
            Room(id: "wallet", title: "Wallet",
                 symbol: "wallet.pass",
                 keywords: "wallet spend budget caps money governor"),
            Room(id: "secureStore", title: "Secure credentials store",
                 symbol: "key",
                 keywords: "secure credentials store vault keychain token keys secrets"),
            Room(id: "dataControls", title: "Data controls",
                 symbol: "folder",
                 keywords: "data controls delete history export restore privacy"),
            Room(id: "selfTest", title: "Self-Test & Demos",
                 symbol: "checkmark.circle",
                 keywords: "self test qa demo demos debug check health diagnostics record marketing presenter presentation sales pitch teleprompter automation morning brief calendar reminders tiktok clip"),
            Room(id: "general", title: "General",
                 symbol: "gearshape",
                 keywords: "general sign out account restore reset about version build google cloud identity tenant role jwt"),
        ]
    }

    private var visibleRooms: [Room] {
        let query = settingsQuery
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return rooms }
        return rooms.filter {
            $0.title.lowercased().contains(query)
                || $0.keywords.contains(query)
        }
    }

    private func roomMatches(_ query: String, _ keywords: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || keywords.contains(q)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("GUS v\(bundleVersion)", systemImage: "checkmark.seal")
                        .font(.callout).fontWeight(.semibold)
                    Text("Changes apply as you make them — tap a section to open it.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Section {
                    ForEach(visibleRooms) { room in
                        NavigationLink {
                            roomDestination(room.id)
                        } label: {
                            Label(room.title, systemImage: room.symbol)
                                .padding(.vertical, 6)
                        }
                    }
                    if visibleRooms.isEmpty {
                        Text("No settings match \"\(settingsQuery)\". Try a plainer word — brain, voice, watch.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $settingsQuery,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search settings — brain, voice, watch…")
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        GUSSettings.baseURLString = coreAddress
                        GUSSettings.token = coreToken
                        Task { await model.refresh() }
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .accessibilityLabel("Close settings")
                }
            }
            .onAppear {
                personaText = LocalBrain.customPrompt ?? ""
                kokoroVoice = KokoroVoice.selected
                shieldEnabled = ShieldSettings.enabled
                shieldPosture = ShieldSettings.posture
            }
        }
    }

    @ViewBuilder
    private func roomDestination(_ id: String) -> some View {
        switch id {
        case "connectors":
            SettingsRoom(title: "Connectors") { query in
                connectorsSection(query)
            }
        case "orchestration":
            SettingsRoom(title: "AI Agents Orchestration") { query in
                orchestrationSection(query)
            }
        case "browser":
            SettingsRoom(title: "Browser") { query in
                browserSection(query)
            }
        case "computerUse":
            SettingsRoom(title: "Computer use") { query in
                computerUseSection(query)
            }
        case "fileSystem":
            SettingsRoom(title: "File system access") { query in
                fileSystemSection(query)
            }
        case "wallet":
            SettingsRoom(title: "Wallet") { query in
                walletSection(query)
            }
        case "secureStore":
            SettingsRoom(title: "Secure credentials store") { query in
                secureStoreSection(query)
            }
        case "dataControls":
            SettingsRoom(title: "Data controls") { query in
                dataControlsSection(query)
            }
        case "communications":
            SettingsRoom(title: "Communications") { query in
                communicationsSection(query)
            }
        case "caretaker":
            SettingsRoom(title: "Locked personas") { _ in
                Section {
                    Text("Tap a persona to open its settings. One opens at a time; the rest stay minimized.")
                        .font(.caption).foregroundColor(.secondary)
                    DisclosureGroup(isExpanded: lockedPersonaBinding("caretaker")) {
                        CaretakerSettingsSection()
                    } label: {
                        Label("Caretaker", systemImage: "heart.circle")
                            .font(.headline)
                    }
                    DisclosureGroup(isExpanded: lockedPersonaBinding("trainer")) {
                        TrainerSettingsSection()
                    } label: {
                        Label("Personal Trainer", systemImage: "figure.run")
                            .font(.headline)
                    }
                    DisclosureGroup(isExpanded: lockedPersonaBinding("recovery")) {
                        RecoverySettingsSection()
                    } label: {
                        Label("Recovery Companion", systemImage: "cross.circle")
                            .font(.headline)
                    }
                }
            }
        case "personas":
            SettingsRoom(title: "Personas") { query in
                personaStartersSection(query)
                personaOrderSection(query)
            }
        case "voice":
            SettingsRoom(title: "Voice & Avatar") { query in
                voiceSection(query)
            }
        case "brains":
            SettingsRoom(title: "Brains") { query in
                brainsSection(query)
            }
        case "protection":
            SettingsRoom(title: "Protection") { query in
                protectionSection(query)
            }
        case "watch":
            SettingsRoom(title: "Watch") { query in
                watchSection(query)
            }
        case "selfTest":
            SettingsRoom(title: "Self-Test & Demos") { _ in
                SelfTestView()
            }
        default:
            SettingsRoom(title: "General") { query in
                accountSection(query)
                aboutSection(query)
            }
        }
    }

    private func lockedPersonaBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { expandedLockedPersona == id },
            set: { expandedLockedPersona = $0 ? id : nil })
    }

    @ViewBuilder
    private func communicationsSection(_ query: String) -> some View {
                Section {
                    TextField("Core address", text: $coreAddress)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: coreAddress) { newValue in
                            GUSSettings.baseURLString = newValue
                        }
                    SecureField("Panel token", text: $coreToken)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: coreToken) { newValue in
                            GUSSettings.token = newValue
                        }
                    Text("Connection changes apply as you type them; closing Settings refreshes the connection. The token lives in this iPhone's Keychain — never in defaults, source, or logs.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("The Mac's Tailscale address is the reliable route (e.g. https://your-mac.<tailnet>:8731); the token is ~/.gus/state/panel-token on the Mac. Never expose the panel to the open internet.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Picker("Call brain", selection: $callMode) {
                        ForEach(CallMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .onChange(of: callMode) { newValue in
                        CallMode.preferred = newValue
                    }
                    // v0.20.0: the Gmail demo's pitch is a
                    // mode now, not the brain's only prompt —
                    // the general-purpose prompt is the default
                    // (LocalBrain.activePrompt). The brain
                    // reads the choice when it loads, and the
                    // call and chat each load it once per app
                    // run, so the footer says when it lands.
                    Toggle("Gmail demo pitch", isOn: $demoPitch)
                        .onChange(of: demoPitch) { newValue in
                            LocalBrain.demoPitchEnabled = newValue
                        }
                    Text("On: the on-device brain introduces itself with the Gmail cleanup pitch. Off: a general-purpose assistant.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.36.0: start in a voice call — the
                    // launch preference RootView reads once
                    // per cold launch (StartInCall). Plain
                    // copy, one promise: opening the app
                    // fresh starts a call; coming back to an
                    // already-open app never does.
                    Toggle("Start in a voice call", isOn: $startInCall)
                        .onChange(of: startInCall) { newValue in
                            StartInCall.enabled = newValue
                        }
                    Text("On, opening GUS fresh starts a voice call right away, so GUS can say hello first. Coming back to the app later never re-starts a call.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.100.1 (Glenn): auto-start call and
                    // auto-start Watching in ONE home,
                    // side by side here — no second copy
                    // in the call screen or Brain & Models.
                    Toggle("Start Vision automatically on calls", isOn: $autoVisionOnCall)
                        .onChange(of: autoVisionOnCall) { newValue in
                            VisionSettings.autoStartOnCall = newValue
                        }
                    Text("On: Watching starts itself the moment a voice call goes live, so GUS can see right away. Off: Vision starts only when you tap it. Either way the camera runs only during the call, and frames aren't saved.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.41.0: the call's input mode —
                    // Claude's framing (Glenn's screenshots,
                    // 2026-11-27): hands free, or push to
                    // talk, where the call screen's hold
                    // button is the only door a turn takes.
                    // CallSession reads the preference once
                    // per call, so the caption's rule is the
                    // demo pitch's rule: next call, never
                    // mid-call.
                    Picker("Input mode", selection: $callInputMode) {
                        ForEach(CallInputMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .onChange(of: callInputMode) { newValue in
                        CallInputMode.preferred = newValue
                    }
                    Text("Hands free is best for quiet environments — GUS answers when you pause. Push to talk: hold to speak, release to send, so a pause mid-sentence never sends early. Takes effect on your next call.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.91.6: auto hang-up — how long silence
                    // may last before an on-device call ends
                    // itself. Off keeps the call open with no
                    // limit (an on-device brain costs no
                    // tokens; the mic and battery are the
                    // price). Core calls run under the Mac's
                    // Settings → Voice pick instead, and Dog
                    // Companion never auto-ends.
                    Picker("Auto hang-up", selection: $autoHangUp) {
                        ForEach(AutoHangUp.allCases) { pick in
                            Text(pick.displayName).tag(pick)
                        }
                    }
                    .onChange(of: autoHangUp) { newValue in
                        AutoHangUp.preferred = newValue
                    }
                    Text(autoHangUp == .off
                         ? "Off: an on-device call stays open through silence until you end it — the microphone stays live and the call keeps using battery. Core calls use the Mac's Auto hang-up pick (Settings → Voice there); Dog Companion sessions never auto-end."
                         : "GUS ends an on-device call after that much silence — a live mic doesn't stay open on a quiet room. Off keeps it open with no limit, handy since an on-device brain costs no tokens. Core calls use the Mac's Auto hang-up pick (Settings → Voice there); Dog Companion sessions never auto-end. Takes effect on your next call.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    shelfHeader("Communications — connection & mode", "antenna.radiowaves.left.and.right")
                } footer: {
                    Text("On-device is the default: the call's brain and voice run on this iPhone and work with no network at all. Core mode hands the call to your GUS core — the workshop, with tools and the big model — exactly as before.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "communications connection core mode call hang token tailscale")))
    }

    @ViewBuilder
    private func personaStartersSection(_ query: String) -> some View {
                // v0.22.0: persona starters — beginnings, not
                // locks. A starter fills the prompt field; the
                // field stays editable and whatever it holds is
                // what the brain loads with (LocalBrain's
                // customPrompt, read at brain load like the
                // demo-pitch choice). The shelf's order is
                // Glenn's: Gus first, the Devil last (the
                // roster consolidated to six in v0.32.0).
                Section {
                    ForEach(LocalBrain.personaStarters) { starter in
                        Button {
                            // The persona's CURRENT words
                            // (v0.44.0): its saved edit when
                            // one stands, else the shipped
                            // prompt — so tapping an edited
                            // starter here fills the field
                            // with the words it actually
                            // speaks with, and its identity
                            // (face, voice, memory) survives
                            // the tap instead of dissolving
                            // into the anonymous Custom state.
                            personaText = starter.effectivePrompt
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(starter.name)
                                    .foregroundColor(.primary)
                                Text(starter.blurb)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    TextEditor(text: $personaText)
                        .frame(minHeight: 110)
                        .onChange(of: personaText) { newValue in
                            LocalBrain.customPrompt = newValue
                        }
                    if !personaText.isEmpty {
                        Button("Use Gus instead") {
                            personaText = LocalBrain.personaStarters
                                .first { $0.id == "gus" }?.effectivePrompt ?? ""
                        }
                    }
                } header: {
                    shelfHeader("General — persona starters", "person.2")
                } footer: {
                    Text("Tap a starter to fill the prompt, then make the words your own — nothing here is locked or hidden. Empty settles back on Gus, the default assistant. A change lands with your next message or call — the brain reloads in this same app run; while the Gmail demo pitch above is on, it wins. To switch persona, voice, and face together in one tap, tap the avatar in Chat.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general persona starters prompt")))
    }

    @ViewBuilder
    private func personaOrderSection(_ query: String) -> some View {
                // v0.69.0: the shelf, arranged — the
                // operator's own order for the picker, and
                // the soft delete (PersonaShelf): a swipe
                // hides a persona, nothing is destroyed,
                // and the Hidden group at the section's
                // foot brings anyone back. Gus can't be
                // hidden — he is the fallback the pick
                // settles on. The restore here governs
                // order and hiding ONLY; the per-persona
                // voice/brain/answer-style restore is the
                // separate "Restore all settings" below.
                Section {
                    // No Edit mode (v0.92.20, Glenn):
                    // up/down arrows arrange, the eye
                    // hides — every change live, the
                    // same moveVisible record the
                    // picker writes.
                    ForEach(Array(personaShelf.visibleShelf.enumerated()),
                            id: \.element.id) { index, starter in
                        HStack {
                            Text(starter.name)
                            Spacer()
                            Button {
                                personaShelf.moveVisible(
                                    fromOffsets: IndexSet(integer: index),
                                    toOffset: index - 1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .accessibilityLabel("Move \(starter.name) up")
                            Button {
                                personaShelf.moveVisible(
                                    fromOffsets: IndexSet(integer: index),
                                    toOffset: index + 2)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == personaShelf.visibleShelf.count - 1)
                            .accessibilityLabel("Move \(starter.name) down")
                            if starter.id != "gus" {
                                Button {
                                    personaShelf.hide(id: starter.id)
                                } label: {
                                    Image(systemName: "eye.slash")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Hide \(starter.name)")
                            }
                        }
                    }
                    if !personaShelf.hiddenShelf.isEmpty {
                        Text("Hidden")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                        ForEach(personaShelf.hiddenShelf) { starter in
                            HStack {
                                Text(starter.name)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button("Bring back") {
                                    personaShelf.unhide(id: starter.id)
                                }
                                .font(.callout)
                            }
                        }
                    }
                    Button(role: .destructive) {
                        confirmRestoreShelf = true
                    } label: {
                        Text("Restore default personas")
                    }
                    if shelfRestored {
                        Text("Restored — the shelf is back to its shipped order, with everyone on it.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } header: {
                    shelfHeader("General — persona order", "list.number")
                } footer: {
                    Text("Use the arrows to arrange the shelf the picker shows; the eye hides a persona — hiding keeps its words and memories, and anyone hidden can be brought back above. Gus always stays: he is the fallback. Restore default personas undoes the order and the hiding, and nothing else. Every change saves the moment you make it.")
                }
                .confirmationDialog(
                    "Restore default personas?",
                    isPresented: $confirmRestoreShelf
                ) {
                    Button("Restore the shipped shelf", role: .destructive) {
                        personaShelf.restoreDefaults()
                        shelfRestored = true
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The shelf goes back to its shipped order and every hidden persona returns. Your own personas, their words, and every other setting are not touched.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general persona order shelf hide")))
    }

    @ViewBuilder
    private func voiceSection(_ query: String) -> some View {
                Section {
                    // v0.91.2 (voice clarity): this section
                    // is the DEFAULT voice — main GUS's own
                    // voice, and the fallback for any
                    // persona without a voice of its own.
                    // Personas carry their own voices
                    // (shipped, or your pick in the Personas
                    // tab) and use those instead; who
                    // overrides, and with what, is listed
                    // below. Every catalog voice is
                    // on-device Kokoro; the only external
                    // option is Studio Voice, not set up
                    // yet, and picking it still speaks with
                    // Kokoro until it is.
                    Toggle("Call tones", isOn: $callTones)
                    Text("Communicator chirp when a voice call opens, closing chirp when it ends — same on Watch and Mac. Watch silent? Media volume is separate from the crown: raise it in Watch Settings → Sounds & Haptics.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("This is the default voice — GUS's own voice, and the fallback for a persona without a voice of its own. Each persona below carries its own voice and uses that instead; change a persona's voice inside the Personas picker (tap the avatar in Chat), not here.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Default now: \(kokoroVoice.displayName) · On-device Kokoro · this iPhone")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Picker("Voice source", selection: $engineKind) {
                        ForEach(SpeechEngineKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .onChange(of: engineKind) { newValue in
                        SpeechEngineKind.preferred = newValue
                    }
                    // v0.23.0: the simple level shows three
                    // curated voices — Heart, Emma (British),
                    // and Michael (male) — with the full set
                    // of eight under the disclosure below,
                    // both levels bound to the same saved
                    // pick (gus.voice.kokoroVoice, untouched
                    // by the restructure: a pick made from
                    // the full list rides along in the simple
                    // level rather than being reset).
                    // v0.33.0: the pickers became rows, so
                    // every voice carries its audition button
                    // (VoiceChoiceRow) — hear a few words in
                    // a voice before picking it, instead of
                    // learning how it sounds mid-call. Tapping
                    // a row is the pick, exactly as the
                    // pickers' selection was.
                    // Preview state above the rows
                    // (v0.91.2), where the tap happened —
                    // through v0.91.1 a failure printed
                    // under the All voices disclosure,
                    // off-screen, so the Hear button
                    // looked dead.
                    if let status = preview.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let error = preview.lastError {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                    // v0.94.1 (Glenn's screenshot): the
                    // curated voices collapse into a
                    // pull-down — current voice + Hear
                    // stay visible, the rest fold away.
                    // All voices below keeps the full
                    // rows with auditions.
                    HStack(spacing: 10) {
                        Menu {
                            ForEach(KokoroVoice.simpleOptions(
                                current: kokoroVoice)) { voice in
                                Button {
                                    kokoroVoice = voice
                                    KokoroVoice.selected = voice
                                } label: {
                                    if kokoroVoice == voice {
                                        Label(voice.displayName,
                                              systemImage: "checkmark")
                                    } else {
                                        Text(voice.displayName)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text(kokoroVoice.displayName)
                                        .foregroundColor(.primary)
                                    Text("\(kokoroVoice.sourceLabel) · default voice")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .accessibilityLabel(
                            "Default voice — now \(kokoroVoice.displayName). Tap to choose another.")
                        Spacer()
                        VoicePreviewButton(
                            voice: kokoroVoice,
                            line: voicePreviewLine(kokoroVoice))
                    }
                    DisclosureGroup("All voices") {
                        ForEach(KokoroVoice.all) { voice in
                            VoiceChoiceRow(
                                voice: voice,
                                selected: kokoroVoice == voice,
                                previewLine: voicePreviewLine(voice),
                                badge: kokoroVoice == voice ? "default voice" : nil
                            ) {
                                kokoroVoice = voice
                                KokoroVoice.selected = voice
                            }
                        }
                    }
                    // v0.42.0: the speed pick (KokoroSpeed),
                    // beside the voice it modifies — one
                    // global listener preference, applying
                    // to calls and previews alike.
                    Picker("Speed", selection: $kokoroSpeed) {
                        ForEach(KokoroSpeed.steps, id: \.self) { step in
                            Text(KokoroSpeed.displayName(for: step)).tag(step)
                        }
                    }
                    .onChange(of: kokoroSpeed) { newValue in
                        KokoroSpeed.selected = newValue
                    }
                    // Who overrides the default (v0.91.2):
                    // every persona with a voice of its
                    // own, named with that voice and
                    // whether it is your pick or the
                    // shipped one. Read fresh from the
                    // assignment store on every render, so
                    // a pick made in the Personas picker (tap the avatar in Chat) is
                    // the pick listed here; nothing here
                    // changes any assignment.
                    DisclosureGroup("Personas with their own voice") {
                        ForEach(LocalBrain.allPersonas) { starter in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(starter.name) — \(KokoroVoice.displayName(for: starter.assignedVoiceID))")
                                Text("On-device Kokoro · \(PersonaVoiceAssignment.voiceID(forPersona: starter.id) != nil ? "your pick" : "shipped voice")")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text("Change any of these in the Personas picker (tap the avatar in Chat) — open the persona and use its voice card. A persona with no voice of its own would use the default above.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    // v0.20.0: the stock avatar pair — the
                    // face on the call screen, riding in the
                    // Voice section since v0.50.0 (Muse's
                    // "Voice & avatar" grouping). The pick
                    // is the same UserDefaults key the Mac's
                    // Identity tab writes (gus.avatar.stock),
                    // so the pair reads the same on both; the
                    // boy is the default.
                    Picker("Stock avatar", selection: $stockAvatar) {
                        Text("Boy").tag("boy")
                        Text("Girl").tag("girl")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: stockAvatar) { newValue in
                        UserDefaults.standard.set(newValue, forKey: "gus.avatar.stock")
                    }
                    Text("The face on the call screen — the bundled pair. The Mac keeps the same choice over the same key.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.76.0: the VRM spike's switch — one
                    // sample 3D character stands in for Gus
                    // (the boy face) on the call screen, so
                    // the 3D look can be judged against the
                    // photo face in the same build. The pick
                    // rides the same UserDefaults discipline
                    // as the stock pair.
                    Toggle("3D avatar (experimental)", isOn: $vrmAvatar)
                        .onChange(of: vrmAvatar) { newValue in
                            UserDefaults.standard.set(newValue, forKey: "gus.avatar.vrm3d")
                        }
                    // v0.94.0: Avatar Creator Tier 1 —
                    // make your own avatar on this iPhone
                    // from fully original StarTek meshes:
                    // no cloud, no account, no license
                    // strings, yours to use commercially.
                    // It lands through the same custom-
                    // avatar door as an imported .vrm.
                    Button("Create my avatar…") {
                        avatarCreatorPresented = true
                    }
                    .sheet(isPresented: $avatarCreatorPresented) {
                        AvatarCreatorView()
                    }
                    Text("Presets and sliders, previewed on the real stage. Made on this iPhone — nothing uploaded, and the avatar is yours, commercially too.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.87.0: bring your own 3D avatar —
                    // import a .vrm (Avaturn, VRoid Studio)
                    // from Files; it stands on the call
                    // stage for every persona until removed.
                    // The copy lives in the app container
                    // and never leaves this iPhone. Same
                    // door the Mac's Identity tab offers.
                    Button(customAvatar.fileSize == nil
                           ? "Use my own avatar (.vrm)…"
                           : "Replace my avatar (.vrm)…") {
                        customAvatarPicker = true
                    }
                    .fileImporter(
                        isPresented: $customAvatarPicker,
                        // .vrm has no system type, and Files
                        // greys out what it cannot name — so
                        // accept generic data too and let
                        // the store's validation refuse
                        // anything that is not a VRM, in
                        // plain words.
                        allowedContentTypes: [
                            UTType(filenameExtension: "vrm") ?? .data,
                            .data,
                        ],
                        allowsMultipleSelection: false
                    ) { result in
                        switch result {
                        case .success(let urls):
                            if let url = urls.first {
                                customAvatarError =
                                    customAvatar.importModel(from: url)
                                if customAvatarError == nil {
                                    vrmAvatar = true
                                    // v0.94.2: imports join
                                    // the library too, and
                                    // become the default.
                                    if let data = try? Data(
                                        contentsOf:
                                            CustomAvatarStore.fileURL) {
                                        let added =
                                            AvatarLibraryStore.shared
                                                .add(data: data,
                                                     name: "Imported avatar")
                                        if let entry = added.entry {
                                            AvatarLibraryStore.shared
                                                .setDefault(entry.id)
                                        }
                                    }
                                }
                            }
                        case .failure:
                            customAvatarError =
                                "That file couldn't be picked — try again from Files."
                        }
                    }
                    AvatarLibrarySection()
                    if customAvatar.isActive, let size = customAvatar.fileSize {
                        Text("Your own avatar is on stage for Gus, head-and-shoulders on phone and Watch; if it looks soft or cropped, re-import a higher-resolution .vrm and open a call once at Upper body framing to refresh the Watch portrait.  every other persona wears its own portrait (\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))\(customAvatar.importedAt.map { ", imported \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "")). It stays on this iPhone; the stock pair returns when you remove it.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Button("Remove my avatar", role: .destructive) {
                            customAvatar.removeModel()
                            customAvatarError = nil
                        }
                    } else if customAvatar.fileSize != nil {
                        Button("Remove my avatar", role: .destructive) {
                            customAvatar.removeModel()
                            customAvatarError = nil
                        }
                    }
                    if let problem = customAvatarError ?? customAvatar.problem {
                        Text(problem)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    // v0.83.0: no-avatar mode — for when
                    // the picture matters more than the
                    // face: the camera maximizes to the
                    // whole stage, controls floating
                    // over it, and a Show avatar pill on
                    // the call screen brings him back.
                    Toggle("Hide avatar in calls", isOn: $avatarHidden)
                        .onChange(of: avatarHidden) { newValue in
                            UserDefaults.standard.set(newValue, forKey: "gus.avatar.hidden")
                        }
                    Text("With the avatar hidden, Vision's camera goes edge to edge — the whole screen, with flip, torch, and every control floating over the picture. Tapping the avatar smaller and smaller on the call screen reaches the same place; the Show avatar pill brings him back.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.84.0: hide transcript — fold the
                    // call screen's transcript panel so the
                    // stage/camera gets the room.
                    Toggle("Hide transcript in calls", isOn: $transcriptHidden)
                        .onChange(of: transcriptHidden) { newValue in
                            UserDefaults.standard.set(newValue, forKey: "gus.transcript.hidden")
                        }
                    Text("The call screen's transcript panel folds away and the stage takes the room. What you discuss still lands in your text chat either way — this only folds the copy on the call screen. The panel's minimize button and the control bar write the same switch.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.86.0: capture flash — the camera
                    // border pulses each time Watching
                    // grabs a snapshot for analysis, so
                    // you always know what frame was taken
                    // (frames are never saved).
                    Toggle("Flash border on Watching snapshots", isOn: $captureFlash)
                        .onChange(of: captureFlash) { newValue in
                            VisionMode.captureFlashEnabled = newValue
                        }
                    Text("While Watching, the camera window's border pulses briefly each time a snapshot is grabbed to be analyzed — like a camera shutter blink. Frames aren't saved; this just shows you the moment one was taken.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Two shared 3D characters stand in for everyone on a call — Seed-san for the male personas, a sample character for the female — with real lip shapes from the speech itself, blinking, and a wave, spin, bow, or nod when asked. Portraits stay the personas' pictures everywhere else, and turning this off goes straight back to them. Models: Seed-san © VirtualCast, Inc.; sample model © pixiv Inc. — both under the VRM Public License 1.0.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } header: {
                    shelfHeader("Voice", "waveform")
                } footer: {
                    Text("Kokoro is GUS's voice — on-device, running on this iPhone, preparing itself automatically when the app opens. There is no system voice and no external voice behind it; Studio Voice is a future external cloud opt-in, not set up yet, and until it is Kokoro speaks either way. The pick above is the default: GUS's own voice, and the fallback for a persona without a voice of its own. Personas with their own voice (listed above) use theirs — set those in the Personas picker (tap the avatar in Chat). The default voice sits in a pull-down; the full set is under All voices. The Hear button beside a voice speaks a few words in it, so you can choose by ear — a first listen may take a moment while that voice is fetched, and the line above the list says what it is doing. Speed sets how fast GUS talks — on calls and in these previews alike — and a change lands on the next sentence, even mid-call.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "voice kokoro avatar face tones speed call")))
    }

    @ViewBuilder
    private func brainsSection(_ query: String) -> some View {
                Section {
                    // v0.90.8: the Basics lineup — four
                    // cards and nothing else to figure out.
                    // Everyday (chats and sees; the shipped
                    // default), Smarter vision and Smarter
                    // uncensored vision (the bigger 8B
                    // seeing brains, downloadable since
                    // v0.92.11 where the phone can hold
                    // them), Smartest (text only). Each
                    // downloadable card IS its manifest
                    // entry, so its state — downloaded or
                    // not, in use by whom, size on disk —
                    // is the library's state, never a
                    // second record. Everything else — the
                    // older brains, what's on the phone,
                    // the Hugging Face search for any model
                    // at all — lives one level down under
                    // Advanced — download other models.
                    // One brain truth (v0.100.13): the
                    // three facts, labeled the same as
                    // the call bar and the picker.
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ActiveBrain.runningNowLine)
                            .font(.callout).fontWeight(.semibold)
                        Text("Next turn for \(LocalBrain.activeStarter?.name ?? "GUS"): \(ActiveBrain.displayName(ActiveBrain.nextTurnEntry()))\(LocalBrain.activeStarter.flatMap { PersonaBrainAssignment.brainID(forPersona: $0.id) } != nil ? " (persona override)" : " (default)")")
                            .font(.caption).foregroundColor(.secondary)
                        Text("Default brain (personas without an override): \(ActiveBrain.displayName(ActiveBrain.defaultEntry()))")
                            .font(.caption).foregroundColor(.secondary)
                        Text("Switching in a call or chat changes this persona's brain for the next turn. Make default below changes the fallback for everyone else.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Text("Recommended — all three can see")
                        .font(.headline)
                    // v0.94.4: tier lineup — Pro Max-class
                    // memory gets the 4B as Everyday.
                    if GUSModelManifest
                        .isHighMemoryTierOnThisDevice {
                        Text("This iPhone has the memory for bigger brains, so Everyday here is the 4B and Smarter is the bigger 8B seeing brain — slower and warmer, your call. Everything else stays under Advanced.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    ForEach(GUSModelManifest
                        .basicsEntriesOnThisDevice,
                        id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                    NavigationLink("Advanced — download other models") {
                        BrainManagerView()
                    }
                    // v0.48.0: the vision kill switch. On,
                    // the vision brain (when it's the active
                    // brain) can look at photos attached in a
                    // chat; off, photo messages get the plain
                    // can't-see note even with that brain
                    // active. The caption carries the privacy
                    // fact that is the feature's whole point.
                    Toggle("On-device vision", isOn: $onDeviceVision)
                        .onChange(of: onDeviceVision) { newValue in
                            VisionSettings.enabled = newValue
                        }
                    Text("On: a persona whose brain can see — Everyday vision, Smarter vision, or Smarter uncensored vision — looks at photos you attach in a chat, right here on this iPhone; the photo never leaves it. Off: attached photos get a note saying the brain can't see pictures.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    // v0.66.0: the Vision quality pick,
                    // mirrored with the call screen's own
                    // control — one preference, two doors.
                    // (v0.80.0: the feature's name is Vision
                    // now — one word, here as everywhere.)
                    Picker("Vision quality", selection: $watchQuality) {
                        ForEach(WatchQuality.allCases) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: watchQuality) { newValue in
                        WatchQuality.current = newValue
                    }
                    Text("How carefully GUS looks while Vision is on during an on-device call. Quick: faster looks, less detail. Balanced: the standard look. Detailed: slower looks that take in more of the scene. The same pick sits in the call screen while you're watching.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    kokoroRow
                } header: {
                    shelfHeader("Brain & Models", "brain")
                } footer: {
                    Text("Three recommended brains, and all three can see: Everyday vision is the default for almost everything, Smarter vision thinks harder, and Smarter uncensored vision is the least filtered. Every other brain — including the text-only Smartest — lives under Advanced. Brains download once, are checked before use, and stay on this iPhone — switching between downloaded brains is instant and never downloads again, and a switch lands with your next message or call. Advanced — download other models holds Downloaded brains (every brain on this iPhone, the space each one uses, and Delete), the brains not downloaded yet, and the search for any model at all. Everyday vision always stays; every other brain can be deleted to free its space and downloaded again later. Nothing about a call leaves the phone in on-device mode. Deleting every brain turns on-device calls off (Core mode still works) and brings the setup prompt back at the next launch. Medical knowledge (Doctor), under Advanced, is MedGemma 1.5: HAI-DEF is provided under and subject to the Health AI Developer Foundations Terms of Use found at https://developers.google.com/health-ai-developer-foundations/terms — by downloading it you agree to those terms and their use restrictions (general information only; not for diagnosis, treatment, or any clinical use; no use that could make Google a medical-device manufacturer).")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "brain models download vision smarter uncensored everyday")))
    }

    @ViewBuilder
    private func protectionSection(_ query: String) -> some View {
                Section {
                    Toggle("Agent Shield", isOn: $shieldEnabled)
                        .onChange(of: shieldEnabled) { newValue in
                            ShieldSettings.enabled = newValue
                        }
                    if shieldEnabled {
                        Picker("Posture", selection: $shieldPosture) {
                            ForEach(ShieldPosture.allCases) { posture in
                                Text(posture.displayName).tag(posture)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: shieldPosture) { newValue in
                            ShieldSettings.posture = newValue
                        }
                        // v0.98.0: same lock-down presets as the
                        // Mac — Open / Balanced / Locked.
                        Text(shieldPosture == .permissive
                             ? "Open preset: GUS acts without asking; Shield scans and receipts everything, stops nothing."
                             : shieldPosture == .standard
                             ? "Balanced preset: known attacks stop, suspicious turns ask once."
                             : "Locked preset: anything suspicious — or unevaluable — stops.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        NavigationLink("Shield log") {
                            ShieldLogView()
                        }
                        // v0.100.16: phone controls — guided
                        // setup, open apps / run Shortcuts,
                        // honest sideload limits, receipts.
                        NavigationLink("Phone controls") {
                            PhoneControlsView()
                        }
                        HStack {
                            Text("Bundled rules")
                            Spacer()
                            Text(ShieldScanner.rulesVersion)
                                .foregroundColor(.secondary)
                        }
                    }
                    // v0.34.0: Privacy — the delete that is
                    // actually a delete (its own section
                    // through v0.49.0; folded into Shield &
                    // Privacy in v0.50.0, its footer riding
                    // as the caption above the button). It
                    // tombstones every message in the phone's
                    // store (the store is shared with Chat, so
                    // the conversation empties there in the
                    // same beat) and the tombstones sync to
                    // the core, where the same content leaves
                    // the Mac's transcript. The confirm copy
                    // says all of that, including what is NOT
                    // deleted: the Shield receipts — verdicts
                    // and hashes, never content — are the
                    // audit trail, and they stay.
                    Text("Deletes every chat message on this iPhone and, on the next sync, on your Mac too — removed, not just hidden. Shield security receipts are not chat content and are kept: they hold verdicts and hashes, never your words, and they are your audit trail. For a single conversation that leaves nothing behind at all, use Incognito in Chat.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button(role: .destructive) {
                        confirmDeleteHistory = true
                    } label: {
                        Text("Delete chat history")
                    }
                    if historyDeleted {
                        Text("Deleted — the conversation is empty, here and (on the next sync) on your Mac.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } header: {
                    shelfHeader("Protection", "shield")
                } footer: {
                    Text(shieldEnabled
                         ? "Shield scans on-device calls both ways — your words before the brain hears them, replies before the voice speaks them — and writes a signed receipt for every scan on this iPhone. Permissive only watches: everything is logged, nothing is stopped. Standard stops known injections and holds suspicious turns for your OK. Strict stops anything suspicious — and anything Shield can't evaluate. Rules are bundled with the app (\(ShieldScanner.rulesVersion)); they update with the app."
                         : "Shield is off: on-device calls are not scanned and no receipts are written.")
                }
                .confirmationDialog(
                    "Delete all chat history?",
                    isPresented: $confirmDeleteHistory
                ) {
                    Button("Delete everything", role: .destructive) {
                        ChatHistoryStore.shared.deleteAllLocal()
                        historyDeleted = true
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Every chat message on this iPhone is deleted now, and the deletion reaches your Mac on the next sync — the messages are removed there too, not just hidden. Shield security receipts are not chat content and are kept: they're your audit trail. This cannot be undone.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "protection shield security delete history data devices")))
    }

    @ViewBuilder
    private func accountSection(_ query: String) -> some View {
                // v0.100.1: Board & intake toggle — the
                // back-out switch. Off hides the Board tab
                // entirely; GUS is then exactly v0.99.1.
                Section {
                    Toggle("Show Endeavor board tab", isOn: $boardEnabled)
                    Picker("DEFCON allowance", selection: $defconLevel) {
                        Text("5 Open alpha").tag(5)
                        Text("4 Guarded").tag(4)
                        Text("3 Firm pilot").tag(3)
                        Text("2 Zero-trust").tag(2)
                        Text("1 Locked").tag(1)
                    }
                    Text("DEFCON 5: directed endeavors and board toggles authorize GUS to act and send, receipted as GUS. Spend/delete/legal/secrets/client data/bulk spam always stop. All endeavors loop by default: P1 daily, others weekly/event, hard gates approval-gated, receipted. Sent-by-GUS signature links to startekenterprises.com/gus; edit it in Mac Settings > Connectors > Gmail.")
                        .font(.caption).foregroundColor(.secondary)
                    if boardEnabled {
                        Toggle("Wrap notes", isOn: $boardWrapNotes)
                        Picker("Row height", selection: $boardRowHeight) {
                            Text("Compact").tag("compact")
                            Text("Normal").tag("normal")
                            Text("Expanded").tag("expanded")
                        }
                        Toggle("Always show scrollbar", isOn: $boardAlwaysScrollbar)
                        Toggle("Sticky first column", isOn: $boardStickyFirstColumn)
                        Picker("Column widths", selection: $boardColumnPreset) {
                            Text("Compact").tag("compact")
                            Text("Readable").tag("readable")
                            Text("Wide").tag("wide")
                        }
                        Button("Reset column widths") {
                            boardColumnReset = "\(Date().timeIntervalSince1970)"
                            UserDefaults.standard.removeObject(
                                forKey: BoardDisplay.widthsKey)
                        }
                        Text("Compact clamps long notes to two lines (more/less in the cell) so one row can't stretch the board; the scrollbar stays visible with ◀ ▶ buttons in the embedded board.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text("Your Endeavor board and intake portal inside GUS. Connect with your personal Portal token in the Endeavor board tab; this switch always lives here, so off never strands you. it lives in this iPhone's Keychain. Off = no Board tab, nothing else changes.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general board intake portal endeavor show hide wrap notes row height scrollbar sticky column compact readable wide reset widths resize")))
                Section {
                    Toggle("Show the Moves button on calls", isOn: $showMovesButton)
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general moves button call avatar show hide")))

                // v0.100.40 prep: cloud identity account —
                // Google sign-in, role/tenant/email, and a
                // cloud-only sign-out, separate from the
                // core sign-out below (reversible).
                Section {
                    CloudIdentityView(showFamilyCheckIns: true)
                    CloudRelayTaskView()
                    // v0.100.48 AI evidence parity words: the
                    // list and Review now live on the Mac core,
                    // where the configured brain and tools are.
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI evidence")
                            .fontWeight(.semibold)
                        Text("On the Mac, Settings, Cloud account, Keys & connections lists the approved AI tools/models configured there and the last access-review date, with Review now to stamp it. Who reviews outputs: the owner approves spend, legal, delete, bulk and secrets; directed sends are receipted.")
                            .font(.caption).foregroundColor(.secondary)
                        Text("SOC 2 and HIPAA audit readiness")
                            .font(.caption).foregroundColor(.secondary)
                    }
                } header: {
                    Text("Cloud account")
                } footer: {
                    Text("Google cloud identity (role + tenant) for hosted services, with Family check-ins for the family account. Separate from your core sign-in below; signing out here touches nothing local.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general google cloud identity account tenant role jwt sign out family check-ins caretaker mom ai evidence keys connections access review soc hipaa audit relay task mac dedicated tailscale")))

                Section {
                    Button(role: .destructive) {
                        Task { await model.signOut() }
                    } label: {
                        Text("Sign out")
                    }
                } footer: {
                    Text("Signs this install out of the GUS identity (the core ends its session). The connection above stays, so signing back in is one step.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general sign out account")))

                // v0.59.0: Restore all settings — the one
                // door back to shipped for every per-persona
                // choice at once (Glenn: for people who
                // customize too much and want to start
                // over). It clears ONLY the three
                // per-persona assignment families — voice,
                // brain, and the Advanced answer-style
                // knobs — through PersonaAssignmentRestore;
                // the confirm copy says what resets and,
                // just as plainly, what does not.
                Section {
                    Button(role: .destructive) {
                        confirmRestoreAll = true
                    } label: {
                        Text("Restore all settings")
                    }
                    if settingsRestored {
                        Text("Restored — every persona is back to the voice, brain, and answer style it shipped with.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } footer: {
                    Text("Undoes the per-persona choices made in the Personas picker (tap the avatar in Chat) — each persona's voice, brain, and answer style — and nothing else.")
                }
                .confirmationDialog(
                    "Restore all settings?",
                    isPresented: $confirmRestoreAll
                ) {
                    Button("Restore everything", role: .destructive) {
                        PersonaAssignmentRestore.restoreAll()
                        settingsRestored = true
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Every persona goes back to its shipped voice, brain, and answer style. Your chats, persona memories, downloaded brains, and your own personas are not touched — and neither is anything else in Settings.")
                }
                .modifier(ShelfFilter(show: roomMatches(query, "general restore reset settings")))
    }

    @ViewBuilder
    private func watchSection(_ query: String) -> some View {
                // v0.22.0: About — "which version is this
                // phone running?" had no answer anywhere in
                // the app. v0.35.0: the section became its own
                // view (AboutSection, below) because Chat's
                // hamburger menu opened the very same About —
                // one About, two doors (the v0.30.0 same-view
                // pattern). v0.58.1 (Glenn, with Perplexity's
                // Settings as the model): About lives HERE
                // only, as the form's FINAL section — the
                // hamburger door is gone, and the section ends
                // with the centered version line at the very
                // bottom, the way Perplexity's settings end.
                // v0.91.9: the watch face pack — four GUS
                // wallpapers for Apple's Photos face, saved
                // to Photos from here (WatchFaceView.swift
                // carries the honest shape of the feature).
                WatchFaceSection()
                    .modifier(ShelfFilter(show: roomMatches(query, "devices data watch face board song image")))
    }

    @ViewBuilder
    private func aboutSection(_ query: String) -> some View {
                AboutSection()
                    .modifier(ShelfFilter(show: roomMatches(query, "general about version build")))
    }


    // MARK: v0.93.6 Muse-shaped rooms (Glenn)

    @ViewBuilder
    private func connectorsSection(_ query: String) -> some View {
        ConnectorsRoomView(coreConfigured: !coreAddress.isEmpty,
                           tokenStored: !coreToken.isEmpty,
                           roomQuery: query)
            .modifier(ShelfFilter(show: roomMatches(query, "connectors connected available gmail microsoft onedrive sharepoint outlook copilot calendar telegram twilio productivity messaging ai agents")))
    }

    @ViewBuilder
    private func orchestrationSection(_ query: String) -> some View {
        OrchestrationRoomView()
            .modifier(ShelfFilter(show: roomMatches(query, "ai agents orchestration governance owner permissions receipts workflows muse dots grokbot hermes openclaw cowork shield")))
    }

    @ViewBuilder
    private func browserSection(_ query: String) -> some View {
        Section {
            Text("GUS browses through your Mac core's real browser (Computer use there), and what it reads and sends passes Agent-Shield. There is no separate built-in browser on this iPhone yet — when one lands, its settings will live here.")
                .font(.callout).foregroundColor(.secondary)
            NavigationLink("Open Computer use") {
                SettingsRoom(title: "Computer use") { q in
                    computerUseSection(q)
                }
            }
        } header: {
            shelfHeader("Browser", "globe")
        }
        .modifier(ShelfFilter(show: roomMatches(query, "browser web internet shield")))
    }

    @ViewBuilder
    private func computerUseSection(_ query: String) -> some View {
        Section {
            Text("Computer use lives on your Mac core: screen observation and driving other apps, inside the grants you give it there (Settings → Computer use / Mac bridge on the Mac). This iPhone reaches it through the core connection in Communications.")
                .font(.callout).foregroundColor(.secondary)
            NavigationLink("Open Communications") {
                SettingsRoom(title: "Communications") { q in
                    communicationsSection(q)
                }
            }
        } header: {
            shelfHeader("Computer use", "desktopcomputer")
        }
        .modifier(ShelfFilter(show: roomMatches(query, "computer use screen mac drive")))
    }

    @ViewBuilder
    private func fileSystemSection(_ query: String) -> some View {
        Section {
            Text("On this iPhone, GUS stays inside its own app sandbox — brains, chats, and personas. On your Mac core, file access is the work-directory jail: folders you name in policy.json, everything else parks for approval (Settings → File system access on the Mac).")
                .font(.callout).foregroundColor(.secondary)
            Text("App permissions (Mail, Messages, Notes — Off / Read only / Read and interact) live on the Mac core: Settings → File system access → App permissions there. Messages send/receive runs on your Mac core (approval per send, Shield scan, receipt); iOS does not let GUS send or read Messages on this iPhone, so there is nothing to allow here — the Mac gate is the real one.")
            Text("Utilities (keep-awake / mouse jiggler, type into console where paste fails) also live on the Mac core: Settings → Utilities there. iOS does not let GUS hold the Mac awake or type into other apps from this iPhone.")
                .font(.callout).foregroundColor(.secondary)
        } header: {
            shelfHeader("File system access", "folder.badge.gearshape")
        }
        .modifier(ShelfFilter(show: roomMatches(query, "file system access files folders jail app permissions mail messages notes utilities keep awake jiggler type console paste")))
    }

    @ViewBuilder
    private func walletSection(_ query: String) -> some View {
        Section {
            Text("GUS holds no card and no balance. On-device brains cost nothing per message; core calls spend under your own provider key, capped by the Governor on your Mac (Settings → Wallet / Spend caps there).")
                .font(.callout).foregroundColor(.secondary)
            NavigationLink("Open Brains") {
                SettingsRoom(title: "Brains") { q in
                    brainsSection(q)
                }
            }
        } header: {
            shelfHeader("Wallet", "wallet.pass")
        }
        .modifier(ShelfFilter(show: roomMatches(query, "wallet spend budget caps governor")))
    }

    @ViewBuilder
    private func secureStoreSection(_ query: String) -> some View {
        Section {
            HStack {
                Text("Panel token")
                Spacer()
                Text(coreToken.isEmpty ? "Not stored" : "In this iPhone's Keychain")
                    .foregroundColor(.secondary)
            }
            Text("Secrets live in the Keychain on this iPhone and the vault on your Mac — never shown back, never in chat or logs. This room reports what's stored, not the secrets themselves.")
                .font(.caption).foregroundColor(.secondary)
            NavigationLink("Open Communications") {
                SettingsRoom(title: "Communications") { q in
                    communicationsSection(q)
                }
            }
        } header: {
            shelfHeader("Secure credentials store", "key")
        }
        .modifier(ShelfFilter(show: roomMatches(query, "secure credentials store vault keychain token")))
    }

    @ViewBuilder
    private func dataControlsSection(_ query: String) -> some View {
        Section {
            Text("Delete chat history lives in Protection (with exactly what it does and does not delete); restore-all-settings and sign-out live in General. Shield receipts are your audit trail and are kept.")
                .font(.callout).foregroundColor(.secondary)
            NavigationLink("Open Protection") {
                SettingsRoom(title: "Protection") { q in
                    protectionSection(q)
                }
            }
            NavigationLink("Open General") {
                SettingsRoom(title: "General") { q in
                    accountSection(q)
                    aboutSection(q)
                }
            }
        } header: {
            shelfHeader("Data controls", "folder")
        }
        .modifier(ShelfFilter(show: roomMatches(query, "data controls delete history restore privacy")))
    }

    /// The line a Settings voice preview speaks (v0.33.0):
    /// the voice introduces ITSELF — hearing "I'm Michael"
    /// in Michael's voice is the whole audition.
    private func voicePreviewLine(_ voice: KokoroVoice) -> String {
        "Hi, I'm \(voice.shortName) — this is how I sound. Ask me anything."
    }

    /// The voice row: Kokoro's assets are fetched and verified
    /// by the speech engine itself (its own pinned manifest);
    /// this row drives and reports the warm-up honestly.
    private var kokoroRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Voice — Kokoro (on-device)")
                .font(.callout)
            Text("Prepares itself automatically — its speech models (~294 MB) download once, and the engine verifies them before it will speak.")
                .font(.caption)
                .foregroundColor(.secondary)
            switch kokoro.state {
            case .idle:
                ProgressView() { Text("Getting ready…").font(.caption) }
            case .warming:
                ProgressView() { Text("Preparing (download + load)…").font(.caption) }
            case .ready:
                Text("Ready — Kokoro speaks on this iPhone.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            case .failed(let message):
                Text(message)
                    .font(.caption)
                    .foregroundColor(.orange)
                Button("Try again") { kokoro.warmUp() }
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            // This row never offers a "prepare" tap (Glenn,
            // 2026-11-20): if warm-up somehow hasn't started by
            // the time anyone looks at the row, it starts
            // itself. The row only reports.
            if kokoro.state == .idle { kokoro.warmUp() }
        }
    }
}

/// About (v0.22.0). Through v0.57.x it sat mid-form, and
/// Chat's hamburger menu opened the very same section in a
/// sheet of its own — one About, two doors. v0.58.1
/// (Glenn, with Perplexity's Settings as the model): ONE
/// door — this section is the Settings form's FINAL
/// section, its diagnostic rows first and a centered
/// version line at the very bottom. Three plain rows —
/// the app version and build from the bundle, and the
/// brain a call would load. The voice path's own record
/// rides here too (VoiceFailureLog): when a call goes
/// silent, these lines — the path, the route, and any
/// failure with its error — are what a report can quote.
/// And since v0.58.1 the download path's record rides
/// here too (DownloadTrail): when a brain download dies
/// at the end, the trail's last line names the stage it
/// reached — the same screenshot-a-report loop as voice.
/// Since v0.60.0 the photo path's record rides here too
/// (VisionTrail): when a photo gets no answer, the
/// trail's last line names the stage that refused or
/// failed it — the loop that finally explained why
/// on-device vision "didn't work" in the field.
struct AboutSection: View {
    @State private var voiceLogLines: [String] = []
    @State private var downloadLogLines: [String] = []
    @State private var visionLogLines: [String] = []

    /// The bundle's short version — read from the bundle,
    /// never a literal, so no display of it can drift from
    /// the build it names. v0.62.0 made the centered line
    /// at the section's foot the ONLY version display (the
    /// "Version" row at the head said the same thing
    /// twice, and went). v0.71.1 (Glenn, in the field):
    /// checking which build is installed meant scrolling
    /// past every log to the very bottom, so the Version
    /// row stands at the section's head again — the same
    /// value from this same property, the centered line
    /// kept where it was (the Build row below is a
    /// different number and stays).
    private var bundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        Section {
            HStack {
                Text("Build")
                Spacer()
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")
                    .foregroundColor(.secondary)
            }
            HStack {
                Text("Brain")
                Spacer()
                Text(ActiveBrain.displayName(ActiveBrain.nextTurnEntry()))
                    .foregroundColor(.secondary)
            }
            if !voiceLogLines.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Voice playback — the last things it did")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ForEach(Array(voiceLogLines.suffix(6).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            // The download path's record (v0.58.1): the
            // trail's last lines, read fresh on appear —
            // when a download dies at "checking it over,"
            // the last line here is the stage it died at,
            // and a screenshot of this block is the report.
            VStack(alignment: .leading, spacing: 4) {
                Text("Download log")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("If a brain download stops or the app closes, the last line here shows how far it got.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if downloadLogLines.isEmpty {
                    Text("No downloads yet on this iPhone.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(downloadLogLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 2)
            // The photo path's record (v0.60.0): the
            // vision trail's last lines, read fresh on
            // appear — when a photo gets no answer, the
            // last line here is the stage that refused it
            // or failed it, and a screenshot of this block
            // is the report.
            VStack(alignment: .leading, spacing: 4) {
                Text("Vision log")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("If a photo doesn't get an answer, the last line here shows how far looking at it got.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if visionLogLines.isEmpty {
                    Text("No photos have been looked at on this iPhone yet.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(visionLogLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 2)
        } header: {
            shelfHeader("General — about", "info.circle")
        } footer: {
            VStack(spacing: 10) {
                Text("The voice lines are the call path's own record — formats, route, and any playback failure with its error — kept so a silent call can say why. The download lines are the download path's own breadcrumbs — downloaded, verifying, verified, registered, ready — kept so a stopped download can say where. The vision lines are the photo path's own breadcrumbs — attempt, routed, refused, answered — kept so an unanswered photo can say why.")
            }
        }
        .onAppear {
            voiceLogLines = VoiceFailureLog.shared.recentLines
            downloadLogLines = DownloadTrail.recentLines(limit: 12)
            visionLogLines = VisionTrail.recentLines(limit: 12)
        }
    }
}

/// Shelf filter (v0.92.19): a Settings shelf shows
/// only while the search matches its keywords.
struct ShelfFilter: ViewModifier {
    let show: Bool
    func body(content: Content) -> some View {
        if show { content }
    }
}

/// Shelf header (v0.92.20, Glenn): the Mac
/// Settings shelves, worn on iPhone — an icon and
/// a bold title per shelf so the form reads as
/// named shelves, not one long scroll.
func shelfHeader(_ title: String, _ systemImage: String) -> some View {
    Label(title, systemImage: systemImage)
        .font(.title3).fontWeight(.bold)
        .foregroundColor(.primary)
        .textCase(nil)
        .padding(.top, 8)
}

/// One collapsed Settings room (v0.93.6): a Form of
/// that section's items with its own search pinned at
/// the top filtering the room's groups by keyword.
struct SettingsRoom<Content: View>: View {
    let title: String
    @ViewBuilder let content: (String) -> Content
    @State private var roomQuery = ""

    var body: some View {
        Form {
            content(roomQuery)
        }
        .listStyle(.insetGrouped)
        .searchable(text: $roomQuery,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search in \(title)…")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Connectors room (v0.93.6, Glenn): Muse's arrangement —
/// search, Available/Connected filter, Featured /
/// Productivity / Messaging / AI agents sections.
/// Connected means a real connection stands on this
/// iPhone/core; the rest say how they get set up. No
/// fake OAuth.
struct ConnectorsRoomView: View {
    let coreConfigured: Bool
    let tokenStored: Bool
    /// v0.100.7: the room's own search (pinned drawer) is the
    /// ONE search — the inner TextField duplicated it and
    /// overlapped the header (Glenn screenshot).
    var roomQuery: String = ""
    @State private var filter = "Available"
    @State private var gmailAccounts: [String] = []
    @State private var gmailConnected = false
    @State private var microsoftConnected = false
    @State private var microsoftAccount = ""
    @State private var telegramConnected = false
    @State private var statusLoaded = false
    private var query: String { roomQuery }

    private struct Entry: Identifiable {
        let id: String
        let name: String
        let blurb: String
        let section: String
        let connected: Bool
        let actionLabel: String
    }

    private var entries: [Entry] {
        [
            Entry(id: "core", name: "GUS core (your Mac)",
                  blurb: "Tools, big models, Telegram and the phone line live there.",
                  section: "Featured",
                  connected: coreConfigured && tokenStored,
                  actionLabel: "Set up in Communications"),
            Entry(id: "telegram", name: "Telegram",
                  blurb: "Message GUS and approve work from Telegram (set up on the Mac).",
                  section: "Messaging", connected: telegramConnected,
                  actionLabel: "Set up on your Mac"),
            Entry(id: "twilio", name: "Phone line (Twilio)",
                  blurb: "GUS answers calls as your receptionist (set up on the Mac).",
                  section: "Messaging", connected: false,
                  actionLabel: "Set up on your Mac"),
            Entry(id: "gmail", name: "Gmail",
                  blurb: gmailConnected
                    ? "Connected on your Mac core\(gmailAccounts.isEmpty ? "" : ": " + gmailAccounts.joined(separator: ", ")). Inbox cleanup and replies, archive never delete."
                    : "Inbox cleanup and replies, archive never delete. One-time Gmail sign-in on your Mac.",
                  section: "Productivity", connected: gmailConnected,
                  actionLabel: "Set up on your Mac"),
            Entry(id: "microsoft", name: "Microsoft",
                  blurb: microsoftConnected
                    ? "Connected on your Mac core\(microsoftAccount.isEmpty ? "" : ": " + microsoftAccount). OneDrive, SharePoint, and Outlook alongside Copilot — directed, Shield-scanned, receipted."
                    : "OneDrive, SharePoint, and Outlook alongside Copilot. Set up the client ID and connect on your Mac (Settings > Connectors > Microsoft).",
                  section: "Productivity", connected: microsoftConnected,
                  actionLabel: "Set up on your Mac"),
            Entry(id: "calendar", name: "Google Calendar",
                  blurb: "Scheduling and bookings. Not wired yet.",
                  section: "Productivity", connected: false,
                  actionLabel: "Coming"),
            Entry(id: "drive", name: "Google Drive",
                  blurb: "Files and documents. Not wired yet.",
                  section: "Productivity", connected: false,
                  actionLabel: "Coming"),
            Entry(id: "orchestration", name: "AI Agents Orchestration",
                  blurb: "Workflows calling on Muse, Dots, Grokbot, Hermes, OpenClaw, Cowork — Shield first.",
                  section: "AI agents", connected: false,
                  actionLabel: "Open the room above"),
        ]
    }

    private var visible: [Entry] {
        entries.filter { entry in
            (filter == "Connected" ? entry.connected : true)
                && (query.isEmpty
                    || entry.name.lowercased().contains(query.lowercased())
                    || entry.blurb.lowercased().contains(query.lowercased()))
        }
    }

    var body: some View {
        Section {
            Picker("", selection: $filter) {
                Text("Available").tag("Available")
                Text("Connected").tag("Connected")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("Traffic through a connector passes Agent-Shield by default.")
                .font(.caption).foregroundColor(.secondary)
        }
        .task {
            guard !statusLoaded, coreConfigured, tokenStored else { return }
            statusLoaded = true
            if let status = try? await GUSClient.shared.status() {
                gmailConnected = status.settings?.connectors?.gmail.connected ?? false
                gmailAccounts = (status.settings?.connectors?.gmail.accounts ?? [])
                    .map { $0.email.isEmpty ? $0.label : $0.email }
                microsoftConnected = status.settings?.connectors?.microsoft?.connected ?? false
                microsoftAccount = status.settings?.connectors?.microsoft?.account ?? ""
                telegramConnected = status.settings?.connectors?.telegramConfigured
                    ?? status.settings?.telegramConfigured ?? false
            }
        }
        if visible.isEmpty {
            Section {
                Text(filter == "Connected"
                     ? "Nothing connected yet — switch to Available to set something up."
                     : "No connectors match “\(query)”.")
                    .font(.callout).foregroundColor(.secondary)
            }
        }
        ForEach(["Featured", "Productivity", "Messaging", "AI agents"], id: \.self) { section in
            let rows = visible.filter { $0.section == section }
            if !rows.isEmpty {
                Section {
                    ForEach(rows) { entry in
                        connectorRow(entry)
                    }
                } header: {
                    shelfHeader(section, "powerplug")
                }
            }
        }
    }
    // v0.93.8: row split out so the body expression
    // stays small for the type checker (Watch body
    // timed out on archive at v0.93.6).
    private func connectorRow(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(entry.name).fontWeight(.medium)
                Spacer()
                Text(entry.connected ? "Connected" : entry.actionLabel)
                    .font(.callout)
                    .foregroundColor(entry.connected ? .green : .secondary)
            }
            Text(entry.blurb)
                .font(.caption).foregroundColor(.secondary)
            Label("Agent-Shield protected by default",
                  systemImage: "shield.fill")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// AI Agents Orchestration room — the governance view
/// (v0.94.19, Glenn): Shield as the SMB control tower.
/// "Every AI in your company, one screen, receipts for
/// everything." Each agent row names its owner (editable,
/// persisted on this iPhone), its permissions in plain
/// words, its real Shield switch, and its receipts /
/// last activity ONLY where real local data exists —
/// GUS's own on-device Shield receipts are real
/// (ShieldReceiptLog); the other AIs have run nothing
/// through Shield on this iPhone yet, and their rows say
/// "No receipts yet" rather than inventing activity.
/// Workflow definitions still only save — the runner is
/// coming, and nothing pretends to execute.
struct OrchestrationRoomView: View {
    @State private var shieldOn: [String: Bool] = [:]
    @State private var owners: [String: String] = [:]
    @State private var workflows: [String] = []
    @State private var newWorkflow = ""
    @State private var receipts: [ShieldReceipt] = []

    private struct Agent: Identifiable {
        let id: String
        let name: String
        let blurb: String
        /// Plain-words permissions/access summary — what
        /// this agent can actually reach today, honestly.
        let access: String
    }

    private let agents: [Agent] = [
        Agent(id: "gus", name: "GUS (this iPhone)",
              blurb: "Your agent on this device — calls, chat, personas.",
              access: "On-device brains and this iPhone's app sandbox. Spend caps (the Governor) live on your Mac core."),
        Agent(id: "muse", name: "Muse",
              blurb: "Meta's personal agent — collaborate and hand off work.",
              access: "No tools or files granted yet — not connected."),
        Agent(id: "dots", name: "Dots",
              blurb: "Call on Dots agents inside a workflow.",
              access: "No tools or files granted yet — not connected."),
        Agent(id: "grokbot", name: "Grokbot",
              blurb: "Grok-powered helper for research and drafts.",
              access: "No tools or files granted yet — not connected."),
        Agent(id: "hermes", name: "Hermes",
              blurb: "Hermes agent over the MCP front door.",
              access: "Reaches GUS only through the gated MCP front door on your Mac, once named a delegate there."),
        Agent(id: "openclaw", name: "OpenClaw",
              blurb: "OpenClaw agents, gated like any delegate.",
              access: "Reaches GUS only through the gated MCP front door on your Mac, once named a delegate there."),
        Agent(id: "cowork", name: "Cowork",
              blurb: "Claude Cowork for document and desk work.",
              access: "No tools or files granted yet — not connected."),
        Agent(id: "delegates", name: "GUS delegates (MCP)",
              blurb: "Agents already named as delegates — the live front door on your Mac.",
              access: "The live MCP front door on your Mac: gated conversations, Governor caps and approvals set there."),
    ]

    private func shieldBinding(_ id: String) -> Binding<Bool> {
        // GUS's own switch is the real Shield setting —
        // the same one Protection flips, never a copy.
        if id == "gus" {
            return Binding(
                get: { ShieldSettings.enabled },
                set: { value in
                    ShieldSettings.enabled = value
                    shieldOn[id] = value
                })
        }
        return Binding(
            get: { shieldOn[id] ?? true },
            set: { value in
                shieldOn[id] = value
                UserDefaults.standard.set(
                    value, forKey: "gus.orchestration.shield.\(id)")
            })
    }

    private func ownerBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { owners[id] ?? "Owner" },
            set: { value in
                owners[id] = value
                UserDefaults.standard.set(
                    value, forKey: "gus.orchestration.owner.\(id)")
            })
    }

    /// Receipts / last activity, real data only: GUS's
    /// on-device Shield log is real; no other agent has
    /// run through Shield on this iPhone, so no count
    /// is invented for them.
    private func activityLine(_ agent: Agent) -> String {
        guard agent.id == "gus" else {
            return "No receipts yet — nothing has run through Shield for this agent on this iPhone."
        }
        guard let last = receipts.first else {
            return "No receipts yet — receipts appear here when Shield scans a call or chat turn."
        }
        let when = last.date.formatted(date: .abbreviated,
                                        time: .shortened)
        return "\(receipts.count) Shield receipt\(receipts.count == 1 ? "" : "s") on this iPhone · last activity \(when)"
    }

    var body: some View {
        Section {
            Text("Every AI in your company, one screen, receipts for everything.")
                .font(.headline)
            Text("The governance view: who owns each agent, what it can reach, whether Agent-Shield scans it both ways, and the receipts to prove it. Switches and owners save on this iPhone; an agent with no receipts says so plainly.")
                .font(.callout).foregroundColor(.secondary)
        } header: {
            shelfHeader("Governance", "shield.fill")
        }
        Section {
            ForEach(agents) { agent in
                GovernanceAgentRow(
                    name: agent.name,
                    blurb: agent.blurb,
                    access: agent.access,
                    activity: activityLine(agent),
                    shieldOn: shieldBinding(agent.id),
                    owner: ownerBinding(agent.id))
            }
        } header: {
            shelfHeader("Agents — owner, permissions, Shield", "shield.fill")
        }
        Section {
            if receipts.isEmpty {
                Text("No receipts yet. When Shield scans — your words before the brain hears them, replies before the voice speaks them — each scan writes a signed receipt, and the newest land here. The full log lives in the Shield tab.")
                    .font(.callout).foregroundColor(.secondary)
            } else {
                ForEach(Array(receipts.prefix(20))) { receipt in
                    GovernanceReceiptRow(receipt: receipt)
                }
                if receipts.count > 20 {
                    Text("Showing the newest 20 of \(receipts.count) receipts — the full log lives in the Shield tab.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        } header: {
            shelfHeader("Receipts — newest first", "shield.fill")
        }
        Section {
            if workflows.isEmpty {
                Text("No workflows saved yet. Name one below — e.g. “Inbox triage: GUS → Muse → Shield receipt”.")
                    .font(.callout).foregroundColor(.secondary)
            } else {
                ForEach(workflows, id: \.self) { name in
                    HStack {
                        Label(name, systemImage: "point.3.connected.trianglepath.dotted")
                        Spacer()
                        Button("Delete") {
                            workflows.removeAll { $0 == name }
                            UserDefaults.standard.set(
                                workflows, forKey: "gus.orchestration.workflows")
                        }
                    }
                }
            }
            TextField("Workflow name and steps", text: $newWorkflow)
                .autocorrectionDisabled()
            Button("Save workflow") {
                let name = newWorkflow.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                workflows.append(name)
                UserDefaults.standard.set(
                    workflows, forKey: "gus.orchestration.workflows")
                newWorkflow = ""
            }
            Text("Saved definitions live on this iPhone. The runner that executes them step by step is coming — saving today does not run anything.")
                .font(.caption).foregroundColor(.secondary)
        } header: {
            shelfHeader("Workflows", "point.3.connected.trianglepath.dotted")
        }
        .onAppear {
            for agent in agents {
                let key = "gus.orchestration.shield.\(agent.id)"
                shieldOn[agent.id] = agent.id == "gus"
                    ? ShieldSettings.enabled
                    : UserDefaults.standard.object(
                        forKey: key) as? Bool ?? true
                owners[agent.id] = UserDefaults.standard.string(
                    forKey: "gus.orchestration.owner.\(agent.id)")
                    ?? "Owner"
            }
            workflows = UserDefaults.standard.stringArray(
                forKey: "gus.orchestration.workflows") ?? []
            // Real local receipts, newest first — the same
            // log the Shield tab reads.
            receipts = Array(
                ShieldReceiptLog.shared.allReceipts().reversed())
        }
    }
}

/// One governance row (v0.94.19): name + Shield switch,
/// owner (editable), permissions, receipts/activity.
/// Split out so the room's body stays small for the
/// type checker (the v0.93.8 lesson).
struct GovernanceAgentRow: View {
    let name: String
    let blurb: String
    let access: String
    let activity: String
    @Binding var shieldOn: Bool
    @Binding var owner: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(name, isOn: $shieldOn)
            Text("\(blurb) Shield switch on = scanned both ways.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 6) {
                Text("Owner")
                    .font(.caption).foregroundColor(.secondary)
                TextField("Owner", text: $owner)
                    .font(.caption)
                    .autocorrectionDisabled()
            }
            Text("Permissions: \(access)")
                .font(.caption).foregroundColor(.secondary)
            Text(activity)
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// One receipt in the governance feed (v0.94.19) — the
/// Shield log's own words, newest first.
struct GovernanceReceiptRow: View {
    let receipt: ShieldReceipt

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(receipt.direction == .user
                     ? "You said" : "GUS replied")
                    .font(.callout)
                Spacer()
                Text(receipt.date, style: .time)
                    .font(.caption).foregroundColor(.secondary)
            }
            Text(verdictLabel)
                .font(.callout)
                .foregroundColor(verdictColor)
            Text(detailLabel)
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var verdictLabel: String {
        switch receipt.verdict {
        case .block:
            return "Blocked — \(receipt.ruleID)"
        case .quarantine:
            return "Quarantined — \(receipt.ruleID)"
        case .allow:
            if receipt.rulesVerdict == .unevaluable {
                return "Allowed with warning — Shield couldn't evaluate it"
            }
            if receipt.isCaught {
                return "Allowed with warning — would have been \(receipt.rulesVerdict.rawValue)"
            }
            return "Allowed"
        }
    }

    private var verdictColor: Color {
        switch receipt.verdict {
        case .block: return .red
        case .quarantine: return .orange
        case .allow: return receipt.isCaught ? .orange : .secondary
        }
    }

    private var detailLabel: String {
        let day = receipt.date.formatted(date: .abbreviated,
                                          time: .omitted)
        return "\(day) · \(receipt.posture.displayName) posture · rules \(receipt.rulesVersion)"
    }
}
