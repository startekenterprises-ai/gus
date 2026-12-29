import PhotosUI
import ShieldKit
import SwiftUI
import UIKit

/// The chat's bottom sentinel frame (v0.91.4), reported in
/// the scroll view's named coordinate space so the view can
/// tell "reading history" from "at the latest" — the
/// jump-to-bottom arrow's whole input. A preference key
/// because the deployment target (iOS 17) predates
/// onScrollGeometryChange.
private struct ChatBottomFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

/// Chat — the typed surface (v0.16.0; the scaffold shell's
/// promise kept). Same sign-in, same brains, same Shield as
/// the call: a message goes to the on-device brain when the
/// brain picker says on-device, and to the core's chat
/// channel when it says Core. Every message and every reply
/// passes the Shield gate with a receipt, exactly as call
/// turns do — blocked words never reach a brain, quarantined
/// words wait for the operator's one-time OK, and one plain
/// Shield line under each exchange says what happened, with
/// the receipts a tap away.
///
/// Photos are the one attachment: they DELIVER in Core
/// mode (v0.24.0) — the image rides the chat submission to
/// the Mac, whose brain receives it as image input; the
/// core's transcript records the photo count, never the
/// image. The on-device brains are text-only, so a photo
/// message in on-device mode is not dispatched at all: the
/// note on the message says so in plain words at send time —
/// never a silent drop, never a pretend delivery. The photo
/// button stays disabled until a core is connected.
///
/// History is ONE conversation across phone and Mac
/// (v0.26.0): every message is born as a record in the
/// phone's durable sync store (ChatHistoryStore) and merges
/// with the core's transcript by union — per-message IDs,
/// causal ordering, no duplicates, nothing lost. Offline
/// chats are simply store records that haven't synced yet;
/// they flow to the desk on the next exchange with no
/// action from the operator.
///
/// Chat is home (v0.29.0): the Call tab is gone — the call
/// is a full-screen cover from this view's header phone
/// button — and message text is selectable, copyable, and
/// shareable, with a Share conversation export in the
/// header. Copy and share always move the displayed text.
///
/// Privacy (v0.34.0): history can be DELETED — per message
/// from its menu, or all of it in Settings → Privacy — and
/// deletion is a synced fact (a tombstone), so it lands on
/// the Mac too; and INCOGNITO (the eye-slash in the header)
/// runs a conversation that is never stored, never synced,
/// and gone when you leave it, with Shield still scanning
/// every word in the moment.
struct ChatView: View {
    /// Extra bottom room that clears the floating tab
    /// bar's pill (v0.17.4) — the Call screen's figure,
    /// from the same 0.17.3 screenshot.
    private static let tabBarClearance: CGFloat = 72

    @StateObject private var model = ChatModel()
    /// RootView's identity session (v0.35.0): the hamburger
    /// menu's Settings door presents the full Settings view,
    /// which is built over this model — the same instance
    /// the launch gate and (through v0.34.0) the Settings
    /// tab used, passed in rather than rebuilt.
    @ObservedObject var session: SessionModel
    /// The hamburger menu's sheet (v0.35.0; About rode
    /// here too until v0.58.1 moved it into Settings for
    /// good — the bottom of the Settings form is its only
    /// door now).
    @State private var showSettings = false
    /// The slide-out drawer (v0.50.0): the hamburger
    /// opens this now, not a pop-up menu — the
    /// conversations list with New Chat, and Settings
    /// behind the cog at the drawer's bottom (Glenn's
    /// Muse/Grok direction, 2026-11-28).
    @State private var showDrawer = false
    /// Where the drawer asked the conversation to scroll
    /// (v0.50.0): an exchange's first message id, consumed
    /// by the ScrollViewReader's onChange below.
    @State private var drawerScrollTarget: UUID?
    /// The persona pick, observed (v0.32.0): the header's
    /// face and name derive from LocalBrain at render time,
    /// and this observation is what makes a carousel pick
    /// redraw them the moment it lands — through v0.31.0
    /// nothing here watched the pick, so the name lagged
    /// until the next message forced a redraw (Glenn,
    /// 2026-11-27).
    @ObservedObject private var personaSelection = PersonaSelection.shared
    /// The created personas, observed (v0.44.0): the
    /// debate menus enumerate the whole shelf
    /// (LocalBrain.allPersonas), and this observation is
    /// what makes a persona created or deleted in the
    /// Personas picker (tap the avatar in Chat) appear in — or leave — those menus
    /// without waiting for some other redraw.
    @ObservedObject private var customPersonas = CustomPersonaStore.shared
    /// Incognito, observed (v0.34.0): the toggle, the
    /// banner, and the mode line all render from the one
    /// shared flag the model and the call session read.
    @ObservedObject private var incognitoMode = IncognitoMode.shared
    /// Leaving incognito discards the conversation — the
    /// confirm is the last chance to stay.
    @State private var confirmLeaveIncognito = false
    @State private var expandedExchanges: Set<UUID> = []
    @FocusState private var composerFocused: Bool
    /// The call, presented as a full-screen cover from the
    /// header's phone button (v0.29.0 — Chat is home now;
    /// there is no Call tab). Ending the call dismisses
    /// the cover back here.
    @State private var showCall = false
    /// The persona picker sheet, behind the header's
    /// avatar (v0.30.0): the face at the top is the door
    /// to switching personas.
    @State private var showPersonaPicker = false
    /// The library picker's presentation, behind the
    /// composer's + menu (v0.62.0): the menu's photo door
    /// sets this, and the .photosPicker modifier below
    /// the composer presents the picker's sheet.
    @State private var showPhotoPicker = false
    /// Pin a task in chat (v0.86.0): the sheet behind
    /// the pin bar — same ordering as the call sheet.
    @State private var showChatPinSheet = false
    /// Jump-to-bottom (v0.91.4): whether the scroll view is
    /// at (or near) the latest message, from the bottom
    /// sentinel's frame; and how many messages arrived while
    /// it wasn't — the arrow's badge. While scrolled up, new
    /// replies no longer yank the history away; the arrow
    /// (with its count) is the way back down.
    @State private var chatAtBottom = true
    @State private var chatUnseenCount = 0
    @State private var chatPinDraft = ""
    @FocusState private var chatPinFocused: Bool

    /// The last message of each exchange — the Shield line
    /// renders under it, once per exchange.
    private var exchangeTailIDs: Set<UUID> {
        var tails: Set<UUID> = []
        var seen: Set<UUID> = []
        for message in model.messages.reversed() {
            if seen.insert(message.exchangeID).inserted {
                tails.insert(message.id)
            }
        }
        return tails
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                headerAvatar

                // The mode switch (v0.50.0, Glenn: the
                // On-device ↔ Core choice was buried in
                // Settings and hard to find). A segmented
                // control right under the header — it
                // writes the ONE persisted preference
                // (CallMode.preferred, the same state the
                // Settings picker and the call screen's
                // mode menu write) through
                // ChatModel.setMode, which applies it to
                // this model at once: no parallel state,
                // and the next message already runs in the
                // picked mode. While incognito is on the
                // switch sleeps: incognito is on-device by
                // construction, and the caption below says
                // so.
                Picker("Brain", selection: Binding(
                    get: { model.mode },
                    set: { model.setMode($0) }
                )) {
                    Text("On-device").tag(CallMode.onDevice)
                    Text("Core").tag(CallMode.core)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .disabled(incognitoMode.isOn)
                .opacity(incognitoMode.isOn ? 0.5 : 1)
                .accessibilityLabel("Brain — on this iPhone, or your GUS core")

                Text(incognitoMode.isOn
                     ? "Incognito — on this iPhone only; nothing is saved or sent to your Mac."
                     : model.mode == .onDevice
                     ? "On-device — the brain lives on this iPhone."
                     : "Core — replies come from your GUS core.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    // Clearance under the caption (v0.85.0):
                    // the first history row never crowds
                    // the mode line's descenders.
                    .padding(.bottom, 6)

                // v0.62.0: the compact DEFCON pill that sat
                // here (v0.35.0–v0.61.0) is GONE from Chat —
                // the header was crowded, and the level now
                // rides as a small badge on the Shield tab
                // itself (RootView), with the full status
                // one tap away inside the hub, where it has
                // always lived. Nothing about protection
                // changes; only where its number shows.

                if incognitoMode.isOn {
                    incognitoBanner
                }

                pinBar

                debateBar

                ScrollViewReader { proxy in
                    GeometryReader { outer in
                    ScrollView {
                      VStack(alignment: .leading, spacing: 12) {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if model.messages.isEmpty {
                                Text("Nothing here yet — type below, or tap the phone button up top to talk. This is the same GUS, in text.")
                                    .font(.callout)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 48)
                            }
                            ForEach(model.messages) { message in
                                messageRow(message)
                                if exchangeTailIDs.contains(message.id) {
                                    shieldLine(for: message.exchangeID)
                                }
                            }
                            if model.isBrainSwitching {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Switching brains…")
                                        .font(.callout)
                                        .foregroundColor(.secondary)
                                }
                                .id("switching")
                            }
                            if model.isReplying {
                                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                                    let elapsed = max(0, Int(ctx.date.timeIntervalSince(model.replyStartedAt)))
                                    let dots = String(repeating: ".", count: (elapsed % 3) + 1)
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text("\(model.activityNote)\(dots)  \(elapsed)s")
                                            .font(.callout)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .id("thinking")
                            }
                        }
                            // The bottom sentinel (v0.91.4; v0.100.8
                            // moved OUTSIDE LazyVStack — lazy
                            // de-instantiation when scrolled far up
                            // froze chatAtBottom=true and the jump
                            // button never appeared, Glenn field).
                            Color.clear
                                .frame(height: 1)
                                .id("chat-bottom")
                                .background(
                                    GeometryReader { geo in
                                        Color.clear.preference(
                                            key: ChatBottomFrameKey.self,
                                            value: geo.frame(in: .named("chatScroll")))
                                    })
                      }
                        .padding(16)
                    }
                    .coordinateSpace(name: "chatScroll")
                    .onPreferenceChange(ChatBottomFrameKey.self) { frame in
                        // Near enough counts as at the
                        // bottom: the arrow is for reading
                        // history, not for a one-line gap.
                        let atBottom = frame.maxY <= outer.size.height + 90
                        if atBottom {
                            chatUnseenCount = 0
                        }
                        chatAtBottom = atBottom
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if !chatAtBottom {
                            jumpToBottomButton(proxy)
                        }
                    }
                    // Keyboard dismissal (v0.85.0): drag the
                    // history and the keyboard follows the
                    // finger down; a tap on the history
                    // resigns it too, so reading and
                    // copy-paste get the whole screen. The
                    // tap is SIMULTANEOUS, never exclusive:
                    // long-press selection and the bubbles'
                    // context menus keep their gestures.
                    .scrollDismissesKeyboard(.interactively)
                    .simultaneousGesture(
                        TapGesture().onEnded { composerFocused = false })
                    .onChange(of: model.messages.count) { oldCount, newCount in
                        guard let last = model.messages.last else { return }
                        // v0.91.4: your own message always
                        // lands in view; a reply arriving
                        // while you read history waits under
                        // the jump arrow's badge instead of
                        // yanking the scroll away.
                        if chatAtBottom || last.role == .user {
                            chatUnseenCount = 0
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        } else if newCount > oldCount {
                            chatUnseenCount += newCount - oldCount
                        }
                    }
                    .onChange(of: model.isReplying) { _, replying in
                        if replying {
                            withAnimation { proxy.scrollTo("thinking", anchor: .bottom) }
                        }
                    }
                    // The drawer's jump (v0.50.0): a tapped
                    // conversation entry scrolls its first
                    // message to the top, then the target is
                    // spent — set back to nil so the same
                    // entry can be tapped again later.
                    .onChange(of: drawerScrollTarget) { _, target in
                        if let target {
                            withAnimation { proxy.scrollTo(target, anchor: .top) }
                            drawerScrollTarget = nil
                        }
                    }
                    }
                }

