import SwiftUI
import UIKit

/// The wrist communicator (v0.92.2), Muse-pattern and
/// kicked up a notch: the persona's portrait fills the
/// screen, three round buttons ride the bottom — Call,
/// Chat, Mute — and where Muse has one assistant, the
/// whole GUS shelf is a swipe away. The time stays where
/// watchOS puts it (top-right); nothing here fights it.
///
/// Talk is a loop with honest states: dictation sheet
/// (the system's own, Cancel/Done/mic), Thinking while
/// the iPhone runs the Shield gate and the persona's
/// brain, Speaking while the reply plays on the wrist.
/// Call mode simply loops the legs until End.
struct WatchCommunicatorView: View {
    @ObservedObject var model: WatchCommunicatorModel
    let snapshot: WatchSnapshot?
    var openChat: () -> Void
    // No X (v0.93.1, Glenn): it was in the way and
    // only dropped him on the board — watchOS apps
    // cannot quit themselves, so the Digital Crown
    // is the exit, said plainly in Watch Settings.

    @State private var dictationOpen = false
    @State private var draft = ""
    @FocusState private var draftFocused: Bool
    @State private var pulse = false
    /// Crown-as-volume (v0.92.13): while a call runs
    /// the crown turns this instead of paging (the app
    /// locks the page TabView away mid-call).
    /// Crown storage (v0.92.19, Glenn's field report:
    /// the v0.92.16 inversion overshot — scroll down
    /// raised the volume). Direct mapping, his words:
    /// scroll up = volume up and the bar goes up;
    /// scroll down = volume down; clamped at both
    /// ends by the rotation range itself.
    @State private var crownRaw = 1.0
    /// Avatar-only (v0.93.6, Glenn): tap the avatar
    /// (when not speaking — speaking tap stays
    /// barge-in) and buttons/text go away, avatar
    /// only, like the name tag. Tap restores. Stay-on
    /// and hide-main-text persist in Watch Settings.
    @State private var avatarOnly = false
    @AppStorage("gus.watch.avatarOnlyStay") private var avatarOnlyStay = false
    @AppStorage("gus.watch.hideMainText") private var hideMainText = false
    private var chromeHidden: Bool {
        avatarOnly || (hideMainText && !model.callActive)
    }
    @FocusState private var crownFocused: Bool

    private var shelf: [WatchPersona] { model.shelf(from: snapshot) }
    private var persona: WatchPersona {
        model.selectedPersona(in: shelf, snapshot: snapshot)
    }

    // v0.93.8: body split into named subviews — the
    // one-expression body (avatar-only chrome added
    // v0.93.6) timed out the Swift type checker on
    // Glenn's archive ("unable to type-check this
    // expression in reasonable time", line 57). Each
    // piece below type-checks on its own; behavior
    // is unchanged.
    var body: some View {
        screen
            .ignoresSafeArea(edges: .bottom)
            .modifier(CrownVolumeModifier(
                model: model,
                crownRaw: $crownRaw,
                crownFocused: $crownFocused))
            .gesture(shelfSwipe)
            .sheet(isPresented: $dictationOpen, onDismiss: dictationDismissed) {
                dictationSheet
            }
            .onChange(of: model.needsDictation) { _, needs in
                if needs {
                    model.needsDictation = false
                    openDictation()
                }
            }
            .onAppear { model.applySnapshotPersona(snapshot) }
            .onChange(of: snapshot?.generatedAt) { _, _ in
                model.applySnapshotPersona(snapshot)
            }
            .onChange(of: model.phase) { _, phase in
                pulse = phase == .speaking
            }
    }

    private var screen: some View {
        ZStack(alignment: .bottom) {
            avatar
            // Avatar-first, no text (v0.100.1, Glenn,
            // Muse Watch shape): idle is portrait +
            // three buttons only. Name/status return
            // while a call runs or an error needs words.
            // One status surface at a time
            // (v0.100.33): the phone-call card and
            // the name scrim never layer — Glenn's
            // screenshot had Caretaker / brain /
            // On-device showing through the card.
            if !chromeHidden, !model.phoneCallActive,
               (model.callActive || model.errorLine != nil),
               model.phase != .speaking {
                nameScrim
            }
            if model.phoneCallActive, !model.callActive, !avatarOnly {
                phoneCaptions
            }
            if !avatarOnly {
                bottomChrome
            }
        }
    }

