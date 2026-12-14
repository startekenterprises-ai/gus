import SwiftUI
import UIKit

/// The wrist communicator (v0.92.2), Muse-pattern and
/// kicked up a notch: the persona's portrait fills the
/// screen, three round buttons ride the bottom — Call,
/// Chat, Mic — and where Muse has one assistant, the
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

    @State private var dictationOpen = false
    @State private var draft = ""
    @FocusState private var draftFocused: Bool
    @State private var pulse = false

    private var shelf: [WatchPersona] { model.shelf(from: snapshot) }
    private var persona: WatchPersona {
        model.selectedPersona(in: shelf, snapshot: snapshot)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            avatar
            // Name + status ride a top scrim, off the face
            // (v0.92.10, Glenn's screenshot: text sat across
            // the avatar's mouth).
            VStack(spacing: 0) {
                VStack(spacing: 1) {
                    Text(persona.name).font(.headline)
                    Text(model.errorLine ?? model.phase.label)
                        .font(.caption2)
                        .foregroundStyle(model.errorLine == nil ? Color.white.opacity(0.85) : Color.orange)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
                .padding(.bottom, 10)
                .background(LinearGradient(
                    colors: [.black.opacity(0.65), .clear],
                    startPoint: .top, endPoint: .bottom))
                Spacer()
            }
            VStack(spacing: 2) {
                if model.phase == .listening {
                    // No live transcript on the wrist —
                    // Speech does not exist on watchOS.
                    // The meter is the honest sign it
                    // hears you; the iPhone makes words.
                    VStack(spacing: 2) {
                        HStack(spacing: 3) {
                            ForEach(0..<7, id: \.self) { bar in
                                Capsule()
                                    .fill(Double(bar) / 7 < model.listeningLevel
                                        ? Color.orange : Color.gray.opacity(0.4))
                                    .frame(width: 4, height: 6 + CGFloat(bar) * 2)
                            }
                        }
                        Text("Your iPhone turns this into words")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .shadow(color: .black.opacity(0.7), radius: 3)
                    }
                }
                if let voiceLabel = model.voiceLabel, model.phase == .speaking {
                    Text(voiceLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .shadow(color: .black.opacity(0.7), radius: 3)
                }
                if let last = model.turns.last, model.phase == .speaking || model.phase == .idle {
                    Text(last.replyText)
                        .font(.caption)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 6)
                        .shadow(color: .black.opacity(0.8), radius: 3)
                }
                buttons
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .padding(.bottom, 2)
            .background(LinearGradient(
                colors: [.clear, .black.opacity(0.65)],
                startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea(edges: .bottom)
        .gesture(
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
        )
        .sheet(isPresented: $dictationOpen, onDismiss: {
            model.setListening(false)
            if model.callActive, model.phase == .idle {
                // Dictation dismissed empty mid-call ends
                // the call — silence is a hang-up.
                model.endCall()
            }
        }) {
            dictationSheet
        }
        .onChange(of: model.needsDictation) { _, needs in
            if needs {
                model.needsDictation = false
                openDictation()
            }
        }
        .onChange(of: model.phase) { _, phase in
            pulse = phase == .speaking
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
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(persona.faceImageName)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
            .scaleEffect(
                x: pulse ? 1.04 : 1.0,
                y: (pulse ? 1.04 : 1.0) * (1 + model.jawLevel * 0.03),
                anchor: .center)
            .onTapGesture { model.bargeIn() }
            .animation(
                pulse
                    ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true)
                    : .easeInOut(duration: 0.3),
                value: pulse)
            .ignoresSafeArea()
            .accessibilityLabel(persona.name)
    }

    private var buttons: some View {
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
            roundButton(systemName: "mic.fill", tint: .orange, label: "Talk") {
                openDictation()
            }
        }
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
                Text("Tap the mic on the communicator and say something.")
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

    enum Mode: String, CaseIterable, Identifiable {
        case nameTag = "Name"
        case message = "Msg"
        case captions = "Caps"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .nameTag
    /// Full-screen text (v0.92.11, Glenn): tap the big
    /// text and the board is ONLY the text — no mode
    /// pills, no Edit — tap again and the controls
    /// return. Works in every mode (Name / Msg / Caps).
    @State private var fullScreen = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var draftFocused: Bool

    var body: some View {
        if fullScreen {
            Text(boardText)
                .font(boardFont)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { fullScreen = false }
                .ignoresSafeArea()
                .accessibilityLabel("\(boardText). Tap to show the controls again.")
        } else {
            board
        }
    }

    private var board: some View {
        VStack(spacing: 6) {
            // Segmented style is unavailable on watchOS;
            // three capsule buttons give the same one-tap
            // mode switch in a watch-native shape.
            HStack(spacing: 4) {
                ForEach(Mode.allCases) { option in
                    Button(option.rawValue) { mode = option }
                        .font(.caption2)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .background(
                            Capsule().fill(
                                mode == option
                                    ? Color.accentColor
                                    : Color.gray.opacity(0.3)))
                        .foregroundStyle(
                            mode == option ? Color.white : Color.primary)
                        .buttonStyle(.plain)
                }
            }

            Spacer()
            Text(boardText)
                .font(boardFont)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
                .onTapGesture { fullScreen = true }
                .accessibilityLabel("\(boardText). Tap for full screen.")
            Spacer()

            if mode != .captions {
                Button("Edit") {
                    draft = mode == .nameTag ? model.board.nameTag : model.board.message
                    editing = true
                }
                .controlSize(.small)
            }
        }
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
        }
    }

    private var boardFont: Font {
        switch mode {
        case .nameTag: return .title
        case .message: return .title3
        case .captions: return .headline
        }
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