                Divider()
                composer
            }
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
            // The header (v0.29.0): share the conversation,
            // and the call button — Muse's shape, a phone
            // in the chat header instead of a Call tab.
            // v0.30.0: the avatar sat at the top-left, and
            // tapping it opened the persona picker; the call
            // button now STARTS the call (the cover passes
            // autoStart) — one tap, like Muse's.
            // v0.31.0: the avatar moves to the top CENTER of
            // the screen, large (headerAvatar above) — the
            // small toolbar chip is gone so the face shows
            // once, not twice.
            .toolbar {
                // v0.35.0: the hamburger, top-left (Glenn's
                // direction — the Muse-app arrangement):
                // New chat, the full Settings, and About move
                // up here, and Settings leaves the tab bar.
                // v0.58.1: About no longer rides along — it
                // lives at the bottom of Settings now.
                // v0.50.0: the hamburger opens the slide-out
                // DRAWER (chatDrawer, below) instead of a
                // pop-up menu — the conversations list, with
                // Settings behind the cog at the drawer's
                // bottom. The doors themselves are unchanged:
                // the same sheets, the same startNewChat.
                // The incognito toggle keeps its place beside
                // it — the two share the leading group.
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        showDrawer = true
                    } label: {
                        Image(systemName: "line.3.horizontal")
                    }
                    .accessibilityLabel("Menu")
                    // v0.34.0: incognito — the ghost affordance
                    // other apps taught (an eye-slash: this
                    // conversation is not being kept). Filled
                    // while it's on.
                    Button {
                        if incognitoMode.isOn {
                            confirmLeaveIncognito = true
                        } else {
                            model.setIncognito(true)
                        }
                    } label: {
                        Image(systemName: incognitoMode.isOn ? "eye.slash.fill" : "eye.slash")
                    }
                    .accessibilityLabel(incognitoMode.isOn ? "Leave incognito" : "Start an incognito chat")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: model.exportText()) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(model.exportText().isEmpty)
                    .accessibilityLabel("Share conversation")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCall = true
                    } label: {
                        Image(systemName: "phone.fill")
                    }
                    .accessibilityLabel("Call GUS")
                }
            }
            .fullScreenCover(isPresented: $showCall) {
                CallView(autoStart: true)
            }
            .sheet(isPresented: $showPersonaPicker) {
                PersonaPickerSheet()
            }
            // The hamburger's door (v0.35.0): the FULL
            // Settings view (its own navigation stack, the
            // same instance RootView's gate uses) in a sheet
            // with its own Done, the picker sheet's house
            // pattern. v0.58.1: the About sheet that rode
            // beside it is gone — About lives at the bottom
            // of that Settings view now, one door only.
            .sheet(isPresented: $showSettings) {
                SettingsSheet(session: session)
            }
            // The drawer (v0.50.0): an overlay over the
            // whole chat surface, nav bar included — a
            // scrim and the panel sliding in from the left.
            .overlay {
                if showDrawer {
                    chatDrawer
                }
            }
            .animation(.easeInOut(duration: 0.25), value: showDrawer)
            // Leaving incognito is destructive by design —
            // the conversation was never saved, so there is
            // nothing to keep and no undo to offer. The
            // confirm exists so the discard is a decision,
            // never a slip.
            .confirmationDialog(
                "Leave incognito?",
                isPresented: $confirmLeaveIncognito
            ) {
                Button("Leave incognito", role: .destructive) {
                    model.setIncognito(false)
                }
                Button("Stay in incognito", role: .cancel) {}
            } message: {
                Text("This conversation was never saved — leaving incognito makes it disappear for good.")
            }
            .onAppear { model.refreshMode() }
            .sheet(isPresented: $showChatPinSheet) { chatPinSheet }
        }
    }

    /// The floating jump-to-bottom arrow (v0.91.4): shown
    /// only while scrolled up into history, badged with how
    /// many messages arrived meanwhile. One tap returns to
    /// the latest and clears the count.
    private func jumpToBottomButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            chatUnseenCount = 0
            withAnimation {
                if model.isReplying {
                    proxy.scrollTo("thinking", anchor: .bottom)
                } else if let last = model.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                } else {
                    proxy.scrollTo("chat-bottom", anchor: .bottom)
                }
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Label("Latest", systemImage: "chevron.down")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Capsule().fill(Color.secondary.opacity(0.22)))
                if chatUnseenCount > 0 {
                    Text("\(chatUnseenCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor))
                        .offset(x: 6, y: -6)
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.trailing, 16)
        .padding(.bottom, 12)
        .accessibilityLabel(chatUnseenCount > 0
            ? "Jump to the latest message — \(chatUnseenCount) new"
            : "Jump to the latest message")
    }

    /// The incognito banner (v0.34.0): while incognito is
    /// on, this strip never leaves the screen — the mode
    /// must be unmistakable at a glance, and the bargain is
    /// stated here, before the first word is typed: never
    /// saved, gone when you leave. Inverted colors on
    /// purpose (it reads dark in light mode, light in dark
    /// mode) so it can never blend into the conversation.
    private var incognitoBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash.fill")
            Text("Incognito — this conversation is never saved and disappears when you leave incognito.")
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer()
            Button("Leave") { confirmLeaveIncognito = true }
                .fontWeight(.semibold)
        }
        .font(.caption)
        .foregroundColor(Color(UIColor.systemBackground))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary)
        .padding(.top, 8)
    }

    // MARK: - Drawer (v0.50.0)

    /// One row of the drawer's conversation list: an
    /// exchange of the ONE continuous history (see
    /// startNewChat's honesty note — GUS has no separate
    /// threads to list), titled by its first user words.
    private struct ConversationEntry: Identifiable {
        let exchangeID: UUID
        let firstMessageID: UUID
        let title: String
        let count: Int
        var id: UUID { exchangeID }
    }

    /// The drawer's rows, newest exchange first. Notices
    /// are session ephemera, not conversation, and never
    /// become rows; a photo-first exchange titles itself
    /// "Photo", matching the export's convention.
    private var conversationEntries: [ConversationEntry] {
        var order: [UUID] = []
        var firstID: [UUID: UUID] = [:]
        var firstUserText: [UUID: String] = [:]
        var counts: [UUID: Int] = [:]
        for message in model.messages where message.role != .notice {
            if counts[message.exchangeID] == nil {
                order.append(message.exchangeID)
                firstID[message.exchangeID] = message.id
            }
            counts[message.exchangeID, default: 0] += 1
            if message.role == .user, firstUserText[message.exchangeID] == nil {
                firstUserText[message.exchangeID] =
                    message.text.isEmpty ? "Photo" : message.text
            }
        }
        return order.reversed().map { exchangeID in
            ConversationEntry(
                exchangeID: exchangeID,
                firstMessageID: firstID[exchangeID] ?? exchangeID,
                title: String((firstUserText[exchangeID] ?? "Conversation").prefix(90)),
                count: counts[exchangeID] ?? 0)
        }
    }

    /// The slide-out drawer (v0.50.0, Glenn's direction
    /// from his Muse and Grok screenshots): New Chat at
    /// the top, the conversations under it, and — the
    /// Muse arrangement — the Settings cog at the
    /// BOTTOM, with About beside it. Tapping a
    /// conversation closes the drawer and scrolls that
    /// exchange to the top of the chat (the one history
    /// is a single scroll; an entry is a place in it, not
    /// a separate thread — startNewChat's notice says
    /// the same). The sheets the rows open are the
    /// v0.35.0 doors, unchanged. v0.58.1: the About row
    /// that sat beside the cog is gone — About lives at
    /// the bottom of Settings now (Glenn's Perplexity
    /// direction), so the cog is the drawer's only
    /// footer door.
    private var chatDrawer: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { showDrawer = false }
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    showDrawer = false
                    model.startNewChat()
                } label: {
                    Label("New chat", systemImage: "square.and.pencil")
                        .font(.headline)
                        .foregroundColor(.primary)
                }
                .padding(16)

                // v0.62.0: Start a debate's drawer door —
                // it moved out of the chat header to right
                // under New chat (the composer's + menu is
                // its other door). Offered only while no
                // debate runs; a running debate is ended
                // from its own bar in Chat.
                if !model.debateActive {
                    Button {
                        showDrawer = false
                        model.startDebate()
                    } label: {
                        Label("Start a debate — two personas", systemImage: "person.2.wave.2")
                            .font(.headline)
                            .foregroundColor(.primary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }

                Divider()

                Text("Conversations")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 4)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if conversationEntries.isEmpty {
                            Text("Nothing yet — your conversation will appear here.")
                                .font(.callout)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                        }
                        ForEach(conversationEntries) { entry in
                            Button {
                                showDrawer = false
                                drawerScrollTarget = entry.firstMessageID
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title)
                                        .font(.callout)
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(entry.count == 1 ? "1 message" : "\(entry.count) messages")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                Button {
                    showDrawer = false
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .frame(width: 300)
            .frame(maxHeight: .infinity)
            .background(Color(UIColor.systemBackground))
            .shadow(radius: 12)
        }
        .transition(.move(edge: .leading))
    }

    // MARK: - Header avatar + debate bar (v0.31.0)

    /// The face at the top center of Chat (v0.31.0, Glenn:
    /// personas a bit larger, top center): the ACTIVE
    /// persona's own portrait, large, with its name — a tap
    /// opens the persona picker. In Debate mode the two
    /// debaters stand here instead, a size down, named.
    @ViewBuilder
    private var headerAvatar: some View {
        if model.debateActive {
            HStack(alignment: .top, spacing: 32) {
                debaterFace(slot: 0)
                debaterFace(slot: 1)
            }
            .padding(.top, 10)
        } else {
            VStack(spacing: 2) {
            Button {
                showPersonaPicker = true
            } label: {
                VStack(spacing: 4) {
                    ActivePersonaAvatarView(side: 92)
                    Text(activePersonaDisplayName)
                        .font(.callout)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                    // The brain line (v0.62.0, Glenn: while
                    // using a persona it was tough to
                    // remember which brain it runs): the
                    // brain in use and its actual model,
                    // muted, under the name — the same
                    // per-persona resolution dispatch
                    // answers with, so the line can't name
                    // a brain the persona isn't using. The
                    // persona's own toggle (its brain card)
                    // can put the line away; it defaults on.
                    // On-device only: in Core mode the brain
                    // in use is the core's, and the mode
                    // caption below already says so — a line
                    // naming a local brain there would lie.
                    if model.mode == .onDevice,
                       PersonaBrainLine.showsLine(forPersona: LocalBrain.activeStarter?.id) {
                        // v0.100.32 one model truth: header
                        // shows Running now (loaded), Next
                        // turn labeled only when different —
                        // never the next pick unlabeled.
                        Text(ActiveBrain.runningNowLine)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose persona")
            // Brain pull-down (v0.92.16, Glenn): switch
            // brains from the chat header, outside the
            // persona button so the menu is its own
            // control; downloaded only, next message
            // loads it.
            if model.mode == .onDevice {
                BrainPullDown()
            }
            }
            .padding(.top, 10)
        }
    }

    /// Who is on, in the name every surface shows — the
    /// one derivation in LocalBrain (v0.32.0): the starter's
    /// name, "Gus" for the no-persona state, "Custom" for
    /// edited words. (Through v0.31.0 this view kept its
    /// own copy of the rule and called the no-persona state
    /// "General" — the name the state itself answered to
    /// until General retired in v0.64.0; the call screen
    /// showed no name at all.)
    private var activePersonaDisplayName: String {
        LocalBrain.activeDisplayName
    }

    private func debaterFace(slot: Int) -> some View {
        let starter = LocalBrain.starter(id: slot == 0 ? model.debateLeftID : model.debateRightID)
        return VStack(spacing: 4) {
            if let starter {
                PersonaAvatarView(face: starter.face, side: 56)
            }
            Text(starter?.name ?? "")
                .font(.caption)
                .fontWeight(.semibold)
        }
    }

    /// The pin bar (v0.86.0): the active persona's
    /// pinned task, always visible in chat — tap to
    /// edit or unpin. The same pin the call inherits.
    /// With no pin, a slim door offers one.
    @ViewBuilder
    private var pinBar: some View {
        if !model.pinnedTask.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundColor(.accentColor)
                Text("Pinned: \(model.pinnedTask)")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button("Unpin") { model.unpinTask() }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture {
                chatPinDraft = model.pinnedTask
                showChatPinSheet = true
            }
            .accessibilityLabel("Pinned task: \(model.pinnedTask). Tap to edit.")
        } else if !incognitoMode.isOn {
            Button {
                chatPinDraft = ""
                showChatPinSheet = true
            } label: {
                Label("Pin a task — keep this chat on one job",
                      systemImage: "pin")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The chat pin sheet (v0.86.0): the call sheet's
    /// ordering — your own task first, examples below.
    private var chatPinSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("GUS stays on the task until you unpin — in chat and on calls. It survives long conversations: tangents come and go, the pin stands.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your own task").font(.headline)
                        TextField("Type your own task…", text: $chatPinDraft,
                                  axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.roundedBorder)
                            .focused($chatPinFocused)
                        Button("Pin this task") {
                            model.pinTask(chatPinDraft)
                            showChatPinSheet = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(chatPinDraft
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .isEmpty)
                    }
                    Divider()
                    Text("Or pick one of these").font(.headline)
                    ForEach(VisionMode.pinExamples(forPersonaID: LocalBrain.activeMemoryPersonaID), id: \.self) { example in
                        Button {
                            model.pinTask(example)
                            showChatPinSheet = false
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "pin.fill")
                                    .foregroundColor(.accentColor)
                                Text(example)
                                    .foregroundColor(.primary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Or type it: \u{201C}pin a task: …\u{201D}, \u{201C}get back to the main task\u{201D}, \u{201C}unpin\u{201D}.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Pin a task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showChatPinSheet = false }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { chatPinFocused = false }
                }
            }
            .presentationDetents([.large])
        }
    }

    /// The debate controls while a debate runs: the two
    /// debater menus (face + name), the fallback-brain note
    /// when a debater's own brain isn't on the phone, and
    /// the way out. STARTING a debate is not here anymore
    /// (v0.62.0, Glenn: the header was crowded) — it lives
    /// under New chat in the drawer and on the composer's
    /// + menu, the two doors this bar's old button moved
    /// to. While no debate runs this renders nothing.
    @ViewBuilder
    private var debateBar: some View {
        if model.debateActive {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    debaterMenu(slot: 0)
                    Text("vs")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    debaterMenu(slot: 1)
                    Spacer()
                    Button("End debate") { model.endDebate() }
                        .font(.callout)
                }
                if let note = model.debateFallbackNote {
                    Text(note)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.06))
            .padding(.top, 8)
        }
    }

    private func debaterMenu(slot: Int) -> some View {
        let currentID = slot == 0 ? model.debateLeftID : model.debateRightID
        let current = LocalBrain.starter(id: currentID)
        return Menu {
            // The whole shelf (v0.44.0): created personas
            // debate on the same terms as shipped ones.
            ForEach(LocalBrain.allPersonas) { starter in
                Button {
                    model.setDebater(slot: slot, id: starter.id)
                } label: {
                    if starter.id == currentID {
                        Label(starter.name, systemImage: "checkmark")
                    } else {
                        Text(starter.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let current {
                    PersonaAvatarView(face: current.face, side: 24)
                }
                Text(current?.name ?? "Choose")
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func messageRow(_ message: ChatMessage) -> some View {
        switch message.role {
        case .notice:
            Text(message.text)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .id(message.id)
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                HStack {
                    Spacer(minLength: 48)
                    bubble(message, mine: true)
                        .contextMenu { messageMenu(message) }
                }
                if message.held {
                    heldControls(message)
                }
                if message.visionSwitchOffer {
                    visionSwitchControls(message)
                }
                if message.visionDownloadOffer {
                    visionDownloadControls(message)
                }
                if message.dropped {
                    Text("Dropped — never sent to the brain.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .id(message.id)
        case .assistant:
            VStack(alignment: .leading, spacing: 4) {
                // Debate attribution (v0.31.0): whose answer
                // this is, worn as a face + name over the
                // bubble — in a debate the two voices must
                // never blur into one "GUS".
                if let personaID = message.personaID,
                   let starter = LocalBrain.starter(id: personaID) {
                    HStack(spacing: 6) {
                        PersonaAvatarView(face: starter.face, side: 18)
                        Text(starter.name)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                    }
                }
                HStack {
                    bubble(message, mine: false)
                        .contextMenu { messageMenu(message) }
                    Spacer(minLength: 48)
                }
            }
            .id(message.id)
        }
    }

    /// Copy / Share for one message (v0.29.0) — the text
    /// that moves is the DISPLAYED text (ChatMessage.shareText):
    /// what the operator sees on screen is what lands on
    /// the pasteboard or in the share sheet, never the
    /// store's verbatim record behind it.
    /// v0.34.0: Delete joins the menu for durable messages
    /// only (ChatModel.isRecordBacked) — it tombstones the
    /// record: gone from this phone in the same beat, gone
    /// from the Mac on the next sync.
    /// v0.39.0: Remember joins it, on the operator's OWN
    /// messages only — the words move into the ACTIVE
    /// persona's memory bucket (ChatModel.remember). Never
    /// in incognito (incognito writes nothing, anywhere),
    /// and never on a held or blocked message: words Shield
    /// stopped have not earned a road into a system prompt.
    @ViewBuilder
    private func messageMenu(_ message: ChatMessage) -> some View {
        let text = message.shareText
        // Reply (v0.91.4): quote this message over the
        // composer — the excerpt rides into the sent text,
        // so the answer's referent is never ambiguous.
        if !message.text.isEmpty {
            Button {
                model.beginReply(to: message)
                composerFocused = true
            } label: {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }
        }
        // React (v0.91.4): one emote per message, the
        // standing one checkmarked; tapping it again clears
        // it. Durable messages only, never in incognito —
        // the grade is a synced history record, and
        // incognito records nothing. Selecting part of a
        // message needs no menu row: the bubble text itself
        // is selectable (long-press and drag, v0.29.0).
        if model.isRecordBacked(message), !incognitoMode.isOn {
            Menu {
                ForEach(SyncedChatReaction.vocabulary, id: \.self) { emote in
                    Button {
                        model.react(message, emote)
                    } label: {
                        if model.reactions[message.id] == emote {
                            Label(emote, systemImage: "checkmark")
                        } else {
                            Text(emote)
                        }
                    }
                }
            } label: {
                Label("React", systemImage: "face.smiling")
            }
        }
        if !text.isEmpty {
            Button {
                UIPasteboard.general.string = text
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            ShareLink(item: text) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
        if message.role == .user, !message.text.isEmpty,
           !message.held, !message.blocked, !incognitoMode.isOn {
            Button {
                model.remember(message)
            } label: {
                Label("Remember for \(LocalBrain.activeDisplayName)", systemImage: "brain.head.profile")
            }
        }
        if !message.text.isEmpty, !message.held, !message.blocked,
           !incognitoMode.isOn {
            Button {
                model.pinTask(message.text)
            } label: {
                Label("Pin this task", systemImage: "pin.fill")
            }
        }
        if model.isRecordBacked(message) {
            Button(role: .destructive) {
                model.deleteMessage(message)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func bubble(_ message: ChatMessage, mine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let data = message.photoData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: 220, maxHeight: 220)
                    .clipped()
                    .cornerRadius(8)
            }
            if !message.text.isEmpty {
                Text(message.text)
                    .font(.callout)
                    .foregroundColor(mine ? .white : .primary)
                    // Selectable (v0.29.0): long-press and
                    // drag selects PART of a message to copy
                    // just that — the whole-message Copy and
                    // Share live on the bubble's context menu.
                    .textSelection(.enabled)
            }
            if let note = message.photoNote {
                Text(note)
                    .font(.caption)
                    .foregroundColor(mine ? .white.opacity(0.85) : .secondary)
            }
        }
        .padding(10)
        .background(mine ? Color.accentColor : Color.secondary.opacity(0.15))
        .cornerRadius(14)
        // The standing reaction (v0.91.4), worn on the
        // bubble's lower corner — feedback at a glance,
        // synced with the history it grades.
        .overlay(alignment: .bottomTrailing) {
            if let reaction = model.reactions[message.id] {
                Text(reaction)
                    .font(.caption)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(UIColor.systemBackground)))
                    .overlay(Capsule().stroke(Color.secondary.opacity(0.35)))
                    .offset(x: 6, y: 8)
                    .accessibilityLabel("Your reaction: \(reaction)")
            }
        }
    }

    /// The one-tap vision switch offer (v0.61.0), in the
    /// held controls' shape: a plain question and ONE
    /// affirmative action. The tap borrows the Vision
    /// brain for this photo only — the model switches,
    /// looks, and switches back on its own, so nobody has
    /// to go change brains in Settings and then change
    /// them back by hand.
    private func visionSwitchControls(_ message: ChatMessage) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("Look at this photo with the Everyday vision brain? GUS switches to it for this photo, then switches back on its own.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
            Button("Look with Everyday vision") { model.acceptVisionSwitch(message) }
                .font(.callout)
        }
    }

    /// The one-tap vision download offer (v0.61.0): the
    /// Vision brain isn't on this iPhone yet, so the offer
    /// is the door to where it downloads — the Settings
    /// sheet, whose Brains section carries the Vision
    /// card with its Download button (the same surface
    /// the refusal note has always named).
    private func visionDownloadControls(_ message: ChatMessage) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("The Everyday vision brain downloads once and stays on this iPhone — about 1.6 GB.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
            Button("Get the Everyday vision brain") { showSettings = true }
                .font(.callout)
        }
    }

    /// A quarantined message waits here — the call screen's
    /// one-time override, in chat form. Send anyway proceeds
    /// with THIS message only; the scan's receipt stands.
    private func heldControls(_ message: ChatMessage) -> some View {
        let ruleID = model.receipts(for: message.exchangeID).first?.ruleID ?? "a Shield rule"
        return VStack(alignment: .trailing, spacing: 6) {
            Text("Shield held this message — it matched \(ruleID). It hasn't gone to the brain.")
                .font(.caption)
                .foregroundColor(.orange)
                .multilineTextAlignment(.trailing)
            HStack(spacing: 12) {
                Button("Send anyway") { model.sendHeld(message) }
                Button("Drop it", role: .destructive) { model.dropHeld(message) }
            }
            .font(.callout)
        }
    }

    // MARK: - The Shield line

    /// One plain line per exchange — clean, flagged, or
    /// stopped — and a tap opens the exchange's receipts,
    /// worded the way the Shield log words them.
    @ViewBuilder
    private func shieldLine(for exchangeID: UUID) -> some View {
        let receipts = model.receipts(for: exchangeID)
        if !receipts.isEmpty {
            let blockedUser = receipts.contains { $0.verdict == .block && $0.direction == .user }
            let blockedReply = receipts.contains { $0.verdict == .block && $0.direction == .assistant }
            let flagged = receipts.contains { $0.isCaught || $0.verdict == .quarantine }
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    if expandedExchanges.contains(exchangeID) {
                        expandedExchanges.remove(exchangeID)
                    } else {
                        expandedExchanges.insert(exchangeID)
                    }
                } label: {
                    HStack(spacing: 6) {
                        if blockedUser || blockedReply {
                            Image(systemName: "shield.slash.fill").foregroundColor(.red)
                            Text(blockedUser ? "Shield stopped your message" : "Shield stopped part of the reply")
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                        } else if flagged {
                            Image(systemName: "exclamationmark.shield.fill").foregroundColor(.orange)
                            Text("Shield flagged this exchange — allowed under your posture")
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                        } else {
                            Image(systemName: "checkmark.shield.fill").foregroundColor(.green)
                            Text("Shield checked this exchange — clean")
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                        }
                        Image(systemName: expandedExchanges.contains(exchangeID) ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                if expandedExchanges.contains(exchangeID) {
                    ForEach(receipts) { receipt in
                        receiptRow(receipt)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func receiptRow(_ receipt: ShieldReceipt) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(receipt.direction == .user ? "You said" : "GUS replied")
                    .font(.caption)
                Spacer()
                Text(receipt.date, style: .time)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(verdictLabel(receipt))
                .font(.caption)
                .foregroundColor(verdictColor(receipt))
            Text(detailLabel(receipt))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }

    // The Shield log's wording, mirrored (ShieldLogView).
    private func verdictLabel(_ receipt: ShieldReceipt) -> String {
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

    private func verdictColor(_ receipt: ShieldReceipt) -> Color {
        switch receipt.verdict {
        case .block: return .red
        case .quarantine: return .orange
        case .allow: return receipt.isCaught ? .orange : .secondary
        }
    }

    private func detailLabel(_ receipt: ShieldReceipt) -> String {
        // The Shield log's wording exactly (v0.85.0): the
        // receipt hash used to ride this line, and when the
        // line wrapped the bare hash sat alone in its bar
        // under the mode caption, reading as a leaked id
        // (Glenn's field shot). The hash stays on the
        // receipt record itself; this surface speaks words.
        let day = receipt.date.formatted(date: .abbreviated, time: .omitted)
        return "\(day) · \(receipt.posture.displayName) posture · rules \(receipt.rulesVersion)"
    }

    // MARK: - Composer

    /// The attached photo's caption, on-device (v0.62.0):
    /// the caption names the actual shut door, the same
    /// reason dispatch will refuse by at send time
    /// (VisionRouting.unavailableReason) — and since the
    /// one-tap offers landed, two of the three doors open
    /// from the refusal itself, so the caption points at
    /// them instead of at Core mode. (Through the previous
    /// build the can't-see caption said photos need Core
    /// mode — stale the moment the Look with Vision offer
    /// existed: an on-device photo is never refused for
    /// lack of a Mac.) The kill switch is the one door
    /// with no offer: vision was turned off on purpose.
    private var photoCaptionOnDevice: String {
        switch VisionRouting.unavailableReason() {
        case nil:
            return "Photo attached — the vision brain will look at it right here on this iPhone."
        case .notActiveBrain:
            return "Photo attached — this brain can't see pictures, but the Everyday vision brain can: send it, then tap Look with Everyday vision."
        case .pairNotReady:
            return "Photo attached — this brain can't see pictures; the Everyday vision brain needs a one-time download before it can look."
        case .switchedOff:
            return "Photo attached — on-device vision is turned off in Settings, so no brain on this iPhone will look at it."
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The reply quote (v0.91.4): what the next message
            // answers, named over the composer until it sends
            // or the × spends it.
            if let quote = model.replyQuote {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(quote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button {
                        model.cancelReply()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .accessibilityLabel("Cancel reply")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.10))
                .cornerRadius(8)
            }
            if let data = model.photoData, let image = UIImage(data: data) {
                HStack(spacing: 10) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipped()
                        .cornerRadius(8)
                    Text(model.mode == .onDevice
                         ? photoCaptionOnDevice
                         : "Photo attached — it sends with your message, and GUS sees it on your Mac.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    Button("Remove") { model.clearPhoto() }
                        .font(.callout)
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                // The + menu (v0.62.0, Glenn: the photo
                // button becomes a +): two doors — add a
                // photo, or add a persona (a debate, the
                // header button's new home beside the
                // drawer's). The photo door keeps its old
                // gate exactly: it is live only while the
                // core is configured, the state the caption
                // under the composer explains; the persona
                // door is an on-device thing and is never
                // gated by the core. The picker itself is
                // presented by the .photosPicker modifier
                // on this menu — the menu item only asks.
                Menu {
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label("Add a photo", systemImage: "photo")
                    }
                    .disabled(!model.coreConnected)
                    Button {
                        model.startDebate()
                    } label: {
                        Label("Add a persona — start a debate", systemImage: "person.2.wave.2")
                    }
                    .disabled(model.debateActive)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .accessibilityLabel("Add a photo or a persona")
                .photosPicker(isPresented: $showPhotoPicker, selection: $model.photoItem, matching: .images)
                .onChange(of: model.photoItem) { _, newItem in
                    model.photoPicked(newItem)
                }
                TextField("Message GUS", text: $model.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($composerFocused)
                    .padding(8)
                    .background(Color.secondary.opacity(0.12))
                    .cornerRadius(10)
                    // The keyboard's own Done (v0.85.0):
                    // typing over, one tap puts the
                    // keyboard away and the history gets
                    // the screen back.
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            // v0.96.3 (Glenn field feedback):
                            // Send rides the keyboard bar
                            // itself, so it is always
                            // tappable with the keyboard up
                            // — Done is optional now, never
                            // a toll gate before sending.
                            Button("Send") {
                                model.send()
                                composerFocused = false
                            }
                            .disabled(!model.canSend)
                            Spacer()
                            Button("Done") { composerFocused = false }
                        }
                    }
                Button {
                    model.send()
                    // Sent means done typing (v0.85.0):
                    // the keyboard steps aside so the
                    // reply is read full-screen.
                    composerFocused = false
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                }
                .disabled(!model.canSend)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Send message")
            }
            if !model.coreConnected {
                Text("Connect to your Mac to send photos — its address and token go in Settings (the menu at Chat's top left).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        // Tab-bar clearance (v0.17.4): the composer is a
        // fixed control at the bottom of a tab, the same
        // spot the floating tab bar covered on the Call
        // screen in 0.17.3 — the message view above it is
        // a ScrollView, which takes the scroll clearance
        // for itself and leaves the composer under the
        // pill. Clear the pill while the keyboard is down;
        // while it is up, the keyboard owns the bottom of
        // the screen and the composer rides it as before.
        .padding(.bottom, composerFocused ? 12 : 12 + Self.tabBarClearance)
    }
}

// MARK: - Model

struct ChatMessage: Identifiable {
    enum Role { case user, assistant, notice }
    let id: UUID
    let exchangeID: UUID
    let role: Role
    var text: String
    var photoData: Data? = nil
    var photoNote: String? = nil
    /// Shield quarantine (Standard posture): scanned, receipt
    /// written, waiting on the operator's one-time decision.
    var held = false
    var dropped = false
    var blocked = false
    /// The one-tap vision switch offer (v0.61.0): this
    /// photo's turn was refused because the Vision brain
    /// isn't the brain in use, and the offer to borrow it
    /// for this one photo is standing under the message.
    /// View-side only, like held — a rebuilt history shows
    /// the photo and its note, never a stale offer.
    var visionSwitchOffer = false
    /// The one-tap vision download offer (v0.61.0): this
    /// photo's turn was refused because the Vision brain
    /// isn't on this iPhone yet, and the door to its
    /// one-time download is standing under the message.
    var visionDownloadOffer = false
    /// Debate attribution (v0.31.0): the persona starter id
    /// that authored an assistant message in Debate mode.
    /// View-side only — debate turns are session-only and
    /// never enter the sync store, so this never has to
    /// survive the wire (see ChatModel's debate section).
    var personaID: String? = nil

    init(id: UUID = UUID(), exchangeID: UUID, role: Role, text: String,
         photoData: Data? = nil, photoNote: String? = nil,
         held: Bool = false, dropped: Bool = false, blocked: Bool = false,
         visionSwitchOffer: Bool = false, visionDownloadOffer: Bool = false,
         personaID: String? = nil) {
        self.id = id
        self.exchangeID = exchangeID
        self.role = role
        self.text = text
        self.photoData = photoData
        self.photoNote = photoNote
        self.held = held
        self.dropped = dropped
        self.blocked = blocked
        self.visionSwitchOffer = visionSwitchOffer
        self.visionDownloadOffer = visionDownloadOffer
        self.personaID = personaID
    }

    /// The text Copy and Share move (v0.29.0): the message's
    /// own words when it has any. A photo message with no
    /// words shares a "[Photo]" placeholder — image data
    /// never rides a text share. This is the DISPLAYED
    /// text: for a Core reply the Shield stopped, the view
    /// shows the canned line, and the canned line is what
    /// shares — the store's verbatim record stays home.
    var shareText: String {
        if !text.isEmpty { return text }
        if photoData != nil || photoNote != nil { return "[Photo]" }
        return ""
    }
}

@MainActor
final class ChatModel: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published var draft = ""
    @Published private(set) var isReplying = false
    /// v0.100.8: live activity line + start, real events only.
    @Published private(set) var activityNote = "Thinking"
    @Published private(set) var replyStartedAt = Date()
    @Published private(set) var mode: CallMode = CallMode.preferred
    /// The active persona's pinned task (v0.86.0) —
    /// the same pin the call inherits, refreshed on
    /// appear and on persona change (refreshMode).
    @Published private(set) var pinnedTask: String =
        VisionMode.pinnedTask(forPersona: LocalBrain.activeMemoryPersonaID)
    @Published var photoItem: PhotosPickerItem?
    @Published private(set) var photoData: Data?
    /// Standing reactions by message ID (v0.91.4) — derived
    /// from the store's synced reaction records, refreshed
    /// wherever the store changes under the view (load, sync,
    /// a grade tapped here). One per message; absent = none.
    @Published private(set) var reactions: [UUID: String] = [:]
    /// The message being replied to (v0.91.4): its excerpt,
    /// shown as a chip over the composer and quoted into the
    /// sent text, so the brain — on-device or Core — reads
    /// exactly what the reply answers. Session state only;
    /// the quote itself becomes part of the sent message.
    @Published var replyQuote: String?

    /// Every receipt this chat has written, grouped by
    /// exchange — the Shield line reads from here.
    private var receiptsByExchange: [UUID: [ShieldReceipt]] = [:]
    private var brain: LocalBrain?
    /// A stale cached brain is being reloaded in-process
    /// (v0.31.0) — the view's "Switching brains…" row.
    @Published private(set) var isBrainSwitching = false

    // MARK: Debate state (v0.31.0)

    /// Debate mode: two personas answer every message, in
    /// turn, in text. Chat-only and on-device-only — the
    /// call is one voice and one brain by construction, and
    /// a debate is two. Session-only by design: debate
    /// turns never enter the sync store (see runDebate).
    @Published private(set) var debateActive = false
    @Published private(set) var debateLeftID = "ai-priest"
    @Published private(set) var debateRightID = "devil"
    /// The debate's own running context — who said what, in
    /// order — fed to each pass so the personas answer each
    /// other and not just the operator. Memory only; it
    /// dies with the debate.
    private var debateTranscript: [(speaker: String, text: String)] = []
    /// Exchanges born in debate, so a held debate message's
    /// one-time override routes back here, not to dispatch.
    private var debateExchangeIDs: Set<UUID> = []
    /// Debate messages that already carry the canned line
    /// (one per message, as replies elsewhere).
    private var debateCannedMessages: Set<UUID> = []

    // MARK: Incognito state (v0.34.0)

    /// Incognito: a conversation that is never saved. The
    /// mode flag itself lives in IncognitoMode (memory
    /// only — the app launches in normal mode by
    /// construction); this model tracks WHICH exchanges
    /// were born incognito, because everything about them
    /// is different: no store record at birth, no dispatch
    /// to the core, no sync through either door, ephemeral
    /// Shield receipts, and total discard when the mode
    /// turns off.
    var incognito: Bool { IncognitoMode.shared.isOn }
    private var incognitoExchangeIDs: Set<UUID> = []

    /// Turn incognito on or off. Turning it OFF discards
    /// the incognito conversation entirely — the bargain
    /// the banner states before the first word is typed.
    /// Nothing here touches the store: there is nothing to
    /// delete, because nothing was ever written.
    func setIncognito(_ on: Bool) {
        if on {
            IncognitoMode.shared.isOn = true
            return
        }
        for exchangeID in incognitoExchangeIDs {
            receiptsByExchange.removeValue(forKey: exchangeID)
        }
        messages.removeAll { incognitoExchangeIDs.contains($0.exchangeID) }
        incognitoExchangeIDs = []
        IncognitoMode.shared.isOn = false
        reloadHistoryIfStoreChanged()
        syncWithCore()
    }
    private let client = GUSClient.shared
    private var localChain: Task<Void, Never>?
    private var replyingCount = 0 {
        didSet {
            isReplying = replyingCount > 0
            if replyingCount > 0 && oldValue == 0 { replyStartedAt = Date(); activityNote = "Thinking" }
        }
    }
    private var corePollTask: Task<Void, Never>?
    private var pendingCoreExchanges: [UUID] = []
    /// v0.26.0: the durable sync store — the ONE conversation,
    /// shared with the core by union merge. The view's
    /// record-backed messages ARE store records (same UUID);
    /// notices and the streaming reply bubble stay session
    /// ephemera and are never stored or synced.
    /// v0.34.0: the store is the shared instance — Settings'
    /// Privacy section deletes through the same store, and
    /// the revision check in refreshMode is how those
    /// deletions land in this view.
    private let store = ChatHistoryStore.shared
    /// The store revision the view's record-backed messages
    /// were built from; a mismatch on appear means the store
    /// changed under the view (a Settings-side deletion) and
    /// the history is rebuilt.
    private var builtStoreRevision = -1
    /// Record UUID → the exchange the view groups it under.
    private var exchangeByRecordId: [UUID: UUID] = [:]
    /// Exchange → the operator's store record for it, so a
    /// Core dispatch carries the record's birth identity.
    private var userRecordByExchange: [UUID: SyncedChatRecord] = [:]
    private var syncInFlight = false

    init() {
        loadStoredHistory()
        builtStoreRevision = store.revision
        NotificationCenter.default.addObserver(
            forName: .gusReleaseOtherBrains, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.brain = nil }
        }
    }

    /// Rebuild the view's record-backed history from the
    /// store (v0.34.0) — after a deletion landed outside
    /// this model (Settings → Privacy). Session-only
    /// surfaces keep their own state and are not rebuilt
    /// here: while a debate or an incognito conversation is
    /// live, the rebuild waits — the store is already
    /// correct, and the view reconciles on the next appear
    /// after they end (endDebate and setIncognito both call
    /// refreshMode).
    private func reloadHistoryIfStoreChanged() {
        guard store.revision != builtStoreRevision else { return }
        guard !debateActive, !incognito else { return }
        messages = []
        receiptsByExchange = [:]
        exchangeByRecordId = [:]
        userRecordByExchange = [:]
        cannedReplyExchanges = []
        loadStoredHistory()
        builtStoreRevision = store.revision
    }

    /// The view's opening state is the store's canonical
    /// history — the same merged order the core renders.
    /// Exchanges derive causally: an "in" record opens an
    /// exchange; the "out" records that follow join it.
    private func loadStoredHistory() {
        var currentExchange: UUID?
        for record in store.ordered {
            guard let rid = UUID(uuidString: record.id) else { continue }
            let exchange: UUID
            if record.direction == "in" {
                exchange = rid
                currentExchange = rid
            } else {
                exchange = currentExchange ?? rid
            }
            exchangeByRecordId[rid] = exchange
            var message = ChatMessage(
                id: rid, exchangeID: exchange,
                role: record.direction == "in" ? .user : .assistant,
                text: record.text)
            if record.direction == "in", let photos = record.photos, photos > 0 {
                message.photoNote = photos == 1 ? "1 photo" : "\(photos) photos"
            }
            messages.append(message)
        }
        refreshReactions()
    }

    /// Re-derive the bubbles' reactions from the store
    /// (v0.91.4). The store keys by record ID string; the
    /// view by UUID — the same identity, two spellings.
    private func refreshReactions() {
        var mapped: [UUID: String] = [:]
        for (targetId, reaction) in store.currentReactions {
            if let uuid = UUID(uuidString: targetId) {
                mapped[uuid] = reaction
            }
        }
        reactions = mapped
    }

    /// Grade a message (v0.91.4): tap an emote to set it,
    /// tap the standing one again to clear it. Record-backed
    /// messages only — a notice, a debate turn, or an
    /// incognito turn has no durable identity to grade, and
    /// incognito records nothing anywhere, reactions
    /// included. The record syncs to the Mac like any other
    /// history fact; on a GUS reply it is feedback metadata
    /// that lives with the history.
    func react(_ message: ChatMessage, _ emote: String) {
        guard !incognito, isRecordBacked(message) else { return }
        let next = reactions[message.id] == emote ? "" : emote
        store.reactLocal(
            targetId: message.id.uuidString.lowercased(), reaction: next)
        builtStoreRevision = store.revision
        refreshReactions()
        syncWithCore()
    }

    /// Start a reply to a message (v0.91.4): quote its words
    /// over the composer. The excerpt is one line, capped —
    /// enough to name what is being answered without
    /// re-sending a wall of text.
    func beginReply(to message: ChatMessage) {
        let flat = message.text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !flat.isEmpty else { return }
        replyQuote = flat.count > 200
            ? String(flat.prefix(200)) + "…"
            : flat
    }

    func cancelReply() {
        replyQuote = nil
    }
    /// Exchanges where a reply sentence was already replaced
    /// by the canned line (one per exchange, as on the call).
    private var cannedReplyExchanges: Set<UUID> = []

    var coreConnected: Bool { GUSSettings.isConfigured }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photoData != nil
    }

    func refreshMode() {
        mode = CallMode.preferred
        pinnedTask = VisionMode.pinnedTask(
            forPersona: LocalBrain.activeMemoryPersonaID)
        reloadHistoryIfStoreChanged()
        // Appearing is a sync moment: whatever the desk said
        // while this screen was away folds in, and whatever
        // this phone said offline flows out.
        syncWithCore()
    }

    /// The header mode switch (v0.50.0): writes the ONE
    /// persisted preference — CallMode.preferred, the same
    /// state Settings' "Call brain" picker and the call
    /// screen's mode menu write — and applies it to this
    /// model in the same beat, so the caption and the next
    /// dispatch agree with the switch the operator just
    /// flipped. Dispatch reads `mode` per message, so the
    /// change lands on the next message: no restart, no
    /// reload, and the cached on-device brain simply sits
    /// unused while Core answers (and the reverse). A
    /// switch TO Core is a sync moment, like appearing.
    func setMode(_ newMode: CallMode) {
        CallMode.preferred = newMode
        mode = newMode
        if newMode == .core {
            syncWithCore()
        }
    }

    // MARK: Pin a task in chat (v0.86.0)

    func pinTask(_ raw: String) {
        let task = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty, !incognito else { return }
        pinnedTask = task
        VisionMode.setPinnedTask(
            task, forPersona: LocalBrain.activeMemoryPersonaID)
        appendNotice(exchangeID: UUID(),
            text: "Pinned: \(task) — \(LocalBrain.activeDisplayName) stays on it in chat and on calls until you unpin.")
    }

    func unpinTask() {
        guard !pinnedTask.isEmpty, !incognito else { return }
        pinnedTask = ""
        VisionMode.setPinnedTask(
            "", forPersona: LocalBrain.activeMemoryPersonaID)
        appendNotice(exchangeID: UUID(),
            text: "Unpinned — the task no longer steers this chat.")
    }

    /// Pin commands typed in chat. Returns true when
    /// consumed as machinery (pin/unpin/stay — the
    /// confirmation is the notice + pin bar); get-back
    /// returns the instruction text to dispatch
    /// instead of the typed words, via the out param
    /// shape below. Incognito: commands never persist
    /// and never act — the words travel as a normal
    /// incognito turn.
    private func handleChatPinCommand(
        _ text: String, exchangeID: UUID
    ) -> String?? {
        guard !incognito, !debateActive,
              let command = VisionMode.pinCommand(in: text)
        else { return nil }
        switch command {
        case .pin(let task):
            pinTask(task)
            return .some(nil)
        case .unpin where !pinnedTask.isEmpty:
            unpinTask()
            return .some(nil)
        case .stayOnTask where !pinnedTask.isEmpty:
            appendNotice(exchangeID: exchangeID,
                text: "Staying on it: \(pinnedTask).")
            return .some(nil)
        case .getBackToTask where !pinnedTask.isEmpty:
            return .some(VisionMode.getBackInstruction(task: pinnedTask))
        default:
            return nil
        }
    }

    /// New chat (v0.35.0) — the HONEST version. GUS has ONE
    /// continuous synced history and no separate threads, so
    /// this button does not create a conversation and does
    /// not hide or delete anything: the history above stays
    /// exactly where it is (deleting it is Settings →
    /// Privacy's job, and the notice below says so). What a
    /// new chat actually restarts is the WORKING SESSION:
    ///
    ///  - On-device (and incognito, which is on-device by
    ///    construction): the brain's context IS the cached
    ///    LocalBrain's LLM history (historyLimit 40 — the
    ///    bot instance holds it, nothing else does). Dropping
    ///    the cached instance is the reset: the next answer
    ///    loads a fresh brain that has never seen the earlier
    ///    turns. The same between-turns swap discipline as a
    ///    brain switch (v0.31.0) — an answer already in
    ///    flight keeps the instance it loaded with and
    ///    finishes; the fresh context starts with the NEXT
    ///    message. A live debate ends too: its transcript is
    ///    context of the same kind.
    ///  - Core: there is nothing to reset, and the notice
    ///    says so rather than faking it — on the core, every
    ///    submitted message is already its own job (the
    ///    runtime starts each turn from the submitted text;
    ///    no cross-job conversation is carried), so no
    ///    running context exists on the Mac for the phone
    ///    to clear.
    ///
    /// PersonaSessionStyle resets in both modes (its offer
    /// suppression and length stance are session state by
    /// definition). The notice is session ephemera — never
    /// stored, never synced — and landing at the bottom is
    /// what scrolls the view to the clean start.
    func startNewChat() {
        if debateActive {
            debateActive = false
            debateTranscript = []
        }
        PersonaSessionStyle.reset()
        brain = nil
        if incognito || mode == .onDevice {
            appendNotice(exchangeID: UUID(),
                text: "New chat — starting fresh from here: the brain no longer carries the earlier conversation as context. Your history above is still saved; deleting it lives in Settings → Privacy.")
        } else {
            appendNotice(exchangeID: UUID(),
                text: "New chat — a fresh start on this iPhone. On your Mac, every message is already its own job, so there is no running conversation context there to clear. Your saved history is untouched; deleting it lives in Settings → Privacy.")
        }
    }

    func receipts(for exchangeID: UUID) -> [ShieldReceipt] {
        receiptsByExchange[exchangeID] ?? []
    }

    /// The whole visible conversation as plain text
    /// (v0.29.0) — "You: …" / "GUS: …" paragraphs in the
    /// order on screen, built from the DISPLAYED text
    /// (ChatMessage.shareText), so a stopped Core reply
    /// exports as its canned line and a photo exports as
    /// its words or "[Photo]", never image data. Notices
    /// are session ephemera, not conversation, and stay
    /// out.
    func exportText() -> String {
        messages.compactMap { message in
            // v0.34.0: incognito exchanges never export. A
            // bulk export is a retention machine — one tap
            // would write the conversation incognito exists
            // to forget into a file. (Copying a single
            // message by hand stays the operator's own act,
            // like a screenshot; the export is not.)
            if incognitoExchangeIDs.contains(message.exchangeID) {
                return nil
            }
            switch message.role {
            case .notice:
                return nil
            case .user:
                return message.shareText.isEmpty ? nil : "You: \(message.shareText)"
            case .assistant:
                if message.shareText.isEmpty { return nil }
                // Debate answers export under their
                // persona's name (v0.31.0) — an export that
                // flattened both voices into "GUS" would
                // misquote the debate.
                if let personaID = message.personaID,
                   let starter = LocalBrain.starter(id: personaID) {
                    return "\(starter.name): \(message.shareText)"
                }
                return "GUS: \(message.shareText)"
            }
        }
        .joined(separator: "\n\n")
    }

    // MARK: Photos

    func photoPicked(_ item: PhotosPickerItem?) {
        guard let item else {
            photoData = nil
            return
        }
        Task {
            let raw = try? await item.loadTransferable(type: Data.self)
            photoData = raw.map { Self.transportPhotoData($0) }
        }
    }

    /// Re-encode a picked photo for transport, at attach time:
    /// the picker hands back the library's original bytes —
    /// possibly a multi-megabyte HEIC the core's brain APIs
    /// can't read. Decode, cap the long edge at 1568 px (the
    /// vision APIs' own working size), and re-encode as JPEG:
    /// what reaches the core is a few hundred KB in a format
    /// every vision model accepts. A pick that won't decode
    /// keeps its original bytes rather than vanishing.
    ///
    /// v0.36.0: internal, not private — the call screen's
    /// camera turn (CallSession.sendPhotoTurn) runs its
    /// capture through this SAME treatment. One image
    /// pipeline, not two: a photo is a photo whichever
    /// surface took it. nonisolated: it is a pure function
    /// of its input (decode, scale, re-encode — no model
    /// state), which is what lets the call session use it
    /// from its own context.
    nonisolated static func transportPhotoData(_ raw: Data) -> Data {
        guard let image = UIImage(data: raw) else { return raw }
        let maxEdge: CGFloat = 1568
        let longest = max(image.size.width, image.size.height)
        var out = image
        if longest > maxEdge {
            let scale = maxEdge / longest
            let size = CGSize(width: image.size.width * scale,
                              height: image.size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: size)
            out = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        return out.jpegData(compressionQuality: 0.8) ?? raw
    }

    func clearPhoto() {
        photoItem = nil
        photoData = nil
    }

    // MARK: Sending

    func send() {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty || photoData != nil else { return }
        draft = ""
        // Reply quote (v0.91.4): the quoted excerpt rides at
        // the head of the sent text — visible in the bubble,
        // recorded with the message, and read by whichever
        // brain answers, so "yes, that one" has its referent
        // on every surface. Spent whether the turn is normal,
        // debate, or incognito.
        let text: String
        if let quote = replyQuote {
            text = typed.isEmpty
                ? "↩ Replying to: \"\(quote)\""
                : "↩ Replying to: \"\(quote)\"\n\n\(typed)"
            replyQuote = nil
        } else {
            text = typed
        }
        let photo = photoData
        clearPhoto()
        // Debate (v0.31.0) forks BEFORE the sync store: a
        // debate turn is session-only, born here and never
        // recorded — see the debate section below for why
        // (the sync schema is a strict mirror of the core's,
        // and persona attribution has no honest home in it).
        if debateActive {
            sendDebate(text: text, photoAttached: photo != nil)
            return
        }
        // Incognito (v0.34.0) forks before the store too —
        // further than debate: an incognito message is never
        // born as a record AT ALL (see sendIncognito).
        if incognito {
            sendIncognito(text: text, photo: photo)
            return
        }
        let exchangeID = UUID()
        // v0.26.0: the message is BORN as a sync record —
        // in the durable store, chained to the conversation
        // head, before the Shield gate runs. The gate governs
        // whether the words are DISPATCHED to a brain, never
        // whether they exist: a blocked or held message is
        // still the operator's own history on his own devices,
        // exactly as the core's transcript records a panel
        // submission before its pipeline scan.
        let syncRecord = store.appendLocal(
            direction: "in", text: text, photos: photo != nil ? 1 : 0)
        builtStoreRevision = store.revision
        let recordUUID = UUID(uuidString: syncRecord.id) ?? UUID()
        exchangeByRecordId[recordUUID] = exchangeID
        userRecordByExchange[exchangeID] = syncRecord
        let message = ChatMessage(
            id: recordUUID, exchangeID: exchangeID, role: .user,
            text: text, photoData: photo)
        messages.append(message)
        // The Shield gate — the same one the call runs
        // (v0.15.7): your words are scanned BEFORE any brain
        // sees them, and the receipt is written either way.
        // Blocked words never leave this screen; quarantined
        // words wait for the one-time OK under the message.
        // Shield OFF means no scan and no receipt at all.
        if ShieldSettings.enabled, !text.isEmpty {
            let scan = ShieldScanner.scan(text, posture: ShieldSettings.posture)
            record(scan, direction: .user, exchangeID: exchangeID)
            switch scan.verdict {
            case .block:
                update(message.id) { $0.blocked = true }
                appendNotice(exchangeID: exchangeID,
                    text: "Shield stopped that message — it matched \(scan.primaryRuleID). It never reached the brain; the scan is recorded in Settings → Security → Shield log.")
                return
            case .quarantine:
                update(message.id) { $0.held = true }
                return
            case .allow:
                break
            }
        }
        // Pin commands (v0.86.0) are machinery, detected
        // after the Shield gate like the call's: pin /
        // unpin / stay confirm in place; get-back
        // dispatches the resume instruction while the
        // record keeps the operator's own words.
        if photo == nil,
           let handled = handleChatPinCommand(text, exchangeID: exchangeID) {
            if let instruction = handled {
                dispatch(exchangeID: exchangeID, text: instruction, photo: nil)
            }
            return
        }
        dispatch(exchangeID: exchangeID, text: text, photo: photo)
    }

    /// The one-time override for a held message — this
    /// message only; the receipt from the original scan
    /// already stands, exactly as on the call screen.
    func sendHeld(_ message: ChatMessage) {
        update(message.id) { $0.held = false }
        // A held DEBATE message goes back to the debate —
        // its exchange was born there, not in dispatch.
        if debateExchangeIDs.contains(message.exchangeID) {
            runDebate(exchangeID: message.exchangeID, text: message.text)
            return
        }
        // A held INCOGNITO message goes back to the
        // incognito dispatch (v0.34.0) — never to the
        // store-born path, or the override would write the
        // very record incognito exists to avoid.
        if incognitoExchangeIDs.contains(message.exchangeID) {
            dispatchIncognito(
                exchangeID: message.exchangeID, text: message.text, photo: message.photoData)
            return
        }
        dispatch(exchangeID: message.exchangeID, text: message.text, photo: message.photoData)
    }

    /// Drop a held message: it never reaches a brain, and
    /// nothing is sent in its place.
    func dropHeld(_ message: ChatMessage) {
        update(message.id) {
            $0.held = false
            $0.dropped = true
        }
    }

    private func dispatch(exchangeID: UUID, text: String, photo: Data?) {
        if let photo {
            // v0.24.0: photos DELIVER — in Core mode. The image
            // rides the chat submission to the Mac, whose brain
            // receives it as image input (the core's transcript
            // records the count, never the image). The
            // on-device brains take text only — the local
            // models have no image input at all — so a photo
            // message in on-device mode is not dispatched, in
            // whole or in part: the note on the message says
            // why, in plain words, at send time. Never a silent
            // drop, never a pretend delivery.
            // v0.48.0: exactly one exception to "on-device
            // brains take text only" — the vision brain, its
            // pair on disk, and the Settings kill switch on
            // (VisionRouting). Then the photo is looked at
            // right here by the isolated vision engine and
            // never sent anywhere.
            // v0.60.0: every other on-device case is refused
            // by NAME, not by formula — the note under the
            // photo says which door is shut (the switch, the
            // pair, the pick), and the VisionTrail keeps the
            // stage, so a refusal is a diagnosis, not a shrug.
            // v0.61.0: two of the three shut doors open from
            // right here — the note stays, and under it a
            // one-tap offer stands (borrow the Vision brain
            // for this photo, or go get its one-time
            // download), so the refusal is a door, not a
            // dead end. Only the kill switch still ends at
            // the note: vision was turned off on purpose.
            if mode == .onDevice {
                VisionTrail.note("attempt")
                if let reason = VisionRouting.unavailableReason() {
                    VisionTrail.note(reason.trailStage)
                    setPhotoNote(exchangeID: exchangeID, note: reason.note)
                    switch reason {
                    case .notActiveBrain:
                        VisionTrail.note("offered-switch")
                        offerVisionSwitch(exchangeID: exchangeID)
                    case .pairNotReady:
                        VisionTrail.note("offered-download")
                        offerVisionDownload(exchangeID: exchangeID)
                    case .switchedOff:
                        break
                    }
                    return
                }
                VisionTrail.note("routed")
                dispatchVision(exchangeID: exchangeID, text: text, photo: photo)
                return
            }
            dispatchCore(exchangeID: exchangeID, text: text, images: [photo])
            return
        }
        if mode == .onDevice {
            dispatchOnDevice(exchangeID: exchangeID, text: text)
        } else {
            dispatchCore(exchangeID: exchangeID, text: text)
        }
    }

    /// The note under a message's photo — set when the photo's
    /// fate is known (delivered, refused by mode, or failed).
    private func setPhotoNote(exchangeID: UUID, note: String) {
        if let i = messages.firstIndex(where: { $0.exchangeID == exchangeID && $0.role == .user }) {
            messages[i].photoNote = note
        }
    }

    /// Stand the one-tap vision switch offer under a photo
    /// (v0.61.0): the turn was refused because the Vision
    /// brain isn't the brain in use, and the offer — not
    /// another trip to Settings — is how that door opens.
    private func offerVisionSwitch(exchangeID: UUID) {
        if let i = messages.firstIndex(where: { $0.exchangeID == exchangeID && $0.role == .user }) {
            messages[i].visionSwitchOffer = true
        }
    }

    /// Stand the one-tap vision download offer under a
    /// photo (v0.61.0): the Vision brain isn't on this
    /// iPhone yet, and the offer is the door to its
    /// one-time download.
    private func offerVisionDownload(exchangeID: UUID) {
        if let i = messages.firstIndex(where: { $0.exchangeID == exchangeID && $0.role == .user }) {
            messages[i].visionDownloadOffer = true
        }
    }

    // MARK: On-device answers

    /// Sends chain: the brain runs one generation at a time
    /// (a second respond while one is in flight returns
    /// nothing at all), so each answer awaits the previous
    /// one — the call supersedes an unfinished turn; a chat
    /// keeps every reply, in order.
    private func dispatchOnDevice(exchangeID: UUID, text: String) {
        replyingCount += 1
        let previous = localChain
        localChain = Task { [weak self] in
            await previous?.value
            await self?.runOnDeviceAnswer(exchangeID: exchangeID, text: text)
        }
    }

    private func runOnDeviceAnswer(exchangeID: UUID, text: String) async {
        // The session style hears the turn first (v0.33.0):
        // a length ask or an answered depth offer changes
        // the composed prompt, and loadBrain's staleness
        // check then loads the brain this turn deserves.
        PersonaSessionStyle.noteUserTurn(text)
        guard let brain = await loadBrain(exchangeID: exchangeID) else {
            replyingCount -= 1
            return
        }
        let reply = await brain.respond(to: text) { sentence in
            Task { @MainActor in
                if self.replySentenceAllowed(sentence, exchangeID: exchangeID) {
                    self.appendReplySentence(exchangeID: exchangeID, sentence: sentence)
                }
            }
        }
        // And it hears the reply, so the next turn can
        // resolve a depth offer this one made.
        PersonaSessionStyle.noteReply(reply)
        // Sentence hops were submitted before this one, and
        // the main actor runs them in order — by the time this
        // lands, the exchange shows the whole reply (the call
        // pump's completion discipline, v0.15.0).
        Task { @MainActor in
            if reply.isEmpty,
               !self.messages.contains(where: { $0.exchangeID == exchangeID && $0.role == .assistant }) {
                self.appendNotice(exchangeID: exchangeID, text: "GUS didn't reply to that.")
            } else if let assembled = self.messages.last(where: {
                $0.exchangeID == exchangeID && $0.role == .assistant
            })?.text, !assembled.isEmpty {
                // v0.26.0: the reply joins the durable history
                // as a phone-born record — the SHOWN text,
                // post-scan (a stopped sentence's record is
                // the canned line: the stopped words were
                // never delivered, so they are not the
                // message). It syncs to the desk like
                // everything else in the store.
                // v0.34.0: an INCOGNITO reply is shown and
                // forgotten — it is not born into the store,
                // exactly like the words that asked for it.
                if !self.incognitoExchangeIDs.contains(exchangeID) {
                    let replyRecord = self.store.appendLocal(direction: "out", text: assembled)
                    self.builtStoreRevision = self.store.revision
                    if let rid = UUID(uuidString: replyRecord.id) {
                        self.exchangeByRecordId[rid] = exchangeID
                    }
                }
            }
            self.replyingCount -= 1
            // Share the finished exchange with the desk
            // promptly when a core is configured.
            self.syncWithCore()
        }
    }

    // MARK: On-device vision answers (v0.48.0)

    /// What a one-tap vision switch owes the phone when
    /// the look is over (v0.61.0): the app-wide pick
    /// exactly as it stood before the switch (nil = no
    /// explicit pick had ever been made — restoring nil
    /// removes the key, so the phone returns to resolving
    /// exactly as it did) and the plain name of the brain
    /// that pick resolved to, for the note that says the
    /// switch-back happened.
    private struct VisionSwitchBack {
        let pickID: String?
        let brainName: String
    }

    /// The one-tap answer to the switch offer (v0.61.0):
    /// borrow the Vision brain through the APP-WIDE door —
    /// the same pick the Settings library's "Use this
    /// brain" writes (ActiveBrain) — look at the photo,
    /// and hand the pick back when the look is done. The
    /// pick is remembered BEFORE it moves, exactly as it
    /// stands, and the vision turn carries the debt
    /// (switchBack) to its own end, whichever way the look
    /// finishes. The persona's own brain is never touched:
    /// the vision engine is a side door that loads the
    /// pair directly, and a persona whose own brain is on
    /// the phone keeps resolving to it throughout — only
    /// the app-wide pick flips, and only for this photo.
    func acceptVisionSwitch(_ message: ChatMessage) {
        guard let photo = message.photoData else { return }
        update(message.id) {
            $0.visionSwitchOffer = false
            $0.photoNote = nil
        }
        let back = VisionSwitchBack(
            pickID: ActiveBrain.selectedID,
            brainName: ActiveBrain.displayName(ActiveBrain.nextTurnEntry()))
        ActiveBrain.select(ActiveBrain.bestVisionEntry() ?? GUSModelManifest.brainVision)
        VisionTrail.note("switched")
        VisionTrail.note("routed")
        dispatchVision(exchangeID: message.exchangeID, text: message.text,
                       photo: photo, switchBack: back)
    }

    /// Hand the borrowed pick back (v0.61.0) — called at
    /// the vision turn's every exit once a switch is owed,
    /// success and failure alike: the restore is the
    /// point of the feature, so no path out of the turn
    /// may skip it. The note in the chat says it happened
    /// and names the brain the phone is back on.
    private func finishVisionSwitch(exchangeID: UUID, switchBack: VisionSwitchBack?, looked: Bool) {
        guard let switchBack else { return }
        ActiveBrain.selectedID = switchBack.pickID
        VisionTrail.note("switched-back")
        if looked {
            appendNotice(exchangeID: exchangeID,
                text: "I looked at that photo with the Everyday vision brain, then switched back to the \(switchBack.brainName) brain.")
        } else {
            appendNotice(exchangeID: exchangeID,
                text: "I switched back to the \(switchBack.brainName) brain — the Everyday vision brain couldn't look at that photo after all.")
        }
    }

    /// A photo turn for the vision engine, chained onto the
    /// same localChain as text answers: the phone thinks one
    /// thought at a time whichever engine is thinking, so a
    /// vision look and a text generation never overlap (and
    /// never hold two models' working memory at once beyond
    /// what the chain's serialization already implies).
    private func dispatchVision(exchangeID: UUID, text: String, photo: Data,
                                switchBack: VisionSwitchBack? = nil) {
        replyingCount += 1
        let previous = localChain
        localChain = Task { [weak self] in
            await previous?.value
            await self?.runVisionAnswer(exchangeID: exchangeID, text: text, photo: photo,
                                        switchBack: switchBack)
        }
    }

    private func runVisionAnswer(exchangeID: UUID, text: String, photo: Data,
                                 switchBack: VisionSwitchBack? = nil) async {
        // The pair itself is the subject (v0.60.0): routing
        // may have said yes through the app-wide pick while
        // this persona runs a different text brain — the
        // vision engine is a side door that loads the pair
        // directly and never touches the chat brain, so the
        // pair's own presence is the only guard that
        // matters here. (Through v0.59.0 this guard
        // re-derived the entry from the per-persona
        // resolution, so a turn routed by the app-wide door
        // would have failed its own guard.) If the world
        // changed underneath the turn (the pair was deleted
        // mid-send), the honest note is the answer.
        let entry = VisionRouting.activeVisionEntry() ?? GUSModelManifest.brainVision
        guard ModelStore.isPresent(entry),
              let projectorURL = ModelStore.projectorURL(for: entry) else {
            VisionTrail.note("failed-pair")
            setPhotoNote(exchangeID: exchangeID,
                note: VisionUnavailable.pairNotReady.note)
            // Even a look that never happened hands the
            // borrowed pick back (v0.61.0) — the restore
            // is owed on every exit, not just the happy one.
            finishVisionSwitch(exchangeID: exchangeID, switchBack: switchBack, looked: false)
            replyingCount -= 1
            return
        }
        // The person's words are the question; with no words,
        // a short default observation ask stands in.
        let prompt = text.isEmpty
            ? "Describe what you see in this photo, briefly."
            : text
        // v0.100.13: drop the kept text brain BEFORE
        // the vision pair loads (Watch already did;
        // chat didn't — two models resident beside the
        // avatar is the crash). Next text turn reloads.
        brain = nil
        let engine: VisionDescribing = LlamaVisionEngine()
        VisionTrail.note("engine-start", entryID: entry.id)
        let result = await engine.describe(
            image: photo, prompt: prompt,
            modelURL: ModelStore.fileURL(for: entry),
            projectorURL: projectorURL)
        let reply: String
        let looked: Bool
        switch result {
        case .success(let answer):
            VisionTrail.note("engine-answered", entryID: entry.id)
            looked = true
            reply = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        case .failure(let error):
            looked = false
            // v0.60.1: the trail takes the error's whole
            // line — stage plus the engine's own reason —
            // not the bare stage. The note under the photo
            // already quoted the reason (honestLine); the
            // log a field screenshot carries home didn't,
            // and two field failures said only THAT the
            // engine had failed, never why.
            VisionTrail.note(error.trailLine)
            reply = error.honestLine
        }
        // The reply lands like any on-device answer: Shield
        // scans it sentence by sentence before it shows (the
        // engine's own failure lines are scanned too — one
        // rule for everything the assistant says), and the
        // finished exchange joins the durable history unless
        // it was born incognito, exactly as a text answer's
        // finalize does (runOnDeviceAnswer).
        Task { @MainActor in
            if reply.isEmpty {
                self.appendNotice(exchangeID: exchangeID, text: "GUS didn't reply to that.")
            } else {
                var sentences: [String] = []
                reply.enumerateSubstrings(
                    in: reply.startIndex..<reply.endIndex,
                    options: .bySentences
                ) { substring, _, _, _ in
                    if let substring { sentences.append(substring) }
                }
                if sentences.isEmpty { sentences = [reply] }
                for sentence in sentences {
                    let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty { continue }
                    if self.replySentenceAllowed(trimmed, exchangeID: exchangeID) {
                        self.appendReplySentence(exchangeID: exchangeID, sentence: trimmed)
                    }
                }
                if let assembled = self.messages.last(where: {
                    $0.exchangeID == exchangeID && $0.role == .assistant
                })?.text, !assembled.isEmpty,
                   !self.incognitoExchangeIDs.contains(exchangeID) {
                    let replyRecord = self.store.appendLocal(direction: "out", text: assembled)
                    self.builtStoreRevision = self.store.revision
                    if let rid = UUID(uuidString: replyRecord.id) {
                        self.exchangeByRecordId[rid] = exchangeID
                    }
                }
            }
            // The borrowed pick goes back AFTER the answer
            // has landed (v0.61.0) — the switch-back note
            // is the last word of a switched look.
            self.finishVisionSwitch(exchangeID: exchangeID, switchBack: switchBack, looked: looked)
            self.replyingCount -= 1
            self.syncWithCore()
        }
    }

    /// Shield on the way out — the call pump's seam, per
    /// sentence, before the sentence is shown: a blocked
    /// sentence never renders, and one canned line per
    /// exchange says so in its place. A quarantined sentence
    /// is shown; for replies the receipt is the warning.
    private func replySentenceAllowed(_ sentence: String, exchangeID: UUID) -> Bool {
        guard ShieldSettings.enabled else { return true }
        let scan = ShieldScanner.scan(sentence, posture: ShieldSettings.posture)
        record(scan, direction: .assistant, exchangeID: exchangeID)
        guard scan.verdict == .block else { return true }
        if cannedReplyExchanges.insert(exchangeID).inserted {
            appendReplySentence(exchangeID: exchangeID,
                sentence: "I stopped part of that reply — it matched a known injection pattern.")
        }
        return false
    }

    /// The chat's on-device brain, loaded once and kept —
    /// the same presence checks and the same loud failures
    /// as the call's connect path.
    ///
    /// v0.31.0: kept only while it is CURRENT. A brain
    /// switch in the library, a persona pick (the prompt is
    /// part of what a brain loads with), or the demo-pitch
    /// toggle makes the cached instance stale, and the next
    /// answer drops it and loads the new one IN-PROCESS —
    /// the "Switching brains…" state covers the reload —
    /// where through v0.30.0 every one of those waited for
    /// an app restart (Glenn's friction: "Use this brain"
    /// felt like it did nothing).
    private func loadBrain(exchangeID: UUID) async -> LocalBrain? {
        // The ACTIVE PERSONA's brain, same resolution as
        // the call's (v0.21.0 — ActiveBrain in
        // ModelManifest.swift; v0.57.0 — resolved for the
        // picked persona: its assignment-or-default when
        // that's on the phone, else the app-wide pick).
        guard ActiveBrain.resolved(forPersonaID: LocalBrain.activeStarter?.id) != nil else {
            appendNotice(exchangeID: exchangeID,
                text: "The on-device brain isn't downloaded yet — get it in Settings → On-device models, or switch the brain to Core in Settings.")
            return nil
        }
        if let brain, brain.isCurrent() { return brain }
        let swapping = brain != nil
        if swapping {
            isBrainSwitching = true
            // Let the state paint before the load takes the
            // main actor — the operator sees the switch
            // happen instead of a frozen screen.
            await Task.yield()
        }
        // v0.94.21: fallback loader — missing/unloadable
        // stands aside for the best downloaded brain.
        let result = LocalBrain.loadWithFallback(
            personaID: LocalBrain.activeStarter?.id)
        if swapping { isBrainSwitching = false }
        guard let result else {
            appendNotice(exchangeID: exchangeID,
                text: "No on-device brain would load just now — close some apps and try again.")
            return nil
        }
        if let receipt = result.receipt {
            appendNotice(exchangeID: exchangeID, text: receipt)
        }
        brain = result.brain
        return result.brain
    }

    // MARK: Incognito (v0.34.0)

    /// One incognito message: the operator's words appear
    /// at once, the Shield gate runs exactly as it does for
    /// any message (protection without retention — the
    /// verdicts show in the moment, from ephemeral
    /// receipts), and the on-device brain answers. NO store
    /// record is born — the deliberate contrast with send(),
    /// where the record precedes the gate — nothing is
    /// dispatched to the core, and nothing syncs through
    /// either door: incognito stays on this iPhone by
    /// construction, so it answers with the on-device brain
    /// even when the mode picker says Core.
    private func sendIncognito(text: String, photo: Data?) {
        let exchangeID = UUID()
        incognitoExchangeIDs.insert(exchangeID)
        let message = ChatMessage(
            id: UUID(), exchangeID: exchangeID, role: .user,
            text: text, photoData: photo)
        messages.append(message)
        if ShieldSettings.enabled, !text.isEmpty {
            let scan = ShieldScanner.scan(text, posture: ShieldSettings.posture)
            record(scan, direction: .user, exchangeID: exchangeID)
            switch scan.verdict {
            case .block:
                update(message.id) { $0.blocked = true }
                appendNotice(exchangeID: exchangeID,
                    text: "Shield stopped that message — it matched \(scan.primaryRuleID). It never reached the brain, and in incognito nothing about it is kept.")
                return
            case .quarantine:
                update(message.id) { $0.held = true }
                return
            case .allow:
                break
            }
        }
        dispatchIncognito(exchangeID: exchangeID, text: text, photo: photo)
    }

    /// Incognito dispatch: on-device only. A photo cannot
    /// be dispatched to a text brain — the on-device brains
    /// are text-only, and the one surface that could see it
    /// (the core) is exactly where incognito words never
    /// go — so the note on the message says so in plain
    /// words, and a photo-only incognito message ends there.
    /// v0.48.0: the vision engine is the exception, and it
    /// is incognito's own bargain in engine form — the
    /// photo is read on this iPhone and never leaves it —
    /// so a vision-brain photo turn answers in incognito
    /// too, shown and forgotten like every incognito reply.
    private func dispatchIncognito(exchangeID: UUID, text: String, photo: Data?) {
        if let photo {
            // v0.60.0: the same routing decision and the
            // same trail as the ordinary dispatch — an
            // incognito refusal leaves its stage too (the
            // trail holds stages only, never content, so
            // incognito's bargain is kept). The NOTE stays
            // incognito's own line, word for word: what an
            // incognito photo needs said is that it went
            // nowhere.
            VisionTrail.note("attempt")
            if let reason = VisionRouting.unavailableReason() {
                VisionTrail.note(reason.trailStage)
                setPhotoNote(exchangeID: exchangeID,
                    note: "Incognito stays on this iPhone, and this brain can't look at photos — the photo wasn't sent anywhere.")
                if text.isEmpty { return }
            } else {
                VisionTrail.note("routed")
                dispatchVision(exchangeID: exchangeID, text: text, photo: photo)
                return
            }
        }
        dispatchOnDevice(exchangeID: exchangeID, text: text)
    }

    // MARK: Debate (v0.31.0)

    /// The two debaters, resolved from the slot ids —
    /// exactly two while debate is on (the defaults are
    /// Glenn's pairing: the Priest and the Devil).
    private var debateStarters: [PersonaStarter]? {
        guard debateActive else { return nil }
        let pair = [debateLeftID, debateRightID].compactMap { LocalBrain.starter(id: $0) }
        return pair.count == 2 ? pair : nil
    }

    /// The honest header note: a debater whose OWN brain
    /// (its assignedBrainID — v0.57.0: its assignment, else
    /// the brain it ships with; the Devil ships with the
    /// Most open brain) isn't on the phone answers with the
    /// fallback brain instead — said out loud, never
    /// silently.
    var debateFallbackNote: String? {
        guard let pair = debateStarters else { return nil }
        for starter in pair {
            if let entry = GUSModelManifest.entry(id: starter.assignedBrainID),
               !ModelStore.isPresent(entry) {
                let running = ActiveBrain.displayName(ActiveBrain.resolved(forPersonaID: starter.id))
                return "\(starter.name) is running on the \(running) — its own brain (the \(ActiveBrain.displayName(entry))) isn't on this iPhone."
            }
        }
        return nil
    }

    /// Debate is on-device only: two brains, two prompts,
    /// one phone. In Core mode the button says why instead
    /// of pretending (a notice, in the conversation).
    func startDebate() {
        guard mode == .onDevice else {
            appendNotice(exchangeID: UUID(),
                text: "Debate needs the on-device brain — two personas take turns thinking right here on the phone. Switch the call brain to On-device in Settings → Call mode, then start the debate.")
            return
        }
        // A debate is a new session (v0.33.0): the session
        // style (offer suppression, length stance) starts
        // fresh for it, as it does for a call.
        PersonaSessionStyle.reset()
        debateActive = true
        debateTranscript = []
        let names = [debateLeftID, debateRightID]
            .compactMap { LocalBrain.starter(id: $0)?.name }
            .joined(separator: " vs ")
        appendNotice(exchangeID: UUID(),
            text: "Debate started — \(names). Every message gets both answers, each under its own name. Debate chats live in this session only: they aren't saved to your history and never sync to your Mac.")
    }

    func endDebate() {
        guard debateActive else { return }
        debateActive = false
        debateTranscript = []
        appendNotice(exchangeID: UUID(), text: "Debate ended — back to one voice.")
        // A store change that waited out the debate (a
        // Settings-side deletion) reconciles now.
        reloadHistoryIfStoreChanged()
    }

    /// Change a debater mid-debate: the new voice joins
    /// from the next message; the story so far stands.
    func setDebater(slot: Int, id: String) {
        if slot == 0 { debateLeftID = id } else { debateRightID = id }
    }

    /// One debate message: the operator's words appear at
    /// once (session-only — NO store record, unlike a
    /// normal send), the Shield gate runs exactly as it
    /// does for any message, and then both personas answer.
    private func sendDebate(text: String, photoAttached: Bool) {
        let exchangeID = UUID()
        debateExchangeIDs.insert(exchangeID)
        if photoAttached {
            appendNotice(exchangeID: exchangeID,
                text: "Debate is text-only — the photo wasn't sent.")
            if text.isEmpty { return }
        }
        let message = ChatMessage(id: UUID(), exchangeID: exchangeID, role: .user, text: text)
        messages.append(message)
        if ShieldSettings.enabled {
            let scan = ShieldScanner.scan(text, posture: ShieldSettings.posture)
            record(scan, direction: .user, exchangeID: exchangeID)
            switch scan.verdict {
            case .block:
                update(message.id) { $0.blocked = true }
                appendNotice(exchangeID: exchangeID,
                    text: "Shield stopped that message — it matched \(scan.primaryRuleID). It never reached the brain; the scan is recorded in Settings → Security → Shield log.")
                return
            case .quarantine:
                update(message.id) { $0.held = true }
                return
            case .allow:
                break
            }
        }
        runDebate(exchangeID: exchangeID, text: text)
    }

    /// Debate turns chain on the same queue as ordinary
    /// on-device answers — the phone thinks one thought at
    /// a time, whichever surface asked.
    private func runDebate(exchangeID: UUID, text: String) {
        replyingCount += 1
        let previous = localChain
        localChain = Task { [weak self] in
            await previous?.value
            await self?.runDebatePasses(exchangeID: exchangeID, text: text)
        }
    }

    private func runDebatePasses(exchangeID: UUID, text: String) async {
        guard let pair = debateStarters else {
            replyingCount -= 1
            return
        }
        // The session style hears the turn before the
        // passes compose (v0.33.0): each pass builds its
        // prompt fresh through composedPrompt, so a stance
        // change or an offer suppression applies from this
        // message's first answer — rotation and suppression
        // work inside a debate exactly as in a plain chat.
        PersonaSessionStyle.noteUserTurn(text)
        let transcriptBefore = debateTranscript.count
        debateTranscript.append((speaker: "Person", text: text))
        for starter in pair {
            await runDebatePass(exchangeID: exchangeID, starter: starter)
        }
        // And it hears both replies together, so the next
        // message can resolve an offer either debater made.
        let replies = debateTranscript.dropFirst(transcriptBefore)
            .filter { $0.speaker != "Person" }
            .map(\.text)
            .joined(separator: " ")
        if !replies.isEmpty {
            PersonaSessionStyle.noteReply(replies)
        }
        replyingCount -= 1
    }

    /// One persona's answer. Its brain: its OWN brain when
    /// that brain is on the phone (v0.57.0 — the persona
    /// resolution: its assignment, else the brain it ships
    /// with — the Devil on the Most open brain), else the
    /// app-wide fallback — the header note says which case
    /// the debate is in. The
    /// brain instance is built for this pass from the
    /// persona's composed prompt and let go after: two
    /// personas means two system prompts, and a loaded
    /// brain carries exactly one, so a pass loads its own
    /// (the chat's cached brain is a different instance
    /// and is never touched). The reply streams into the
    /// persona's own labeled message, sentence by sentence,
    /// through the same reply-side Shield seam as any
    /// answer.
    private func runDebatePass(exchangeID: UUID, starter: PersonaStarter) async {
        guard let loaded = LocalBrain.loadWithFallback(
                personaID: starter.id,
                systemPrompt: LocalBrain.composedPrompt(starter.effectivePrompt, personaID: starter.id),
                // v0.59.0: the pass answers with THIS
                // persona's generation knobs, not the
                // picked persona's.
                generationPersonaID: starter.id)
        else {
            appendNotice(exchangeID: exchangeID,
                text: "\(starter.name) couldn't answer — its brain isn't downloaded or wouldn't load.")
            return
        }
        let messageID = UUID()
        messages.append(ChatMessage(
            id: messageID, exchangeID: exchangeID, role: .assistant,
            text: "", personaID: starter.id))
        _ = await loaded.brain.respond(to: debateInput(for: starter)) { sentence in
            Task { @MainActor in
                if self.debateSentenceAllowed(sentence, exchangeID: exchangeID, messageID: messageID) {
                    self.appendDebateSentence(sentence, messageID: messageID)
                }
            }
        }
        // The transcript takes the reply as SHOWN (post-scan) —
        // read back from the message itself, whose sentence
        // hops were all submitted before this continuation
        // (the call pump's completion discipline). Anything
        // less would hand a blocked sentence to the OTHER
        // debater as context: blocked words never reach a
        // brain in this app, including the second one.
        let shown = messages.first(where: { $0.id == messageID })?.text ?? ""
        if shown.isEmpty {
            if let i = messages.firstIndex(where: { $0.id == messageID }) {
                messages.remove(at: i)
            }
            appendNotice(exchangeID: exchangeID, text: "\(starter.name) didn't reply to that.")
        } else {
            debateTranscript.append((speaker: starter.name, text: shown))
        }
    }

    /// What a debater is handed: the story so far (recent
    /// turns, both voices and the person's), then the
    /// instruction to answer as themselves. Their persona
    /// prompt — which speaks of a live phone call, since
    /// the starters are written for calls — is steered to
    /// text here: a short paragraph, not spoken sentences.
    private func debateInput(for starter: PersonaStarter) -> String {
        let recent = debateTranscript.suffix(10)
        let story = recent.map { "\($0.speaker): \($0.text)" }.joined(separator: "\n")
        return """
            This is a written debate, not a phone call. The story so far:
            \(story)

            Answer now as \(starter.name), speaking to the Person. If the other \
            side made a point you disagree with, answer it briefly. A short \
            paragraph in plain words — no lists, no markdown.
            """
    }

    /// Shield on a debater's way out — the reply seam,
    /// per sentence, against the persona's own message: a
    /// blocked sentence never renders, and the canned line
    /// takes its place in that persona's bubble (once).
    private func debateSentenceAllowed(_ sentence: String, exchangeID: UUID, messageID: UUID) -> Bool {
        guard ShieldSettings.enabled else { return true }
        let scan = ShieldScanner.scan(sentence, posture: ShieldSettings.posture)
        record(scan, direction: .assistant, exchangeID: exchangeID)
        guard scan.verdict == .block else { return true }
        if debateCannedMessages.insert(messageID).inserted {
            appendDebateSentence(
                "I stopped part of that reply — it matched a known injection pattern.",
                messageID: messageID)
        }
        return false
    }

    private func appendDebateSentence(_ sentence: String, messageID: UUID) {
        guard let i = messages.firstIndex(where: { $0.id == messageID }) else { return }
        messages[i].text += (messages[i].text.isEmpty ? "" : " ") + sentence
    }

    // MARK: Core answers

    private func dispatchCore(exchangeID: UUID, text: String, images: [Data] = []) {
        replyingCount += 1
        Task { [weak self] in
            guard let self else { return }
            do {
                // v0.26.0: the submission carries the message's
                // sync identity — the core records it under its
                // birth identity (this phone is the creating
                // device) and the reply comes back through sync,
                // recognized by ID, never by transcript position.
                let identity = self.userRecordByExchange[exchangeID].map {
                    ChatSubmitSync(
                        id: $0.id, deviceId: $0.deviceId, seq: $0.seq,
                        prevId: $0.prevId, ts: $0.ts)
                }
                // v0.40.0: the phone's composed persona prompt
                // rides the job, so the core answers as the
                // persona picked here — memories included. It
                // is recomposed per job, so a persona switch
                // or a memory write applies to the very next
                // message, exactly as the on-device brain's
                // staleness reload applies it. Over the
                // transport cap the job is refused in words,
                // unsent — the core refuses in the same words
                // at its own door, and a truncated persona
                // would be a wrong one.
                let persona = PersonaContextTransport.current()
                if persona.overCap {
                    if !images.isEmpty {
                        self.setPhotoNote(exchangeID: exchangeID,
                            note: "The photo wasn't sent — the persona context is over the size limit.")
                    }
                    self.appendNotice(exchangeID: exchangeID,
                        text: "The persona context from your phone is over the 16 KB limit for one job — nothing was sent. Trim the persona's prompt or its remembered lines, then try again.")
                    self.replyingCount -= 1
                    return
                }
                let result = try await self.client.chat(text: text, images: images, sync: identity, personaContext: persona.context)
                guard result.ok else {
                    if !images.isEmpty {
                        self.setPhotoNote(exchangeID: exchangeID,
                            note: "The photo wasn't sent — your Mac's GUS refused the message.")
                    }
                    self.appendNotice(exchangeID: exchangeID, text: result.detail)
                    self.replyingCount -= 1
                    return
                }
                if !images.isEmpty {
                    self.setPhotoNote(exchangeID: exchangeID,
                        note: "Photo sent to your Mac — GUS can see it there.")
                }
                self.pendingCoreExchanges.append(exchangeID)
                self.startCorePolling()
            } catch {
                if !images.isEmpty {
                    self.setPhotoNote(exchangeID: exchangeID,
                        note: "The photo wasn't sent — your Mac couldn't be reached.")
                }
                self.appendNotice(exchangeID: exchangeID,
                    text: "Couldn't reach your GUS core: \(error.localizedDescription)")
                self.replyingCount -= 1
            }
        }
    }

    /// Polls sync while any Core exchange is waiting: the
    /// channel is asynchronous, and the reply arrives as a
    /// core-born "out" record in a sync exchange. The loop
    /// makes no request while nothing is pending and dies
    /// with the model.
    private func startCorePolling() {
        guard corePollTask == nil else { return }
        corePollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.pendingCoreExchanges.isEmpty {
                    self.syncWithCore()
                    if let st = try? await self.client.status(),
                       let act = st.settings?.activity {
                        self.activityNote = act.note
                    }
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    // MARK: Sync (v0.26.0)

    /// One sync exchange with the core, in the design's two
    /// steps: name every record ID this phone holds and fold
    /// in what it lacks; then push the records the core still
    /// wants. Best-effort by design — offline is a normal
    /// state for this app, a failed exchange changes nothing,
    /// and the stores converge on the next one that lands.
    ///
    /// v0.34.0: tombstones ride both steps — the answer's
    /// missingTombstones fold in with the arrivals (and take
    /// their targets off this screen), and the push step
    /// sends wanted tombstones beside wanted messages. The
    /// have-list already names tombstone IDs (the store's
    /// allIds is one record space), which is what stops the
    /// core from ever asking for a deleted message back.
    func syncWithCore() {
        guard coreConnected, !syncInFlight else { return }
        syncInFlight = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.syncInFlight = false }
            do {
                let first = try await self.client.chatSync(
                    deviceId: self.store.deviceId,
                    haveIds: self.store.allIds,
                    messages: [])
                let arrivals = self.store.ingest(
                    first.missing.map { SyncedChatRecord(wire: $0) },
                    tombstones: (first.missingTombstones ?? []).map {
                        SyncedChatTombstone(wire: $0)
                    },
                    reactions: (first.missingReactions ?? []).map {
                        SyncedChatReaction(wire: $0)
                    })
                self.processArrivals(arrivals.added)
                if !arrivals.removedIds.isEmpty {
                    self.removeViewMessages(forRecordIds: arrivals.removedIds)
                }
                self.builtStoreRevision = self.store.revision
                self.refreshReactions()
                let wantedMessages = self.store.messages(forIds: first.wantIds)
                let wantedTombstones = self.store.tombstones(forIds: first.wantIds)
                let wantedReactions = self.store.reactions(forIds: first.wantIds)
                if !wantedMessages.isEmpty || !wantedTombstones.isEmpty
                    || !wantedReactions.isEmpty {
                    _ = try await self.client.chatSync(
                        deviceId: self.store.deviceId,
                        haveIds: self.store.allIds,
                        messages: wantedMessages.map { $0.wire },
                        tombstones: wantedTombstones.map { $0.wire },
                        reactions: wantedReactions.map { $0.wire })
                }
            } catch {
                // Unreachable core: nothing folded, nothing
                // lost — every record is durable on this side.
            }
        }
    }

    // MARK: Deletion (v0.34.0)

    /// Whether a view message is a durable store record —
    /// the context menu's Delete shows only for these.
    /// Notices, debate turns, and incognito turns are
    /// session-only: there is nothing durable to delete,
    /// and offering a Delete that deletes nothing would be
    /// a lie in the menu.
    func isRecordBacked(_ message: ChatMessage) -> Bool {
        store.record(id: message.id.uuidString.lowercased()) != nil
    }

    /// Delete one message, everywhere it lives: the store
    /// tombstones it (its content leaves the file; the
    /// tombstone — content-free — stays and syncs), the
    /// bubble leaves this screen in the same beat, and the
    /// sync kicked off here carries the tombstone to the
    /// core, where the same removal lands on the Mac.
    func deleteMessage(_ message: ChatMessage) {
        let targetId = message.id.uuidString.lowercased()
        guard store.record(id: targetId) != nil else { return }
        store.deleteLocal(targetId: targetId)
        removeViewMessages(forRecordIds: [targetId])
        refreshReactions()
        builtStoreRevision = store.revision
        syncWithCore()
    }

    // MARK: Memory (v0.39.0)

    /// Remember one of the operator's own messages for the
    /// ACTIVE persona: the words move into that persona's
    /// bucket in PersonaMemoryStore — on this iPhone only,
    /// never part of chat history, never synced — and a
    /// notice in the conversation names where they went.
    /// The write changes the persona's composed prompt, so
    /// the holders' staleness check reloads the brain
    /// between turns and the memory is live from the next
    /// answer. The menu offers this only for the operator's
    /// own, unheld, unblocked messages and never in
    /// incognito; the guards repeat here so the door has
    /// one lock, not two copies of it.
    func remember(_ message: ChatMessage) {
        guard message.role == .user, !incognito,
              !message.held, !message.blocked else { return }
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        PersonaMemoryStore.shared.add(text, to: LocalBrain.activeMemoryPersonaID)
        let name = LocalBrain.activeDisplayName
        appendNotice(exchangeID: message.exchangeID,
            text: "Remembered for \(name). It lives in \(name)'s memory on this iPhone only — not in your chat history, and it never syncs to your Mac.")
    }

    /// Take record-backed bubbles off the screen — a local
    /// delete, or tombstones that arrived in a sync. The
    /// exchange bookkeeping for the removed records goes
    /// with them.
    private func removeViewMessages(forRecordIds ids: [String]) {
        let uuids = Set(ids.compactMap { UUID(uuidString: $0) })
        guard !uuids.isEmpty else { return }
        messages.removeAll { uuids.contains($0.id) }
        for uuid in uuids {
            exchangeByRecordId.removeValue(forKey: uuid)
        }
        let idSet = Set(ids)
        userRecordByExchange = userRecordByExchange.filter { !idSet.contains($0.value.id) }
    }

    /// Fold newly arrived records into the view, at their
    /// canonical positions. "out" records get the arrival
    /// scan a Core reply has always gotten (below); "in"
    /// records are the operator's own words from another
    /// surface — the core's Shield ingress scanned them when
    /// they were submitted there, and sync itself never
    /// dispatches anything to a brain, so there is no
    /// unscanned path from a synced record to a model.
    private func processArrivals(_ records: [SyncedChatRecord]) {
        for record in records {
            guard let rid = UUID(uuidString: record.id) else { continue }
            if record.direction == "out" {
                let exchangeID: UUID
                if !pendingCoreExchanges.isEmpty {
                    exchangeID = pendingCoreExchanges.removeFirst()
                    replyingCount -= 1
                } else if let preceding = precedingExchange(for: record) {
                    exchangeID = preceding
                } else {
                    exchangeID = UUID()
                }
                exchangeByRecordId[rid] = exchangeID
                let shown = scannedReplyText(exchangeID: exchangeID, text: record.text)
                insertViewMessage(
                    ChatMessage(id: rid, exchangeID: exchangeID, role: .assistant, text: shown),
                    record: record)
            } else {
                exchangeByRecordId[rid] = rid
                var message = ChatMessage(
                    id: rid, exchangeID: rid, role: .user, text: record.text)
                if let photos = record.photos, photos > 0 {
                    message.photoNote = photos == 1 ? "1 photo" : "\(photos) photos"
                }
                insertViewMessage(message, record: record)
            }
        }
    }

    /// The exchange a synced reply belongs to when no Core
    /// exchange is pending: the nearest preceding "in"
    /// record's exchange (a reply from a conversation the
    /// desk had — it renders under the words it answered).
    private func precedingExchange(for record: SyncedChatRecord) -> UUID? {
        let ordered = store.ordered
        guard let index = ordered.firstIndex(where: { $0.id == record.id }) else { return nil }
        for prior in ordered[..<index].reversed() where prior.direction == "in" {
            if let rid = UUID(uuidString: prior.id) {
                return exchangeByRecordId[rid] ?? rid
            }
        }
        return nil
    }

    /// Insert a record-backed message at its canonical
    /// position among the view's record-backed messages.
    /// Session ephemera (notices, the streaming bubble) are
    /// not in the canonical order and keep their places.
    private func insertViewMessage(_ message: ChatMessage, record: SyncedChatRecord) {
        let ordered = store.ordered
        guard let index = ordered.firstIndex(where: { $0.id == record.id }) else {
            messages.append(message)
            return
        }
        let laterIds = Set(ordered[(index + 1)...].map { $0.id.lowercased() })
        if let at = messages.firstIndex(where: {
            laterIds.contains($0.id.uuidString.lowercased())
        }) {
            messages.insert(message, at: at)
        } else {
            messages.append(message)
        }
    }

    /// A Core reply, scanned whole on arrival — Core replies
    /// arrive whole, not sentence by sentence. The receipt
    /// is written before the text is shown, and a blocked
    /// reply is replaced by the canned line: the words
    /// themselves never render. A quarantined reply is
    /// shown; the receipt carries the warning. The STORE
    /// always keeps the record verbatim — the substitution
    /// is display-only, or the two stores' copies of one
    /// message would diverge and every merge would conflict.
    private func scannedReplyText(exchangeID: UUID, text: String) -> String {
        var shown = text
        if ShieldSettings.enabled {
            let scan = ShieldScanner.scan(text, posture: ShieldSettings.posture)
            record(scan, direction: .assistant, exchangeID: exchangeID)
            if scan.verdict == .block {
                shown = "I stopped part of that reply — it matched a known injection pattern."
            }
        }
        return shown
    }

    // MARK: Shared helpers

    private func record(_ scan: ShieldScanResult, direction: ShieldDirection, exchangeID: UUID) {
        // v0.34.0: incognito exchanges — and a debate
        // running inside incognito — get EPHEMERAL receipts:
        // the verdict displays in the moment exactly as
        // usual, but nothing is written to the persistent
        // Shield log. The log's receipts bind a content hash
        // and a timestamp to this device forever; in
        // incognito that is retention by the back door, and
        // retention by the back door is still retention.
        let ephemeral = incognitoExchangeIDs.contains(exchangeID)
            || (incognito && debateExchangeIDs.contains(exchangeID))
        let receipt = ephemeral
            ? ShieldReceiptLog.shared.recordEphemeral(scan, direction: direction)
            : ShieldReceiptLog.shared.record(scan, direction: direction)
        receiptsByExchange[exchangeID, default: []].append(receipt)
    }

    private func appendReplySentence(exchangeID: UUID, sentence: String) {
        if let i = messages.lastIndex(where: { $0.exchangeID == exchangeID && $0.role == .assistant }) {
            messages[i].text += (messages[i].text.isEmpty ? "" : " ") + sentence
        } else {
            messages.append(ChatMessage(exchangeID: exchangeID, role: .assistant, text: sentence))
        }
    }

    private func appendNotice(exchangeID: UUID, text: String) {
        messages.append(ChatMessage(exchangeID: exchangeID, role: .notice, text: text))
    }

    private func update(_ id: UUID, _ change: (inout ChatMessage) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[i])
    }
}

/// The hamburger's Settings door (v0.35.0): the full
/// Settings view in a sheet, with a Done of its own (the
/// picker sheet's house pattern). SettingsView carries its
/// own navigation stack; the Done rides its bar.
private struct SettingsSheet: View {
    @ObservedObject var session: SessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingsView(model: session)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
    }
}

/// (v0.58.1: the hamburger's About sheet that stood
/// here is gone — About lives at the bottom of Settings
/// now, its only door. The section itself lives in
/// SettingsView.swift.)
