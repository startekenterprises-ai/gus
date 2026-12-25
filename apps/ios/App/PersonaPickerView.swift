import SwiftUI

/// The persona picker (v0.30.0; redesigned v0.31.0) — one
/// view, three hosts: the sheet behind the avatar tap
/// (Chat's top-center face, the call screen's face) and the
/// Personas picker (tap the avatar in Chat). It reads and writes the SAME single source
/// of truth Settings uses — LocalBrain.personaStarters for
/// the shelf and LocalBrain.customPrompt for the pick — so
/// no prompt string exists in a second place, and a pick
/// made here is the pick Settings' editor shows (and vice
/// versa).
///
/// v0.44.0: the shelf carries the operator's own created
/// personas after the shipped seven (CustomPersonaStore),
/// picks write a persona's EFFECTIVE words (its saved
/// edit when one stands), and the card at the bottom is
/// the customization door — edit a starter's words, or
/// create, edit, and delete personas of their own
/// (PersonaEditorView).
///
/// v0.31.0: the picker is a horizontal strip of FACES —
/// each persona wears its own portrait now, name underneath,
/// no blurbs; the selected face is ringed and a touch
/// larger. And a pick is a package: the persona's prompt,
/// its VOICE (gus.voice.kokoroVoice, the key Settings'
/// voice picker reads), and its face.
///
/// v0.57.0: a pick no longer switches ANY brain globally
/// (through v0.56.0, picking the Devil called the library's
/// global useBrain when his paired brain was on the phone).
/// Every persona has its OWN brain now — the one it ships
/// with (the Devil's is the Most open brain; everyone
/// else's is the standard brain), or the operator's
/// per-persona assignment from the brain card below the
/// strip — resolved per persona at load time
/// (ActiveBrain.resolved(forPersonaID:)), so one persona's
/// brain never moves another's. When the picked persona's
/// own brain isn't on the phone, the card below the strip
/// offers the download; when it lands, the persona simply
/// has its brain. The persona applies either way.
///
/// v0.64.0: the strip's front cell is the WILDCARD — the
/// dice persona (Wildcard.swift): no face, an SF Symbol
/// treatment, and a tap opens the preview card where a
/// character is rolled and met, rerolled, or kept. It
/// takes the slot General held through v0.63.x: General
/// is retired, and Gus — the first starter — is the
/// default assistant an unsettled install lands on
/// (LocalBrain.settleDefaultPersona). A prompt the
/// operator edited in Settings matches no starter; the
/// picker says so with a Custom cell rather than
/// pretending a starter is selected. The precedence is
/// LocalBrain.activePrompt's and is untouched here: the
/// Gmail demo pitch (Settings → Call mode) wins over any
/// persona while it's on.
///
/// v0.69.0: the strip reads PersonaShelf.visibleShelf —
/// the operator's own arrangement (a custom order and a
/// hidden list, both set in Settings) layered over the
/// shipped shelf. The make-it-yours card below still
/// indexes EVERY persona, hidden ones included: it is an
/// editor's index, not the shelf, and a hidden persona's
/// words stay editable while it is away.
struct PersonaPickerView: View {
    // v0.88.0: an imported avatar wears the selected
    // cell's thumbnail too — same model, head framing.
    @ObservedObject private var customAvatar = CustomAvatarStore.shared
    /// Sheet hosts set this so a pick closes the sheet.
    var dismissOnSelect = false
    /// The tab host's land-in-chat door (v0.85.0): a plain
    /// tap switches AND lands in Chat, the same landing
    /// the sheet hosts give by dismissing. One behavior
    /// everywhere — tap a persona, you are chatting with
    /// them. The voice/brain cards and the brain-download
    /// offer live behind each cell's ⓘ (and long-press),
    /// which picks and STAYS.
    var onPick: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var library = ModelLibrary.shared
    /// v0.32.0: the pick is observed, not snapshotted. This
    /// view used to copy LocalBrain.customPrompt into @State
    /// on appear — its own cells stayed right, but every
    /// OTHER surface kept its stale copy. The picker now
    /// reads the same observable the headers and the call
    /// screen read, so one pick moves every highlight, face,
    /// and name in the same beat.
    @ObservedObject private var selection = PersonaSelection.shared
    /// The voice audition's state (v0.33.0) — observed so
    /// the voice card's error line lands when a preview
    /// fails, not on some later redraw.
    @ObservedObject private var preview = VoicePreviewPlayer.shared
    /// The persona memory store (v0.39.0) — observed so
    /// the memory card's count moves the beat a line is
    /// remembered or forgotten, wherever it happened.
    @ObservedObject private var memoryStore = PersonaMemoryStore.shared
    /// The created personas (v0.44.0) — observed so a
    /// create, an edit, or a delete in the editor below
    /// moves the strip and the management rows in the
    /// same beat.
    @ObservedObject private var customStore = CustomPersonaStore.shared
    /// The shelf's arrangement (v0.69.0) — the operator's
    /// own order and hidden list (PersonaShelf, arranged
    /// in Settings). Observed so a reorder or a hide
    /// there moves this strip in the same beat.
    @ObservedObject private var personaShelf = PersonaShelf.shared
    /// The editor's current target (v0.44.0): a starter
    /// to edit, a created persona to edit, or a new one
    /// to make. Presented as a sheet over the picker.
    @State private var editorTarget: PersonaEditorTarget?
    /// The Wildcard preview card's presentation
    /// (v0.64.0): the front cell's tap deals the card as
    /// a sheet over the picker.
    @State private var wildcardOpen = false
    @AppStorage("gus.avatar.stock") private var stockAvatar = "boy"