    /// Wearable-badge captions (v0.100.1): while the
    /// iPhone voice call runs, opening GUS on the
    /// wrist shows its live caption automatically.
    private var phoneCaptions: some View {
        VStack(spacing: 2) {
            Text("On a call on iPhone")
                .font(.caption2).fontWeight(.bold)
                .foregroundStyle(.white)
            if let error = model.errorLine {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !model.phoneCaption.isEmpty {
                Text(model.phoneCaption)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(Color.black.opacity(0.94)))
        .padding(.horizontal, 6)
        .padding(.bottom, 64)
        .allowsHitTesting(false)
    }

    /// Name + status ride a top scrim, off the face
    /// (v0.92.10, Glenn's screenshot: text sat across
    /// the avatar's mouth).
    private var nameScrim: some View {
        VStack(spacing: 0) {
            nameStatus
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var nameStatus: some View {
        VStack(spacing: 1) {
            Text(persona.name).font(.headline)
                .lineLimit(1)
            statusLine
            if let mode = snapshot?.brainMode {
                Text(mode == "core" ? "Core" : "On-device")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .background(LinearGradient(
            colors: [.black.opacity(0.92), .black.opacity(0.55), .clear],
            startPoint: .top, endPoint: .bottom))
    }

    private var statusLine: some View {
        Text(model.errorLine ?? model.statusLabel)
            .font(.caption2)
            .foregroundStyle(statusColor)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .padding(.horizontal, 6)
    }

    private var statusColor: Color {
        model.errorLine == nil ? Color.white.opacity(0.85) : Color.orange
    }

    private var bottomChrome: some View {
        VStack(spacing: 2) {
            if model.phase == .listening {
                listeningMeter
            }
            speakingCard
            volumePill
            mutedPill
            buttons
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 2)
        .background(LinearGradient(
            colors: [.clear, .black.opacity(0.65)],
            startPoint: .top, endPoint: .bottom))
    }

    /// No live transcript on the wrist — Speech does
    /// not exist on watchOS. The meter is the honest
    /// sign it hears you; the iPhone makes words.
    private var listeningMeter: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                ForEach(0..<7, id: \.self) { bar in
                    meterBar(bar)
                }
            }
        }
    }

    private func meterBar(_ bar: Int) -> some View {
        Capsule()
            .fill(Double(bar) / 7 < model.listeningLevel
                ? Color.orange : Color.gray.opacity(0.4))
            .frame(width: 4, height: 6 + CGFloat(bar) * 2)
    }

    /// One solid speaking card (v0.100.36): voice
    /// label + reply words in a single surface;
    /// name/status/mode layers are suppressed while
    /// it is up — Glenn's screenshot had Gus /
    /// Persona voice / Speaking / On-device layered.
    @ViewBuilder
    private var speakingCard: some View {
        if model.phase == .speaking {
            VStack(spacing: 2) {
                if let voiceLabel = model.voiceLabel {
                    Text(voiceLabel)
                        .font(.caption2).fontWeight(.bold)
                        .lineLimit(1)
                }
                if !hideMainText, let last = model.turns.last {
                    Text(last.replyText)
                        .font(.caption)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(Color.black.opacity(0.94)))
            .padding(.horizontal, 6)
        }
    }

    @ViewBuilder
    private var voiceLine: some View {
        if let voiceLabel = model.voiceLabel, model.phase == .speaking {
            Text(voiceLabel)
                .font(.caption2)
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.vertical, 2)
                .padding(.horizontal, 8)
                .background(Capsule().fill(Color.black.opacity(0.75)))
        }
    }

    @ViewBuilder
    private var replyLine: some View {
        // No reply text on the idle first screen
        // (v0.100.1); captions while speaking only.
        if !hideMainText, let last = model.turns.last,
           model.phase == .speaking {
            Text(last.replyText)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(0.75)))
                .padding(.horizontal, 6)
        }
    }

    /// Volume indicator (v0.92.13): shown for two
    /// seconds after the crown turns, then gone — a
    /// call screen, not a mixer.
    @ViewBuilder
    private var volumePill: some View {
        if model.callActive, let changed = model.volumeChangedAt,
           Date().timeIntervalSince(changed) < 2 {
            HStack(spacing: 4) {
                Image(systemName: model.callVolume == 0
                    ? "speaker.slash.fill" : "speaker.wave.2.fill")
                volumeBar
                Text("\(Int(model.callVolume * 100))%")
            }
            .font(.caption2)
            .fontWeight(.bold)
            .foregroundStyle(.white)
            .padding(.vertical, 2)
            .padding(.horizontal, 8)
            .background(Capsule().fill(Color.black.opacity(0.7)))
        }
    }

    /// Bar fills UPWARD with volume (v0.92.19):
    /// scroll up, bar up.
    private var volumeBar: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(Color.white.opacity(0.3))
                .frame(width: 5, height: 22)
            Capsule().fill(Color.white)
                .frame(width: 5, height: 22 * CGFloat(model.callVolume))
        }
    }

    @ViewBuilder
    private var mutedPill: some View {
        if model.muted {
            Text("Muted")
                .font(.caption2)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .padding(.vertical, 2)
                .padding(.horizontal, 8)
                .background(Capsule().fill(Color.red.opacity(0.85)))
        }
    }

    private var shelfSwipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                // Swipe the shelf: left for the next
                // persona, right for the one before.
                if value.translation.width < -30 {
                    model.stepPersona(by: 1, in: shelf, snapshot: snapshot)
                } else if value.translation.width > 30 {
                    model.stepPersona(by: -1, in: shelf, snapshot: snapshot)
                }
            }
    }

    private func dictationDismissed() {
        model.setListening(false)
        if model.callActive, model.phase == .idle {
            // Dictation dismissed empty mid-call ends
            // the call — silence is a hang-up.
            model.endCall()
        }
    }

    /// The portrait, full-bleed. Gus wears the
    /// operator's imported-avatar portrait when it has
    /// synced from the phone (v0.92.3, runtime sync of
    /// their own file — personal-use license, replace
    /// with a licensed avatar before App Store
    /// distribution); everyone else wears their stock
    /// portrait. The jaw pulse is amplitude-driven
    /// (viseme-lite) — true lip-sync needs a rigged
    /// model on the wrist, later work. Tap while
    /// speaking to barge in.
    private var avatar: some View {
        // Centered on both axes (v0.92.11, Glenn's field
        // report: the imported avatar sat off-center).
        // The image fills a frame exactly the screen's
        // size and is clipped to it, so the crop is
        // centered left-right AND top-bottom — for the
        // imported still and every persona portrait
        // alike. Before, an unframed scaledToFill image
        // in the bottom-aligned ZStack anchored its
        // overflow to the bottom edge, and the pulse
        // scaled from the bottom too, dragging the face
        // off center on both counts.
        GeometryReader { geo in
            Group {
                if persona.id == "gus",
                   let data = model.customAvatarData,
                   let image = UIImage(data: data) {
                    // Imported portrait fills the width
                    // (v0.100.36): head+shoulders square
                    // crop from the phone, face large,
                    // no small hooded fit.
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(persona.faceImageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
            }
            // v0.100.32 fit with safe margin: whole face
            // visible on smallest watch, never fill-crop.
            .frame(width: geo.size.width,
                   height: geo.size.height * 0.92)
            .clipped()
            .offset(y: -6)
            .frame(width: geo.size.width, height: geo.size.height)
        }
            .scaleEffect(
                x: pulse ? 1.04 : 1.0,
                y: (pulse ? 1.04 : 1.0) * (1 + model.jawLevel * 0.03),
                anchor: .center)
            .onTapGesture {
                if avatarOnly {
                    avatarOnly = false
                } else if model.phase == .speaking {
                    model.bargeIn()
                } else {
                    avatarOnly = true
                    if !avatarOnlyStay {
                        Task {
                            try? await Task.sleep(nanoseconds: 8_000_000_000)
                            if !avatarOnlyStay { avatarOnly = false }
                        }
                    }
                }
            }
            // Tap-to-talk options (v0.92.12): double-tap
            // and/or long-press the display to start a
            // call, each its own toggle in Watch
            // Settings. Crown long-press is Siri's —
            // Apple reserves it, so it is not offered.
            .onTapGesture(count: 2) {
                if model.callActive {
                    // Double-tap ends (v0.92.19): Glenn
                    // asked single-tap-to-end; single tap
                    // is barge-in, and an accidental brush
                    // ending a call is worse than one
                    // extra tap. End/X buttons also end.
                    model.endCall()
                } else if model.doubleTapCall {
                    model.startCall(to: persona)
                }
            }
            .onLongPressGesture(minimumDuration: 0.6) {
                if model.longPressCall, !model.callActive {
                    model.startCall(to: persona)
                }
            }
            .animation(
                pulse
                    ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true)
                    : .easeInOut(duration: 0.3),
                value: pulse)
            .ignoresSafeArea()
            .accessibilityLabel(persona.name)
    }

    private var buttons: some View {
        // Centered exactly (v0.92.12, Glenn's field
        // report: the row sat slightly off-center) —
        // the row takes the full width and centers its
        // three buttons in it, whatever rides above.
        HStack(spacing: 14) {
            if model.callActive {
                roundButton(systemName: "phone.down.fill", tint: .red, label: "End call") {
                    model.endCall()
                }
            } else {
                roundButton(systemName: "phone.fill", tint: .green, label: "Call") {
                    model.startCall(to: persona)
                }
            }
            roundButton(systemName: "bubble.left.fill", tint: .blue, label: "Chat") {
                openChat()
            }
            // Mic (v0.100.1, Glenn): idle it is
            // push-to-talk — tap opens dictation /
            // keyboard entry. In a call it stays the
            // field-proved mute toggle (v0.92.12):
            // slash + red + Muted pill, tap to resume.
            if model.callActive {
                roundButton(
                    systemName: model.muted ? "mic.slash.fill" : "mic.fill",
                    tint: model.muted ? .red : .orange,
                    label: model.muted ? "Unmute" : "Mute"
                ) {
                    model.toggleMute()
                }
            } else {
                roundButton(
                    systemName: "mic.fill",
                    tint: .orange,
                    label: "Push to talk"
                ) {
                    openDictation()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 4)
    }

    private func roundButton(
        systemName: String, tint: Color, label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(tint.opacity(0.85)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The dictation sheet: a focused field opens the
    /// system's own text input (dictation, scribble, or
    /// keyboard — Cancel/Done/mic, as watchOS presents
    /// it), and Send hands the words to the phone.
    private var dictationSheet: some View {
        VStack(spacing: 8) {
            Text("Talk to \(persona.name)")
                .font(.headline)
            TextField("Say it…", text: $draft)
                .focused($draftFocused)
                .onSubmit { submitDraft() }
            HStack {
                Button("Cancel") {
                    draft = ""
                    dictationOpen = false
                }
                Button("Send") { submitDraft() }
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            model.setListening(true)
            // Let the sheet land before focus asks the
            // system input to present itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                draftFocused = true
            }
        }
    }

    private func openDictation() {
        draft = ""
        dictationOpen = true
    }

    private func submitDraft() {
        let text = draft
        draft = ""
        dictationOpen = false
        model.send(text, to: persona)
    }
}

/// The chat page (v0.92.2): the recent communicator
/// exchanges, newest last — who answered, what was said,
/// what came back. The full history lives on the phone;
/// the wrist keeps the last handful.
struct WatchChatView: View {
    @ObservedObject var model: WatchCommunicatorModel

    var body: some View {
        if model.turns.isEmpty {
            VStack(spacing: 4) {
                Text("No wrist chats yet")
                    .font(.headline)
                Text("Tap Call on the communicator and say something.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 4)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.turns) { turn in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("You → \(turn.personaName)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(turn.userText)
                                    .font(.footnote)
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.blue.opacity(0.35)))
                                Text(turn.replyText)
                                    .font(.footnote)
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.35)))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(turn.id)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .onAppear {
                    if let last = model.turns.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }
}

/// The display board (v0.92.2) — the kick-it-up page:
/// the wrist as a sign. Name tag, a message, or live
/// captions of the last reply, in type big enough to
/// read across a table. Name and message are set on the
/// iPhone (Settings → Watch face) or dictated here.
struct WatchDisplayBoardView: View {
    @ObservedObject var model: WatchCommunicatorModel
    /// The phone's snapshot carries Now Playing
    /// (v0.92.13) for the board's Song mode.
    var snapshot: WatchSnapshot? = nil
    /// Double-tap / long-press on the board starts a
    /// call (v0.92.12, toggles in Watch Settings): the
    /// app switches to the communicator page and the
    /// call begins there.
    var startCall: () -> Void = {}

    enum Mode: String, CaseIterable, Identifiable {
        case nameTag = "Name"
        case message = "Message"
        case captions = "Captions"
        case image = "Image"
        case nowPlaying = "Song"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .nameTag
    /// Full-screen text (v0.92.11, Glenn): tap the big
    /// text and the board is ONLY the text — no mode
    /// pills, no Edit — tap again and the controls
    /// return. Works in every mode (Name / Msg / Caps).
    @State private var fullScreen = false
    @State private var editing = false
    @State private var keepInfo = false
    /// Wrist-down dimmed state (v0.92.12): with
    /// keep-showing on, the board holds full contrast
    /// through the dim instead of fading with it.
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @State private var draft = ""
    @FocusState private var draftFocused: Bool
    /// Delayed single tap (v0.92.19, Glenn): single tap
    /// on the board is full screen (big words,
    /// settings hidden), double tap
    /// goes to the voice call. The single tap waits a
    /// beat so a double tap can cancel it — both
    /// firing would switch mode AND start a call.
    @State private var pendingSingleTap: DispatchWorkItem?

    var body: some View {
        Group {
            if fullScreen {
                fullScreenBoard
            } else {
                board
            }
        }
        .onAppear { model.boardAppeared() }
        .onDisappear { model.boardDisappeared() }
    }

    // @ViewBuilder (v0.92.14): the image branch ends in
    // an accessibility modifier and the text branch is
    // its own opaque view — without the builder the two
    // branches have mismatching types and the archive
    // fails. Same pattern as boardImage below.
    @ViewBuilder
    private var fullScreenBoard: some View {
        if mode == .image, let data = model.boardImageData,
           let image = UIImage(data: data) {
            GeometryReader { geo in
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { boardSingleTap { fullScreen = false } }
            .simultaneousGesture(boardCallGestures)
            .accessibilityLabel("Board image. Tap to show the controls again.")
        } else {
            fullScreenText
        }
    }

    private var fullScreenText: some View {
        Text(boardText)
                .font(boardFont)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { boardSingleTap { fullScreen = false } }
                .ignoresSafeArea()
                .accessibilityLabel("\(boardText). Tap to show the controls again.")
            .foregroundStyle(boardForeground)
            .opacity(boardOpacity)
            .simultaneousGesture(boardCallGestures)
    }

    /// Tap-to-talk on the board (v0.92.12): the same
    /// toggles as the communicator display.
    private var boardCallGestures: some Gesture {
        SimultaneousGesture(
            TapGesture(count: 2).onEnded {
                pendingSingleTap?.cancel()
                pendingSingleTap = nil
                if model.doubleTapCall, !model.callActive { startCall() }
            },
            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                if model.longPressCall, !model.callActive { startCall() }
            })
    }

    private var board: some View {
        // v0.100.25 (Glenn screenshot): the board VStack
        // overflowed — mode pills (Name/Message/…) pushed
        // off the top, Keep-showing toggle collided with
        // the page dots. Compact spacing, center yields,
        // trailing room for the dots; pills stay visible.
        VStack(spacing: 3) {
            // Mode pills (v0.92.20, Glenn): slideable
            // pill buttons at the top — NOT arrows.
            // The row scrolls horizontally, every label
            // whole (fixedSize, no truncation), and the
            // picked pill scrolls itself into view.
            VStack(spacing: 3) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Mode.allCases) { option in
                                Button {
                                    mode = option
                                } label: {
                                    Text(option.rawValue)
                                        .font(.caption)
                                        .fontWeight(mode == option ? .bold : .regular)
                                        .lineLimit(1)
                                        .fixedSize()
                                        .padding(.vertical, 5)
                                        .padding(.horizontal, 10)
                                        .background(Capsule().fill(
                                            mode == option
                                                ? Color.accentColor
                                                : Color.gray.opacity(0.35)))
                                        .foregroundStyle(.white)
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .id(option)
                                .accessibilityLabel("Board mode \(option.rawValue)")
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .onChange(of: mode) { _, picked in
                        withAnimation { proxy.scrollTo(picked, anchor: .center) }
                    }
                }
                Text("Tap for full screen · double-tap to call")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            if mode == .image {
                boardImage
            } else {
                boardCenterText
            }

            // Keep-showing (v0.92.12): the jewelry case.
            // Honest copy — watchOS owns brightness.
            // v0.100.25 (Glenn): details behind ⓘ tap —
            // helper text dominated, pills vanished.
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    Toggle("Keep showing", isOn: $model.boardAlwaysOn)
                        .font(.caption)
                    Button { keepInfo = true } label: {
                        Image(systemName: "info.circle")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("About Keep showing")
                }
                if let note = model.boardSessionNote {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 4)

            if mode != .captions && mode != .image && mode != .nowPlaying {
                Button("Edit") {
                    draft = mode == .nameTag ? model.board.nameTag : model.board.message
                    editing = true
                }
                .controlSize(.small)
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 14)
        .sheet(isPresented: $editing) {
            VStack(spacing: 8) {
                Text(mode.rawValue)
                    .font(.headline)
                TextField(mode == .nameTag ? "Your name" : "Your message", text: $draft)
                    .focused($draftFocused)
                    .onSubmit { saveDraft() }
                HStack {
                    Button("Cancel") { editing = false }
                    Button("Save") { saveDraft() }
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    draftFocused = true
                }
            }
        }
        .sheet(isPresented: $keepInfo) {
            VStack(spacing: 6) {
                Text("Keep showing").font(.headline)
                Text("Keeps the board front and full-contrast. watchOS still dims the screen on its own schedule — no app can force it bright. Uses more battery.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                Button("Done") { keepInfo = false }
            }
            .padding(.horizontal, 6)
        }
    }

    /// Single tap, delayed so double-tap-to-call wins.
    private func boardSingleTap(_ action: @escaping () -> Void) {
        pendingSingleTap?.cancel()
        let work = DispatchWorkItem { action() }
        pendingSingleTap = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private var boardCenterText: some View {
        Text(boardText)
            .font(boardFont)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.35)
            .frame(maxWidth: .infinity, maxHeight: 76)
            .padding(.horizontal, 4)
            .foregroundStyle(boardForeground)
            .opacity(boardOpacity)
            .contentShape(Rectangle())
            .onTapGesture { boardSingleTap { fullScreen = true } }
            .simultaneousGesture(boardCallGestures)
            .accessibilityLabel("\(boardText). Tap for full screen. Double-tap to call.")
    }

    /// The synced photo/logo (v0.92.12), full-bleed
    /// in the board's center; tap for true full
    /// screen. No image yet says where to pick one.
    @ViewBuilder
    private var boardImage: some View {
        if let data = model.boardImageData,
           let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture { boardSingleTap { fullScreen = true } }
                .simultaneousGesture(boardCallGestures)
                .accessibilityLabel("Board image. Tap for full screen. Double-tap to call.")
        } else {
            Text("Pick a board image on iPhone: Settings → Watch face")
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
                .onTapGesture { boardSingleTap { fullScreen = true } }
                .simultaneousGesture(boardCallGestures)
        }
    }

    /// Full contrast while keep-showing is on, even
    /// in the wrist-down dim; otherwise the board
    /// fades politely with the system.
    private var boardForeground: Color {
        model.boardAlwaysOn ? .white : .primary
    }

    private var boardOpacity: Double {
        luminanceReduced && !model.boardAlwaysOn ? 0.8 : 1
    }

    private var boardText: String {
        switch mode {
        case .nameTag:
            return model.board.nameTag.isEmpty
                ? "Set your name tag on iPhone or tap Edit"
                : model.board.nameTag
        case .message:
            return model.board.message.isEmpty
                ? "Set a message on iPhone or tap Edit"
                : model.board.message
        case .captions:
            return model.turns.last?.replyText ?? "Captions appear after a reply"
        case .image:
            return "Board image"
        case .nowPlaying:
            // Text only, never artwork (v0.92.13).
            // Apple Music is the only source iOS
            // shares; anything else honestly reads
            // as nothing playing.
            guard let title = snapshot?.nowPlayingTitle, !title.isEmpty else {
                // Honest reason (v0.92.16): off, denied,
                // and truly nothing playing are different
                // facts and now read differently.
                switch snapshot?.nowPlayingState {
                case "off":
                    return "Song is off — turn it on in iPhone Settings → Watch face"
                case "denied":
                    return "Music access not granted — allow it in iPhone Settings → Privacy → Media & Apple Music"
                default:
                    return "Nothing playing in Apple Music"
                }
            }
            if let artist = snapshot?.nowPlayingArtist, !artist.isEmpty {
                return "\(title) — \(artist)"
            }
            return title
        }
    }

    /// Board type (v0.92.20, Glenn): family, size,
    /// and weight are picked on the iPhone (Settings
    /// → Watch face) and ride the snapshot here.
    /// Captions run smaller than the sign modes.
    private var boardFont: Font {
        let base = snapshot?.boardFontSize ?? 36
        let size = mode == .captions ? base * 0.6 : base
        return IconformFont.board(
            family: snapshot?.boardFontFamily ?? "default",
            size: size,
            weight: snapshot?.boardFontWeight ?? "bold")
    }

    private func saveDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .nameTag {
            model.setBoard(nameTag: text)
        } else {
            model.setBoard(message: text)
        }
        editing = false
    }
}

/// Watch Settings (v0.92.12): the jewelry/communicator
/// options, each a toggle kept on the wrist — usage
/// will tell which survive. Crown long-press is not
/// offered: Apple reserves it for Siri, and no app
/// can claim it, said here rather than implied away.
struct WatchSettingsView: View {
    @ObservedObject var model: WatchCommunicatorModel
    @AppStorage("gus.watch.avatarOnlyStay") private var avatarOnlyStay = false
    @AppStorage("gus.watch.hideMainText") private var hideMainText = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Settings")
                    .font(.headline)
                Toggle("Double-tap to call", isOn: $model.doubleTapCall)
                Toggle("Long-press to call", isOn: $model.longPressCall)
                Toggle("Call tones", isOn: $model.chirpOnCallStart)
                Toggle("Board keep showing", isOn: $model.boardAlwaysOn)
                Toggle("Start call on open", isOn: $model.launchIntoCall)
                Toggle("Avatar only stays on", isOn: $avatarOnlyStay)
                Toggle("Hide text on main screen", isOn: $hideMainText)
                Text("Tap the avatar to see only the avatar — buttons and text go away; tap again to bring them back. Avatar only stays on keeps it that way until you tap; off, it returns on its own after a few seconds. Hide text on main screen keeps the avatar clear of words when no call is running. Double-tap or long-press the avatar or the display board to start a call. Call tones: communicator chirp when a call opens, closing chirp when it ends — same on iPhone and Mac. Silent? Watch media volume is separate from the crown — raise it in Watch Settings → Sounds & Haptics. Keep showing holds the board front and full-contrast; watchOS still dims on its own schedule, and it uses more battery. To leave GUS, press the Digital Crown — watchOS doesn't let apps quit themselves, so there is no X to hunt for. Holding the Digital Crown is Siri's — Apple reserves it, so GUS can't use it. Start call on open begins a voice call the moment GUS opens — say \"open GUS\" to Siri on a chest-worn watch and the line is already open. During a call the crown turns the reply volume instead of paging; pages come back when the call ends. The board's Song mode shows the Apple Music track from your iPhone as text — turn it on in iPhone Settings → Watch face; iOS does not share other apps' music with GUS.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Version footer (v0.100.1, Glenn): so
                // the wrist itself says which build it
                // runs — no guessing after an update.
                Text(Self.versionLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 4)
        }
    }

    private static var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "GUS Watch v\(version) (\(build))"
    }
}

/// Crown-as-volume (v0.92.13), split out v0.93.8
/// for the type checker: focused only while a call
/// runs, so outside a call the crown pages as
/// before and inside one it is volume.
private struct CrownVolumeModifier: ViewModifier {
    @ObservedObject var model: WatchCommunicatorModel
    @Binding var crownRaw: Double
    var crownFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content
            .focusable(model.callActive)
            .focused(crownFocused)
            .digitalCrownRotation(
                $crownRaw, from: 0, through: 1, by: 0.05,
                sensitivity: .medium, isContinuous: false,
                isHapticFeedbackEnabled: true)
            .onChange(of: crownRaw) { _, value in
                if model.callActive { model.setCallVolume(Float(value)) }
            }
            .onChange(of: model.callActive) { _, active in
                crownRaw = Double(model.callVolume)
                crownFocused.wrappedValue = active
            }
    }
}