    /// The stored pick, mirrored live by PersonaSelection.
    private var currentPrompt: String? { selection.prompt }
    /// The picked persona's own brain, when it isn't on
    /// the phone yet — drives the download card.
    @State private var downloadOffer: ModelDownloadEntry?
    /// One plain line after a brain download lands, so the
    /// landing is said out loud instead of happening
    /// silently.
    @State private var switchNote: String?
    /// The brain card's current brain for the persona on
    /// (v0.57.0) — a mirror of its assignment-or-default,
    /// refreshed when the pick changes and when a row is
    /// tapped, since the assignment store is defaults, not
    /// observable state. The voice card's mirror, for
    /// brains.
    @State private var cardBrainID: String?
    /// The voice card's current voice for the persona on
    /// (v0.33.0) — a mirror of its assignment-or-default,
    /// refreshed when the pick changes and when a row is
    /// tapped, since the assignment store is defaults, not
    /// observable state.
    @State private var cardVoiceID: String?
    /// v0.91.8: the hear-every-voice disclosure under
    /// the voice pull-down.
    @State private var hearEveryVoiceOpen = false
    /// v0.91.8: rearrange mode — hold a persona, pick
    /// Rearrange, the lineup wiggles and drags left or
    /// right into place. Order persists through
    /// PersonaShelf, the same record Settings' Persona
    /// order list writes, so every lineup surface
    /// agrees.
    @State private var arranging = false
    @State private var wigglePhase = false
    @State private var dragPersonaID: String?
    @State private var dragSteps = 0
    @State private var dragOffsetX: CGFloat = 0
    /// The Advanced card's mirror of the persona-on's
    /// generation settings (v0.59.0) — refreshed when the
    /// pick changes and when a knob moves, since the
    /// settings store is defaults, not observable state.
    /// The voice/brain cards' mirror pattern, third verse.
    @State private var cardGenSettings = PersonaGenerationSettings()
    /// The Advanced disclosure's open state (v0.59.0) —
    /// closed by default: the knobs are a power door, and
    /// the house rule keeps power options behind it.
    @State private var advancedOpen = false
    /// The brain card's mirror of the persona-on's
    /// brain-line toggle (v0.62.0) — refreshed with the
    /// other card mirrors, since the store is defaults,
    /// not observable state. The voice/brain cards'
    /// mirror pattern, fourth verse.
    @State private var cardBrainLineOn = true
    /// A brain pick held for the vision warning
    /// (v0.62.0): tapping a non-vision brain for a
    /// persona whose brain IS the Vision brain holds
    /// the pick here until the operator confirms —
    /// the pick is never applied silently over the
    /// warning.
    @State private var pendingBrainPick: PendingBrainPick?

    /// One held brain pick (v0.62.0): what was tapped
    /// (nil = back to the shipped brain), whose card it
    /// was tapped on, and the names the warning speaks.
    private struct PendingBrainPick: Identifiable {
        let id = UUID()
        let entryID: String?
        let plainName: String
        let personaID: String
        let personaName: String
        let shippedBrainID: String
    }

    /// A saved prompt that no persona on the shelf
    /// matches — the operator's own hand-edited words
    /// from Settings. (A CREATED persona is on the shelf
    /// and matches by its own words, so this state is
    /// only ever the anonymous edit — the cell below
    /// keeps its "Custom" name for it.)
    private var currentIsCustom: Bool {
        guard let currentPrompt else { return false }
        return !LocalBrain.allPersonas.contains { $0.effectivePrompt == currentPrompt }
    }

    /// The stock face — what the unsettled state wears
    /// (and what a custom prompt wears): the girl only
    /// when Settings' stock pick says so, the boy
    /// otherwise.
    private var stockFace: PersonaFace {
        stockAvatar == "girl" ? .girl : .boy
    }

    /// The download card's brain state, for the auto-switch
    /// watch below.
    private var pendingDownloadState: ModelLibrary.EntryState? {
        guard let offer = downloadOffer else { return nil }
        return library.state(of: offer)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                strip
                if let starter = LocalBrain.activeStarter {
                    voiceCard(starter)
                    brainCard(starter)
                    advancedCard(starter)
                }
                memoryCard
                if let offer = downloadOffer {
                    downloadCard(offer)
                }
                if let switchNote {
                    Text(switchNote)
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                manageCard
                Text("A pick is a package: the persona's words, its voice, its brain, its face, and its memory change together, and they land right away — the brain reloads in this same app run with your next message or call. A persona's brain is its own pick, in the card above: changing it changes no one else's brain. While the Gmail demo pitch is on (Settings → Call mode), it wins over any persona. Tapping a face switches and lands you in Chat with them; the ⓘ on a face (or a long-press) picks and stays here, where the voice and brain cards above — and a brain download, when one is offered — live: tap the play button to hear a voice say the persona's line before you choose it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)
        }
        .sheet(item: $editorTarget) { target in
            PersonaEditorView(target: target)
        }
        .sheet(isPresented: $wildcardOpen) {
            WildcardPreviewView(
                onMeet: { roll in
                    wildcardOpen = false
                    // The roll takes its seat BEFORE the
                    // pick lands on it, so the pick resolves
                    // to the character (WildcardSession is
                    // where allPersonas finds it).
                    WildcardSession.shared.adopt(roll)
                    choose(roll.starter)
                },
                onKeep: { roll in
                    wildcardOpen = false
                    // Kept: the roll becomes a created
                    // persona through the ordinary store —
                    // its name, its composed words, its
                    // borrowed face, its rolled voice — and
                    // the pick lands on the record, which
                    // carries the character from here. The
                    // ephemeral seat empties; the trail
                    // notes the keeping.
                    let record = customStore.create(
                        name: roll.name, prompt: roll.prompt,
                        voiceID: roll.voiceID,
                        faceImageName: roll.face.imageName)
                    WildcardTrail.note(roll, stage: "kept")
                    if WildcardSession.shared.current?.id == roll.id {
                        WildcardSession.shared.clear()
                    }
                    if let starter = customStore.starters.first(where: { $0.id == record.id }) {
                        choose(starter)
                    }
                })
        }
        .onAppear {
            cardVoiceID = LocalBrain.activeStarter?.assignedVoiceID
            cardBrainID = LocalBrain.activeStarter?.assignedBrainID
            cardGenSettings = LocalBrain.activeStarter?.generationSettings ?? PersonaGenerationSettings()
            cardBrainLineOn = PersonaBrainLine.showsLine(forPersona: LocalBrain.activeStarter?.id)
        }
        .onChange(of: selection.prompt) { _ in
            cardVoiceID = LocalBrain.activeStarter?.assignedVoiceID
            cardBrainID = LocalBrain.activeStarter?.assignedBrainID
            cardGenSettings = LocalBrain.activeStarter?.generationSettings ?? PersonaGenerationSettings()
            cardBrainLineOn = PersonaBrainLine.showsLine(forPersona: LocalBrain.activeStarter?.id)
        }
        // The offered download landed: if the persona that
        // wanted this brain is still picked, say so — the
        // persona's resolution finds its brain on the phone
        // now, and the operator shouldn't have to come back
        // and tap anything (Glenn's brain-switch friction,
        // 2026-11-27).
        .onChange(of: pendingDownloadState) { state in
            if state == .ready { finishPendingDownload() }
        }
    }

    // MARK: - The strip

    private var strip: some View {
        VStack(alignment: .leading, spacing: 6) {
            if arranging {
                HStack {
                    Text("Drag personas left or right to rearrange the lineup.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Done") {
                        arranging = false
                        wigglePhase = false
                    }
                    .font(.callout)
                    .fontWeight(.semibold)
                }
            }
            ScrollView(.horizontal, showsIndicators: true) {
            HStack(alignment: .top, spacing: 14) {
                wildcardCell
                // The shelf as arranged (v0.69.0): the
                // shipped starters and the operator's own
                // (v0.44.0) in ONE sequence — PersonaShelf
                // applies the operator's custom order over
                // the shipped order and leaves hidden
                // personas off the strip. The Wildcard cell
                // above is pinned at the front regardless:
                // it is not a persona and no arrangement
                // moves it.
                ForEach(Array(personaShelf.visibleShelf.enumerated()),
                        id: \.element.id) { index, starter in
                    cell(name: starter.name, face: starter.face,
                         selected: currentPrompt == starter.effectivePrompt,
                         onDetails: arranging ? nil
                            : { choose(starter, stayForDetails: true) }) {
                        if !arranging { choose(starter) }
                    }
                    .rotationEffect(.degrees(arranging
                        ? (wigglePhase ? 1.6 : -1.6) * (index % 2 == 0 ? 1 : -1)
                        : 0))
                    .offset(x: dragPersonaID == starter.id ? dragOffsetX : 0)
                    .zIndex(dragPersonaID == starter.id ? 1 : 0)
                    // v0.92.8: rearrange drag ONLY while
                    // arranging (GestureMask .none otherwise)
                    // — attached always, it stole the strip's
                    // horizontal scroll and personas past the
                    // edge were unreachable (Glenn's shot:
                    // Therapist cut off, strip would not slide).
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                guard arranging else { return }
                                if dragPersonaID != starter.id {
                                    dragPersonaID = starter.id
                                    dragSteps = 0
                                }
                                dragOffsetX = value.translation.width
                                    - CGFloat(dragSteps) * 90
                                let steps = Int((value.translation.width / 90).rounded())
                                if steps != dragSteps {
                                    movePersona(starter.id, by: steps - dragSteps)
                                    dragSteps = steps
                                }
                            }
                            .onEnded { _ in
                                dragPersonaID = nil
                                dragSteps = 0
                                dragOffsetX = 0
                            },
                        including: arranging ? .all : .none)
                }
                if currentIsCustom {
                    cell(name: "Custom", face: stockFace, selected: true) {}
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 4)
            }
            if !arranging {
                Text("Hold a persona to rearrange the lineup.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    /// Move one persona in the visible lineup by whole
    /// places (v0.91.8 drag): through PersonaShelf's
    /// moveVisible, so the new order persists in the
    /// one record every lineup surface reads. The
    /// Wildcard cell is not a persona and never moves;
    /// hidden personas keep their seats off-strip.
    private func movePersona(_ id: String, by places: Int) {
        let visible = personaShelf.visibleShelf
        guard let from = visible.firstIndex(where: { $0.id == id }) else { return }
        let target = min(max(from + places, 0), visible.count - 1)
        guard target != from else { return }
        personaShelf.moveVisible(
            fromOffsets: IndexSet(integer: from),
            toOffset: target > from ? target + 1 : target)
    }

    /// Enter rearrange mode (v0.91.8): the wiggle runs
    /// until Done.
    private func startArranging() {
        arranging = true
        wigglePhase = false
        withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) {
            wigglePhase = true
        }
    }

    /// The Wildcard cell (v0.64.0): the strip's front
    /// cell, where General sat through v0.63.x. It wears
    /// no face — a roll has no face until it is dealt —
    /// so the cell is an SF Symbol treatment (the dice)
    /// in the strip's own cell shape, ringed while a roll
    /// is the persona on. Its tap deals the preview card;
    /// it never picks anything itself.
    private var wildcardCell: some View {
        let selected = LocalBrain.activeStarter?.id.hasPrefix("wildcard-") == true
        return Button {
            wildcardOpen = true
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if selected {
                        Circle()
                            .stroke(Color.accentColor, lineWidth: 3)
                            .frame(width: 72, height: 72)
                    }
                    Circle()
                        .fill(Color.secondary.opacity(0.15))
                        .frame(width: 64, height: 64)
                    Image(systemName: "dice.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.accentColor)
                }
                .frame(width: 76, height: 76)
                .scaleEffect(selected ? 1.05 : 1.0)
                Text("Wildcard")
                    .font(.caption)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundColor(selected ? .primary : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 76)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wildcard — a new character every time, roll the dice")
    }

    private func cell(name: String, face: PersonaFace, selected: Bool,
                      onDetails: (() -> Void)? = nil,
                      action: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            Button(action: action) {
                VStack(spacing: 6) {
                    ZStack {
                        if selected {
                            Circle()
                                .stroke(Color.accentColor, lineWidth: 3)
                                .frame(width: 72, height: 72)
                        }
                        if selected && customAvatar.isActive {
                            ImportedAvatarThumbnailView(
                                revision: customAvatar.revision, side: 64)
                        } else {
                            PersonaAvatarView(face: face, side: 64)
                        }
                    }
                    .frame(width: 76, height: 76)
                    .scaleEffect(selected ? 1.05 : 1.0)
                    Text(name)
                        .font(.caption)
                        .fontWeight(selected ? .semibold : .regular)
                        .foregroundColor(selected ? .primary : .secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(width: 76)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            // The details door (v0.85.0): voice, brain, and
            // the brain-download offer for this persona —
            // pick and stay, where a plain tap picks and
            // lands in Chat. Long-press says the same.
            if let onDetails {
                Button(action: onDetails) {
                    Image(systemName: "info.circle.fill")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .background(Circle().fill(.regularMaterial))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) — voice, brain, and settings")
                .offset(x: 4, y: -2)
            }
        }
        .contextMenu {
            Button {
                startArranging()
            } label: {
                Label("Rearrange personas", systemImage: "arrow.left.arrow.right")
            }
            if let onDetails {
                Button {
                    onDetails()
                } label: {
                    Label("Voice, brain & settings", systemImage: "info.circle")
                }
            }
        }
    }

    // MARK: - Picking

    private func choose(_ starter: PersonaStarter?, stayForDetails: Bool = false) {
        // The write publishes through PersonaSelection (the
        // setter's job since v0.32.0), so this view's
        // highlight — and every other surface's face and
        // name — moves with the pick, no local copy to sync.
        // The words written are the persona's EFFECTIVE
        // words (v0.44.0) — an edited starter is picked by
        // its edit, so the pick and the identity match in
        // LocalBrain.activeStarter read the same text.
        LocalBrain.customPrompt = starter?.effectivePrompt
        switchNote = nil
        downloadOffer = nil
        if let starter {
            // The persona's voice comes with it — the
            // operator's own assignment when one is saved
            // (v0.33.0), else the persona's shipped voice —
            // written to the same persisted pick Settings'
            // voice picker reads, so the two never disagree
            // about who speaks.
            if let voice = KokoroVoice.all.first(where: { $0.id == starter.assignedVoiceID }) {
                KokoroVoice.selected = voice
            }
            offerBrainDownloadIfNeeded(for: starter)
        }
        // One landing everywhere (v0.85.0, Glenn's field
        // report): a plain tap switches and lands in Chat
        // with them — the sheet closes, the tab switches —
        // for EVERY persona. Through v0.84.0 a pick that
        // raised the brain-download card kept the sheet
        // open, so personas whose brain wasn't on the
        // phone needed a Done tap the others didn't, and
        // the Personas picker (tap the avatar in Chat) never landed anywhere. The
        // download offer is not lost: it waits behind the
        // cell's ⓘ (pick-and-stay, stayForDetails), with
        // the voice and brain cards — and the persona
        // applies either way on the fallback brain.
        if !stayForDetails {
            if dismissOnSelect { dismiss() }
            onPick?()
        }
    }

    /// The brain half of a pick (v0.57.0): picking a
    /// persona changes NO global brain state — each
    /// persona runs on its own brain (its assignment, else
    /// the one it ships with), resolved per persona at
    /// load time, so there is nothing here to switch. The
    /// only work a pick does: when that brain isn't on the
    /// phone yet, offer its download below the strip. The
    /// persona applies either way, thinking with the
    /// fallback brain until its own lands.
    private func offerBrainDownloadIfNeeded(for starter: PersonaStarter) {
        guard let entry = GUSModelManifest.entry(id: starter.assignedBrainID) else { return }
        if !ModelStore.isPresent(entry) {
            downloadOffer = entry
        }
    }

    private func finishPendingDownload() {
        guard let entry = downloadOffer else { return }
        downloadOffer = nil
        // No switch happens (v0.57.0: there is no global
        // brain to switch — the persona's resolution simply
        // finds its brain on the phone now). The note lands
        // only if the persona that wanted this brain is
        // still the one picked and the landed entry is
        // still its effective brain — a download that lands
        // after the operator moved on, or reassigned the
        // persona mid-download, changes nothing under them.
        guard let starter = LocalBrain.activeStarter,
              starter.assignedBrainID == entry.id else { return }
        switchNote = "The \(entry.plainName) is ready — \(starter.name) thinks with it from your next message or call."
    }

    // MARK: - The voice card

    /// The persona-on's voice card (v0.33.0): every catalog
    /// voice as a row — tap to make it this persona's (the
    /// assignment persists per persona, and because this
    /// persona is the one on, the live voice pick follows),
    /// tap the play button to hear that voice say the
    /// persona's own line first. A reset row appears only
    /// while an assignment exists, returning the persona to
    /// its shipped voice.
    private func voiceCard(_ starter: PersonaStarter) -> some View {
        let current = cardVoiceID ?? starter.assignedVoiceID
        return VStack(alignment: .leading, spacing: 8) {
            Text("Voice for \(starter.name)")
                .font(.callout)
                .fontWeight(.semibold)
            Text("Hear a voice before you choose it — the Hear button speaks \(starter.name)'s line in that voice. A first listen may take a moment while the voice is fetched. Every voice here is on-device Kokoro on this iPhone; there is no external voice in this list. Picking one here sets \(starter.name)'s own voice — the default in Settings is only for GUS himself and personas without a voice of their own.")
                .font(.caption)
                .foregroundColor(.secondary)
            // The current assignment, stated (v0.91.2):
            // which voice, from where, and whether it is
            // the operator's pick or the shipped one.
            Text("Now: \(KokoroVoice.displayName(for: current)) · On-device Kokoro · \(PersonaVoiceAssignment.voiceID(forPersona: starter.id) != nil ? "your pick for \(starter.name)" : "\(starter.name)'s shipped voice")")
                .font(.caption)
                .fontWeight(.semibold)
            // Preview state where it is seen (v0.91.2):
            // above the rows, not under ten of them.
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
            // The pull-down (v0.91.8): current voice
            // shown, tap opens the list grouped by source
            // — the main Settings shape, so ten rows no
            // longer stand open in the card.
            Menu {
                Section("On-device Kokoro · this iPhone") {
                    ForEach(KokoroVoice.all) { voice in
                        Button {
                            PersonaVoiceAssignment.setVoiceID(voice.id, forPersona: starter.id)
                            cardVoiceID = voice.id
                            KokoroVoice.selected = voice
                        } label: {
                            if current == voice.id {
                                Label(voice.displayName, systemImage: "checkmark")
                            } else {
                                Text(voice.displayName)
                            }
                        }
                    }
                }
            } label: {
                HStack {
                    Text(KokoroVoice.displayName(for: current))
                        .font(.callout)
                        .fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(8)
            }
            .accessibilityLabel("Voice for \(starter.name): \(KokoroVoice.displayName(for: current)). Tap to choose another voice.")
            // Audition preserved (v0.91.8): Hear speaks the
            // current voice; the disclosure keeps every
            // voice's Hear row one tap away.
            if let currentVoice = KokoroVoice.all.first(where: { $0.id == current }) {
                VoicePreviewButton(voice: currentVoice, line: starter.previewLine)
            }
            DisclosureGroup("Hear every voice", isExpanded: $hearEveryVoiceOpen) {
                ForEach(KokoroVoice.all) { voice in
                    VoiceChoiceRow(
                        voice: voice,
                        selected: current == voice.id,
                        previewLine: starter.previewLine,
                        badge: current == voice.id
                            ? (PersonaVoiceAssignment.voiceID(forPersona: starter.id) != nil
                                ? "your pick" : "shipped voice")
                            : nil
                    ) {
                        PersonaVoiceAssignment.setVoiceID(voice.id, forPersona: starter.id)
                        cardVoiceID = voice.id
                        KokoroVoice.selected = voice
                    }
                }
            }
            .font(.callout)
            if PersonaVoiceAssignment.voiceID(forPersona: starter.id) != nil {
                Button("Back to \(starter.name)'s shipped voice") {
                    PersonaVoiceAssignment.setVoiceID(nil, forPersona: starter.id)
                    cardVoiceID = starter.voiceID
                    if let shipped = KokoroVoice.all.first(where: { $0.id == starter.voiceID }) {
                        KokoroVoice.selected = shipped
                    }
                }
                .font(.callout)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }

    // MARK: - The brain card

    /// The persona-on's brain card (v0.57.0): every brain
    /// on this phone as a row — tap to make it this
    /// persona's (the assignment persists per persona, the
    /// way the voice card's does). Every persona has a
    /// brain it ships with — the Devil's is the Most open
    /// brain, everyone else's is the standard one — and a
    /// reset row appears only while an assignment exists,
    /// returning the persona to its shipped brain. The rows
    /// are the library's downloaded entries: brains not on
    /// the phone aren't rows (nothing here downloads or
    /// switches anything globally — the download card below
    /// offers the picked persona's own brain when it's
    /// missing, and Settings → Brains is where downloads
    /// live).
    ///
    /// v0.62.0: the card also carries the persona's vision
    /// line (can / can't see photos with the picked brain,
    /// with a warning held over any pick that turns sight
    /// off) and the Show brain details toggle for Chat's
    /// header line.
    /// One lineup brain in the pull-down (v0.91.8):
    /// name plus Downloaded / Requires download, with
    /// the checkmark on the persona's current brain.
    @ViewBuilder
    private func brainMenuItem(
        _ entry: ModelDownloadEntry, current: String, starter: PersonaStarter
    ) -> some View {
        Button {
            pickBrain(entryID: entry.id,
                      plainName: GUSModelManifest
                          .displayNameOnThisDevice(for: entry),
                      starter: starter)
        } label: {
            if current == entry.id {
                Label("\(GUSModelManifest.displayNameOnThisDevice(for: entry)) — \(ModelStore.isPresent(entry) ? "Downloaded" : "Requires download")",
                      systemImage: "checkmark")
            } else {
                Text("\(GUSModelManifest.displayNameOnThisDevice(for: entry)) — \(ModelStore.isPresent(entry) ? "Downloaded" : "Requires download")")
            }
        }
    }

    private func brainCard(_ starter: PersonaStarter) -> some View {
        let current = cardBrainID ?? starter.assignedBrainID
        // The vision line's fact (v0.62.0): this persona
        // sees photos exactly when its own brain is the
        // Vision brain AND the pair is on the phone —
        // the same two factors the router checks on its
        // per-persona door, so the line can't claim
        // sight the engine doesn't have.
        let currentEntry = GUSModelManifest.entry(id: current)
        let canSeePhotos = currentEntry?.canSeePhotos == true
            && currentEntry.map(ModelStore.isPresent) == true
        return VStack(alignment: .leading, spacing: 8) {
            Text("Brain for \(starter.name)")
                .font(.callout)
                .fontWeight(.semibold)
            Text("\(starter.name) thinks with the brain you pick here — its own pick, kept per persona like its voice. It loads with your next message or call, and changing it changes no one else's brain.")
                .font(.caption)
                .foregroundColor(.secondary)
            // The vision line (v0.62.0, Glenn: one obvious
            // place where a persona's seeing is on or
            // off): the card's standing fact about the
            // brain currently picked, in plain words.
            HStack(spacing: 6) {
                Image(systemName: canSeePhotos ? "eye" : "eye.slash")
                Text(canSeePhotos
                     ? "\(starter.name) can see photos"
                     : "\(starter.name) can't see photos with this brain")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            // v0.91.8: the four Basics brains as a
            // pull-down (v0.91.7 listed them as open
            // rows), in lineup order, downloaded or not.
            // Each item states Downloaded / Requires
            // download; picking one not on the phone
            // raises the download offer below. A persona
            // whose current brain lives under Advanced
            // keeps that item too, so the checkmark never
            // vanishes.
            Menu {
                Section("The lineup") {
                    ForEach(GUSModelManifest
                        .basicsEntriesOnThisDevice,
                        id: \.id) { entry in
                        brainMenuItem(entry,
                                      current: current,
                                      starter: starter)
                    }
                }
                // v0.93.0: downloaded Advanced brains are
                // selectable here too — before, an Advanced
                // brain only appeared if it was already the
                // current one, so downloading one changed
                // nothing a persona could pick.
                let basicsIDs = Set(GUSModelManifest.basicsEntriesOnThisDevice.map(\.id))
                let downloadedAdvanced = GUSModelManifest.advancedEntries.filter {
                    (ModelStore.isPresent($0) || $0.id == current)
                        && !basicsIDs.contains($0.id)
                }
                if !downloadedAdvanced.isEmpty {
                    Section("Downloaded, from Advanced") {
                        ForEach(downloadedAdvanced, id: \.id) { entry in
                            brainMenuItem(entry, current: current, starter: starter)
                        }
                    }
                }
            } label: {
                HStack {
                    Text(ActiveBrain.displayName(GUSModelManifest.entry(id: current)))
                    Text(PersonaBrainAssignment.brainID(forPersona: starter.id) != nil
                         ? "Override" : "Default")
                        .font(.caption).foregroundColor(.secondary)
                        .font(.callout)
                        .fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(8)
            }
            .accessibilityLabel("Brain for \(starter.name). Tap to choose another brain.")
            // The current brain in plain words under the
            // pull-down: what it is and whether it is on
            // this phone.
            if let currentEntry = GUSModelManifest.entry(id: current) {
                Text(currentEntry.plainDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(ModelStore.isPresent(currentEntry)
                     ? "Downloaded · on this iPhone"
                     : "Requires download · \(currentEntry.sizeText)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if !GUSModelManifest.basicsEntriesOnThisDevice.contains(where: { $0.id == currentEntry.id }) {
                    Text("Your current brain, from Advanced — download other models. It stays usable; the pull-down's lineup is the simple choice.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            if PersonaBrainAssignment.brainID(forPersona: starter.id) != nil {
                Button("Back to \(starter.name)'s shipped brain") {
                    let shipped = GUSModelManifest.entry(id: starter.assignedBrainID)
                    pickBrain(entryID: nil, plainName: shipped?.plainName ?? "its shipped brain", starter: starter)
                }
                .font(.callout)
            }
            Divider()
            // The brain-line toggle (v0.62.0): Chat's
            // header names the brain under this persona's
            // name unless the operator puts it away here.
            // It defaults on (PersonaBrainLine holds only
            // an explicit off).
            Toggle(isOn: Binding(
                get: { cardBrainLineOn },
                set: { newValue in
                    PersonaBrainLine.setShowsLine(newValue, forPersona: starter.id)
                    cardBrainLineOn = newValue
                })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show brain details")
                        .font(.callout)
                    Text("The line under \(starter.name)'s name in Chat, naming the brain in use and its model.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
        // The vision warning (v0.62.0): a held pick is
        // applied only on the operator's explicit word —
        // switching this persona off the Vision brain
        // turns its photo sight off, and that is said
        // BEFORE it happens, never after.
        .confirmationDialog(
            "Turn off \(starter.name)'s photo sight?",
            isPresented: Binding(
                get: { pendingBrainPick != nil },
                set: { if !$0 { pendingBrainPick = nil } }
            ),
            presenting: pendingBrainPick
        ) { pick in
            Button("Use \(pick.plainName) anyway") {
                applyBrainPick(entryID: pick.entryID, personaID: pick.personaID, shippedBrainID: pick.shippedBrainID)
                pendingBrainPick = nil
            }
            Button("Keep the seeing brain", role: .cancel) {
                pendingBrainPick = nil
            }
        } message: { pick in
            Text("\(pick.personaName) can see photos with the current brain, and can't with \(pick.plainName) — switching turns photo sight off for \(pick.personaName).")
        }
    }

    /// One brain pick from the card (v0.62.0): applied
    /// at once, EXCEPT the pick that takes a persona off
    /// the Vision brain it currently sees with — that one
    /// is held for the warning above (the reset row runs
    /// through here too: going back to a non-vision
    /// shipped brain is the same loss). The warning fires
    /// only while sight is actually on: the current brain
    /// is the Vision brain and its pair is on the phone.
    private func pickBrain(entryID: String?, plainName: String, starter: PersonaStarter) {
        let current = cardBrainID ?? starter.assignedBrainID
        let landsOn = entryID ?? starter.assignedBrainID
        // Warn only when sight is actually LOST
        // (v0.92.19, Glenn: switching to the downloaded
        // Smarter uncensored vision — a seeing brain —
        // popped "photos will turn off"). Leaving
        // Everyday for another seeing brain keeps
        // sight; leaving for a text-only or
        // not-downloaded brain loses it.
        let currentSees = GUSModelManifest.entry(id: current)
            .map { $0.canSeePhotos && ModelStore.isPresent($0) } == true
        let targetSees = GUSModelManifest.entry(id: landsOn)
            .map { $0.canSeePhotos && ModelStore.isPresent($0) } == true
        if currentSees, !targetSees {
            pendingBrainPick = PendingBrainPick(
                entryID: entryID, plainName: plainName,
                personaID: starter.id, personaName: starter.name,
                shippedBrainID: starter.assignedBrainID)
        } else {
            applyBrainPick(entryID: entryID, personaID: starter.id, shippedBrainID: starter.assignedBrainID)
        }
    }

    /// Apply a brain pick: the assignment write and the
    /// card's mirror move together, exactly as the row
    /// taps did before the warning existed. A nil entry
    /// is the reset — back to the shipped brain.
    private func applyBrainPick(entryID: String?, personaID: String, shippedBrainID: String) {
        PersonaBrainAssignment.setBrainID(entryID, forPersona: personaID)
        cardBrainID = entryID ?? shippedBrainID
        // v0.91.7: a lineup brain that is not on the
        // phone yet raises the download offer — the
        // persona falls back until it lands, and the
        // offer is how it lands.
        if let entryID, let entry = GUSModelManifest.entry(id: entryID),
           !ModelStore.isPresent(entry) {
            downloadOffer = entry
        }
    }

    // MARK: - The Advanced card

    /// The persona-on's Advanced card (v0.59.0): how its
    /// brain ANSWERS — the sampling knobs the on-device
    /// engine actually takes (temperature, top-p, repeat
    /// penalty), each showing its current value or
    /// "Default" and one plain sentence on what it does
    /// to the answers. The knobs live behind the Advanced
    /// disclosure — the house rule keeps power options
    /// behind the Advanced door — and a Restore defaults
    /// row, shown only while an override stands, clears
    /// THIS persona's knobs and no one else's. There is
    /// no length knob: the engine's only token count is
    /// its context window, fixed when the brain loads —
    /// a slider for it would promise what the engine
    /// can't do (PersonaGenerationSettings says why).
    /// Changes land on the persona's next answer: the
    /// brain reads its knobs fresh every turn.
    private func advancedCard(_ starter: PersonaStarter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Advanced for \(starter.name)")
                .font(.callout)
                .fontWeight(.semibold)
            DisclosureGroup(isExpanded: $advancedOpen) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("How \(starter.name)'s brain answers — the fine-tuning under its voice and brain. Most people never need these; the defaults are what \(starter.name) shipped with, and a change lands on its next answer.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    generationKnob(
                        name: "Temperature",
                        explainer: "How adventurous the answers are: higher is more surprising and creative, but less predictable; lower is steadier and more literal.",
                        value: cardGenSettings.temperature,
                        defaultValue: PersonaGenerationSettings.engineDefaults.temperature,
                        range: 0.0...1.5, step: 0.05
                    ) { newValue in
                        cardGenSettings.temperature = newValue
                        PersonaGenerationSettings.setSettings(cardGenSettings, forPersona: starter.id)
                    }
                    generationKnob(
                        name: "Top-p",
                        explainer: "How wide a net the brain casts for its next word: higher lets in rarer, less obvious words; lower sticks to the safest few choices.",
                        value: cardGenSettings.topP,
                        defaultValue: PersonaGenerationSettings.engineDefaults.topP,
                        range: 0.1...1.0, step: 0.01
                    ) { newValue in
                        cardGenSettings.topP = newValue
                        PersonaGenerationSettings.setSettings(cardGenSettings, forPersona: starter.id)
                    }
                    generationKnob(
                        name: "Repeat penalty",
                        explainer: "How hard the brain avoids saying the same words again: higher means fewer repeats, but too high can make answers dodge words they need.",
                        value: cardGenSettings.repeatPenalty,
                        defaultValue: PersonaGenerationSettings.engineDefaults.repeatPenalty,
                        range: 1.0...1.5, step: 0.01
                    ) { newValue in
                        cardGenSettings.repeatPenalty = newValue
                        PersonaGenerationSettings.setSettings(cardGenSettings, forPersona: starter.id)
                    }
                    if !cardGenSettings.isAllDefaults {
                        Button("Restore \(starter.name)'s defaults") {
                            PersonaGenerationSettings.setSettings(nil, forPersona: starter.id)
                            cardGenSettings = PersonaGenerationSettings()
                        }
                        .font(.callout)
                    }
                }
                .padding(.top, 6)
            } label: {
                Text("Answer style")
                    .font(.callout)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }

    /// One knob's row in the Advanced card (v0.59.0):
    /// the name, the value — "Default" while no override
    /// stands, the number once one does — the one plain
    /// sentence on what it does, and the slider. Dragging
    /// writes the override through at once; the Default
    /// button beside the slider (offered only while an
    /// override stands) clears just this knob.
    private func generationKnob(
        name: String,
        explainer: String,
        value: Double?,
        defaultValue: Double,
        range: ClosedRange<Double>,
        step: Double,
        onSet: @escaping (Double?) -> Void
    ) -> some View {
        let shown = value ?? defaultValue
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                    .font(.callout)
                Spacer()
                Text(value == nil ? "Default" : String(format: "%.2f", shown))
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            Text(explainer)
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 10) {
                Slider(value: Binding(
                    get: { shown },
                    set: { onSet($0) }
                ), in: range, step: step)
                if value != nil {
                    Button("Default") { onSet(nil) }
                        .font(.caption)
                }
            }
        }
    }

    // MARK: - The memory card

    /// Whose memory the card below opens: the id is
    /// LocalBrain.activeMemoryPersonaID — the one
    /// derivation injection and Remember also use — and
    /// the name is the picker's own word for that state.
    /// The general bucket is the retired General's
    /// leftover home (v0.64.0): the unsettled state that
    /// carries it answers to Gus everywhere, so it is
    /// named Gus here too — its lines stay apart from
    /// the Gus starter's own bucket, as they always have.
    private var memoryBucket: (id: String, name: String) {
        let id = LocalBrain.activeMemoryPersonaID
        if let starter = LocalBrain.activeStarter { return (id, starter.name) }
        return (id, id == "general" ? "Gus" : "Custom")
    }

    /// The memory door (v0.39.0): one card for whoever is
    /// on, naming their bucket and its size, opening the
    /// page where the lines are kept and cured. Memory is
    /// per persona, so its home is beside the voice card —
    /// the other half of what makes this persona this
    /// persona — and the pick decides whose memory this
    /// is, exactly as it decides whose voice is above.
    private var memoryCard: some View {
        let bucket = memoryBucket
        let count = memoryStore.lines(for: bucket.id).count
        return VStack(alignment: .leading, spacing: 8) {
            Text("Memory for \(bucket.name)")
                .font(.callout)
                .fontWeight(.semibold)
            Text(count == 0
                 ? "Nothing remembered yet — \(bucket.name) starts every conversation fresh. Save one of your messages with Remember, or add lines on the memory page."
                 : "\(count) \(count == 1 ? "thing" : "things") remembered — background \(bucket.name) carries into every chat and call, on this iPhone only.")
                .font(.caption)
                .foregroundColor(.secondary)
            NavigationLink {
                PersonaMemoryView(personaID: bucket.id, personaName: bucket.name)
            } label: {
                Label("Open \(bucket.name)'s memory", systemImage: "brain.head.profile")
                    .font(.callout)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }

    // MARK: - The make-it-yours card

    /// The customization door (v0.44.0): every starter's
    /// words can be edited (the edit is an override — the
    /// shipped words stay shipped, and Reset removes the
    /// edit), and personas of the operator's own can be
    /// created, edited, and deleted. The editor is one
    /// sheet (PersonaEditorView) with three targets; this
    /// card is just its index — a row per persona, an
    /// "Edited" marker where an override stands, and the
    /// New persona button at the top.
    private var manageCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Make it yours")
                .font(.callout)
                .fontWeight(.semibold)
            Text("Edit a starter's words — your edit replaces them until you reset it — or create a persona of your own: a name, its words, a voice, and a face from the portraits already here. Your personas live on this iPhone only.")
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                editorTarget = .new
            } label: {
                Label("New persona", systemImage: "plus.circle")
                    .font(.callout)
            }
            ForEach(LocalBrain.personaStarters) { starter in
                manageRow(name: starter.name,
                          edited: starter.hasPromptOverride) {
                    editorTarget = .starter(starter)
                }
            }
            ForEach(customStore.personas) { record in
                manageRow(name: record.name, edited: false) {
                    editorTarget = .custom(record)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }

    private func manageRow(name: String, edited: Bool,
                           action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(name)
                .font(.callout)
            if edited {
                Text("Edited")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .cornerRadius(6)
            }
            Spacer()
            Button("Edit", action: action)
                .font(.callout)
        }
    }

    // MARK: - The download card

    private func downloadCard(_ entry: ModelDownloadEntry) -> some View {
        let personaName = LocalBrain.activeStarter?.name ?? "This persona"
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(personaName) works best with the \(entry.plainName).")
                .font(.callout)
                .fontWeight(.semibold)
            switch library.state(of: entry) {
            case .ready:
                Text("Ready — it's \(personaName)'s brain now.")
                    .font(.callout)
                    .foregroundColor(.secondary)
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading… \(Int(fraction * 100))% — it becomes \(personaName)'s brain on its own when it lands.")
                        .font(.caption)
                }
            case .verifying:
                ProgressView() { Text("Checking it over…").font(.caption) }
            case .failed(let message):
                Text(message)
                    .font(.callout)
                    .foregroundColor(.orange)
                HStack(spacing: 10) {
                    Button("Try again") { library.download(entry) }
                        .buttonStyle(.borderedProminent)
                    Button("Not now") { downloadOffer = nil }
                        .buttonStyle(.bordered)
                }
            case .notDownloaded:
                Text("It isn't on this iPhone yet — a \(entry.sizeText) download, once. \(personaName) still applies, thinking with another brain, if you'd rather not.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                HStack(spacing: 10) {
                    Button("Download it now") { library.download(entry) }
                        .buttonStyle(.borderedProminent)
                    Button("Not now") { downloadOffer = nil }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }
}

/// The sheet form of the picker, hosted by the avatar tap
/// in Chat and on the call screen: the picker in a
/// navigation stack with a Done button of its own (a pick
/// also dismisses, via dismissOnSelect).
struct PersonaPickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PersonaPickerView(dismissOnSelect: true)
                .navigationTitle("Personas")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// One persona's portrait as a round chip: the shipped
/// square art, framed by the face's own measured window
/// (PersonaFace) so every surface shows the same crop of
/// the same face — the picker strip, Chat's top-center
/// avatar, the debate labels, the call screen.
struct PersonaAvatarView: View {
    let face: PersonaFace
    var side: CGFloat = 64

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width
            let rendered = s / CGFloat(face.cropSide)
            Image(face.imageName)
                .resizable()
                .frame(width: rendered, height: rendered)
                .offset(x: -CGFloat(face.cropOriginX) * rendered,
                        y: -CGFloat(face.cropOriginY) * rendered)
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
    }
}

/// The face the app wears right now — the active persona's
/// own portrait, or the stock pick when no starter is on
/// (PersonaFace.current holds the rule). Chat's top-center
/// avatar is this view, large. v0.32.0: it observes
/// PersonaSelection, so the face changes in the same beat
/// as the pick — through v0.31.0 it only re-derived when
/// some unrelated state redrew the host.
struct ActivePersonaAvatarView: View {
    @ObservedObject private var selection = PersonaSelection.shared
    @ObservedObject private var customAvatar = CustomAvatarStore.shared
    @AppStorage("gus.avatar.stock") private var stockAvatar = "boy"
    var side: CGFloat = 30

    var body: some View {
        // v0.88.0: with an imported avatar on stage, the
        // thumbnail is that same model head-and-shoulders
        // — never the stock portrait of somebody else.
        // No import, stock personas exactly as before.
        if customAvatar.isActive {
            ImportedAvatarThumbnailView(
                revision: customAvatar.revision, side: side)
        } else {
            PersonaAvatarView(
                face: PersonaFace.current(stockGirl: stockAvatar == "girl"),
                side: side)
        }
    }
}

/// The imported model as a thumbnail (v0.88.0): the
/// call stage's own view at head framing, silent — one
/// model, two framings, so the chip and the stage can
/// never disagree about who is on. Falls back to the
/// photo face inside VRMFaceView if the stage fails.
struct ImportedAvatarThumbnailView: View {
    let revision: Int
    var side: CGFloat = 64

    var body: some View {
        VRMFaceView(level: 0, speaking: false, listening: false,
                    visemes: [], utteranceStart: nil,
                    framing: "head", actionName: nil, actionSeq: 0,
                    modelFile: CustomAvatarStore.stageModelFile(
                        customActive: true, revision: revision,
                        stockModelFile: "seed.vrm"),
                    side: side)
            .allowsHitTesting(false)
    }
}

/// One brain's row in the persona brain card (v0.57.0) —
/// VoiceChoiceRow's sibling: the plain name, the one line
/// about its character, the model small print, and a check
/// when this brain is the persona's current pick. Tapping
/// the row CHOOSES the brain for that persona only — no
/// global switch, and no download: the card's rows are the
/// brains already on the phone.
struct BrainChoiceRow: View {
    let entry: ModelDownloadEntry
    let selected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.plainName)
                        .foregroundColor(.primary)
                    Text(entry.plainDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(ModelStore.isPresent(entry)
                         ? "Downloaded · on this iPhone"
                         : "Requires download · \(entry.sizeText)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if !entry.modelLabel.isEmpty {
                        // The small print (v0.65.0): the
                        // actual model the plain name stands
                        // for — the same line the Settings
                        // Brains list shows (v0.58.0), read
                        // off the entry itself, so this row
                        // and the manifest record can never
                        // disagree. An entry with no label
                        // (a brain found through search)
                        // simply shows no line.
                        Text(entry.modelLabel)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One voice's row in a chooser list (v0.33.0) — Settings'
/// voice lists and the Personas picker (tap the avatar in Chat)'s voice card share it:
/// the name, a check when this voice is the current pick,
/// and the audition button. Tapping the row CHOOSES the
/// voice; the play button never chooses anything — hearing
/// and picking are separate acts, so a voice can be
/// auditioned without disturbing the one in use.
struct VoiceChoiceRow: View {
    let voice: KokoroVoice
    let selected: Bool
    let previewLine: String
    /// "Your pick" / "Shipped voice" / "Default" when the
    /// host wants the assignment named on the row itself
    /// (v0.91.2); nil shows no badge.
    let badge: String?
    let onSelect: () -> Void

    init(voice: KokoroVoice, selected: Bool, previewLine: String,
         badge: String? = nil, onSelect: @escaping () -> Void) {
        self.voice = voice
        self.selected = selected
        self.previewLine = previewLine
        self.badge = badge
        self.onSelect = onSelect
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(voice.displayName)
                            .foregroundColor(.primary)
                        // The source under every voice
                        // (v0.91.2): internal vs external
                        // is stated, never guessed.
                        Text(badge.map { "\(voice.sourceLabel) · \($0)" } ?? voice.sourceLabel)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark")
                            .foregroundColor(.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VoicePreviewButton(voice: voice, line: previewLine)
        }
    }
}

/// The audition button (v0.33.0): speaks a few words in
/// this voice, on the spot (VoicePreviewPlayer) — tap
/// again to stop it. While a call is live the button is
/// not offered at all: a preview must never reach into a
/// call, so the control simply isn't there (and the
/// player refuses besides).
struct VoicePreviewButton: View {
    let voice: KokoroVoice
    let line: String
    @ObservedObject private var preview = VoicePreviewPlayer.shared

    var body: some View {
        if !CallSession.isAnyCallLive {
            // A labeled, full-size button (v0.91.2):
            // through v0.91.1 this was a small icon
            // beside a row-wide select button, so a tap
            // meant for the preview often landed on the
            // row and merely selected the voice — the
            // test button read as broken. "Hear" says
            // what it does and is big enough to hit.
            Button {
                preview.toggle(voice: voice, line: line)
            } label: {
                if preview.activeVoiceID == voice.id {
                    if preview.isPreparing {
                        HStack(spacing: 6) {
                            ProgressView()
                            Text("Preparing…")
                        }
                    } else {
                        Label("Stop", systemImage: "stop.circle.fill")
                    }
                } else {
                    Label("Hear", systemImage: "play.circle")
                }
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityLabel(
                preview.activeVoiceID == voice.id
                    ? "Stop the preview"
                    : "Hear \(voice.shortName)")
        }
    }
}
