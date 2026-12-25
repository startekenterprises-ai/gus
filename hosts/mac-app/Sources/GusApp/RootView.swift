import AppKit
import SwiftUI

/// The Desktop 1 layout, mapped from the operator's design target:
///
///   [icon rail] [ top bar + section content ] [ tabbed sidebar ]
///
/// Chat is the home screen (the operator's rule #1: never buried).
/// The right sidebar is persistent at full width, like the
/// target's — v0.10.1 gives it tabs (Activity · Approvals ·
/// Identity) where it used to stack identity over approvals —
/// and folds away when the window is shrunk narrow (GUI polish,
/// 2026-11-16; see body). The conversation list is not in a
/// sidebar at all anymore: the top bar's Chats button slides it
/// over the window (v0.10.1, the Muse app's arrangement).
struct RootView: View {
    @StateObject private var model = DesktopModel()
    /// v0.14.0: the Settings section's model, owned here (the
    /// Settings section is part of this window now). Constructing
    /// it is cheap — its load() fires from SettingsRootView's
    /// onAppear, not at app launch.
    @StateObject private var settingsModel = SettingsModel()
    @AppStorage("gus.board.enabled") private var boardEnabled = true
    @AppStorage("gus.board.placement") private var boardPlacement = "main"
    @AppStorage("gus.board.sideVisible") private var boardSideVisible = true
    /// v0.100.10: highlights strip pin — on = top of every
    /// section, off = Chat only (state itself lives in
    /// BoardHighlightsStrip / Settings).
    @AppStorage("gus.board.highlightsAlwaysTop") private var highlightsAlwaysTop = true

    var body: some View {
        // v0.14.5: the launch gate stands in front of the main
        // window — a neutral placeholder until the session
        // readout lands, the login screen while the gate is
        // active, and the window itself once this launch may
        // pass. The frame, polling, and setup-sheet modifiers
        // apply to whichever face is up.
        Group {
            if !model.sessionChecked {
                launchPlaceholder
            } else if model.loginGateActive {
                LoginView(model: model)
            } else {
                mainContent
            }
        }
        .frame(minWidth: 440, idealWidth: 1180, maxWidth: .infinity,
               minHeight: 420, idealHeight: 760, maxHeight: .infinity)
        // v0.100.10: self-upgrade check on launch, per its
        // mode (off = nothing, ask = report, auto = check +
        // prepare only; installing is always a human click).
        .task { SelfUpgradeModel.shared.checkOnLaunchIfEnabled() }
        // v0.14.0 (shell performance): the desktop poll runs
        // only while the root view is on screen.
        .onAppear { model.pollingSuspended = false }
        .onDisappear { model.pollingSuspended = true }
        // v0.8: the first-run setup flow, in the app — auto-shown
        // once by the model when a fresh install can't think yet,
        // and re-openable from the menu or Settings → General.
        .sheet(isPresented: $model.setupPresented) {
            SetupFlowView(model: model)
        }
        // v0.93.6 (Glenn): Settings popup — modal sheet
        // over the app with an X to close, replacing the
        // embedded section. Selecting Settings anywhere
        // (rail, menu, deep link) presents it; the X (or
        // Esc) returns to Chat. Changes apply as made;
        // pane Save buttons that commit secrets/policy
        // to the panel remain, by design.
        .sheet(isPresented: settingsPresentedBinding) {
            SettingsRootView(
                model: settingsModel,
                section: settingsSectionBinding,
                onClose: { model.section = .chat }
            )
            .frame(width: 940, height: 660)
            // v0.93.6 (Glenn): Muse-style popup — big
            // curved corners, not a square sheet.
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(GusTheme.hairline, lineWidth: 1))
        }
    }

    /// The launch placeholder: shown for the moment between
    /// the window opening and the session readout landing, so
    /// the main window never flashes ahead of its own gate.
    private var launchPlaceholder: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("Starting GUS…")
                .font(.callout)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mainContent: some View {
        // GUI polish (2026-11-16): the window shrinks to a
        // compact, Muse-app-like size now. Below ~780 pt wide
        // the right sidebar folds away — chat stays whole, and
        // nothing is lost that can't be reached: chat-job
        // approvals still surface inline above the composer,
        // the rail's Approvals entry carries the parked count
        // as a badge, and widening the window brings the
        // sidebar back. The floor (440×420, mirrored in
        // MainWindow's minSize) is rail + a usable chat column.
        // v0.11.0: the FLOOR stays, the DEFAULT grows back —
        // with only a min frame, the hosting controller opened
        // the window at the compact floor, and the operator's
        // field report was that the app now opens too small.
        // The ideal size below (the pre-v0.10.0 full three-pane
        // size) is what a fresh window opens at; shrinking to
        // the floor by hand works exactly as before.
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    // zIndex 1 (v0.72.0): the rail's hover
                    // bubbles overflow into the content
                    // column and must draw above it.
                    RailView(model: model)
                        .zIndex(1)
                    Divider()
                    VStack(spacing: 0) {
                        TopBarView(model: model)
                        Divider()
                        // v0.100.10: board highlights across
                        // the top, below the chat header —
                        // cards, pull-down to the full board,
                        // minimize/hide, all persisted. The
                        // board main pane already IS the full
                        // board, so the strip stands down there.
                        if boardEnabled && model.section != .board
                            && (highlightsAlwaysTop || model.section == .chat) {
                            BoardHighlightsStrip(onOpenBoardMain: {
                                boardPlacement = "main"
                                model.section = .board
                            })
                        }
                        Group {
                            switch model.section {
                            case .chat:
                                ChatView(model: model)
                            case .jobs:
                                JobsView(model: model)
                            case .approvals:
                                ApprovalsView(model: model)
                            case .gateways:
                                GatewaysView(model: model)
                            case .board:
                                // Full-width main pane (v0.100.4):
                                // glance + embedded Portal/Intake
                                // get the whole content column.
                                BoardTabView(
                                    onDisable: { model.section = .chat },
                                    onPopToSide: { model.section = .chat })
                            case .settings:
                                // v0.93.6 (Glenn): Settings is a
                                // popup over the app (Muse's
                                // pattern), not an embedded
                                // section — chat stays behind it.
                                ChatView(model: model)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // v0.14.0: the Settings section needs the
                    // width — its own pane list rides inside it —
                    // so the right sidebar stands down there.
                    if proxy.size.width >= 780 && model.section != .board {
                        Divider()
                        if boardEnabled && boardPlacement == "side" && boardSideVisible {
                            BoardTabView(
                                onDisable: { model.section = .chat },
                                compact: true,
                                onExpandMain: { model.section = .board })
                                .frame(width: 360)
                        } else {
                            SidebarView(model: model)
                        }
                    }
                }
                if model.chatsPanelPresented {
                    ChatsSlideOver(model: model)
                }
                // v0.100.16: the call popout — mini panel or
                // edge tab floating over whatever section
                // is up (the board included), docked to the
                // chosen side. Full mode renders nothing
                // here: the stage leads Chat as before. The
                // overlay is only the panel's own bounds,
                // so the board underneath keeps every
                // other click.
                if model.voiceInCall && model.callPopoutMode != .full {
                    Group {
                        if model.callPopoutMode == .mini {
                            MacCallMiniPanel(model: model)
                                .padding(14)
                        } else {
                            MacCallEdgeTab(model: model)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: model.callPopoutEdge.alignment)
                    .zIndex(2)
                }
                // ⌘J / ⌘K (v0.75.0, the operator's
                // direction): the rail's keyboard
                // shortcuts — ⌘J jumps to Chat, ⌘K opens
                // the conversation list (today's
                // find-a-message surface; full search is
                // Desktop 2). Invisible catcher buttons:
                // the shortcuts join the window's responder
                // chain without a visible control.
                Group {
                    Button("") { model.section = .chat }
                        .keyboardShortcut("j", modifiers: .command)
                    Button("") { model.chatsPanelPresented = true }
                        .keyboardShortcut("k", modifiers: .command)
                }
                .opacity(0)
                .allowsHitTesting(false)
                .frame(width: 0, height: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GusTheme.paper)
            .animation(.easeInOut(duration: 0.18), value: model.chatsPanelPresented)
        }
    }

    /// v0.14.0: the Settings pane selection as the optional
    /// binding SettingsRootView's List wants — the model's
    /// non-optional settingsSection underneath (a nil selection
    /// in the List reads as General, exactly as the old
    /// window's `section ?? .general` did).
    private var settingsPresentedBinding: Binding<Bool> {
        Binding(
            get: { model.section == .settings },
            set: { if !$0 { model.section = .chat } }
        )
    }

    private var settingsSectionBinding: Binding<SettingsSection?> {
        Binding(
            get: { model.settingsSection },
            set: { model.settingsSection = $0 ?? .general }
        )
    }
}

/// The window's top bar: the Chats slide-over toggle, the
/// conversation title, the Call button, and the Invite
/// button. The Call button MOVED here from the composer (GUI
/// polish, 2026-11-16, the operator's layout call — the Muse
/// app's arrangement: Call up top, beside Invite). History,
/// so the next reader doesn't re-litigate it: the top bar's
/// first Call was a disabled Desktop-1 placeholder; v0.9.8
/// unified both bars on one VoiceCallButton; v0.9.9 removed
/// this bar's copy because TWO working Call buttons confused
/// more than they helped. That rule stands — there is still
/// exactly ONE Call button, the same VoiceCallButton, wired
/// to the same action and state. It just lives here now.
/// Invite was the bar's other placeholder (a delegate
/// invite, disabled with its reason) until v0.10.1 made it
/// real on its honest terms: GUS has no accounts, so it
/// shares the public GUS page through the Mac's share sheet
/// (see DesktopModel.invite).
struct TopBarView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.chatsPanelPresented.toggle()
            } label: {
                Label("Chats", systemImage: "sidebar.left")
                    .font(.callout)
                    .fontWeight(.medium)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(GusTheme.surfaceMuted))
                    .foregroundColor(.primary)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("Chats — slide out the conversation list. GUS keeps one durable conversation; this is where it lives, with New chat beside it.")
            // v0.90.1: who you are talking to, in the
            // header — avatar, name, a status dot, and
            // the persona on. The sidebar carries the
            // same identity at full size; this is its
            // glanceable echo, and it stays when the
            // sidebar folds away in a narrow window.
            HStack(spacing: 8) {
                Image(nsImage: model.displayAvatarImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 30, height: 30)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(GusTheme.gold.opacity(0.55), lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(model.displayName)
                            .font(.headline)
                            .lineLimit(1)
                        Circle()
                            .fill(model.reachable ? Color.green : Color.secondary)
                            .frame(width: 7, height: 7)
                    }
                    Text(model.activePersona.map { "with \($0.name)" } ?? "General")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .help("This GUS — \(model.statusLine). The persona named here is the one answering; pick another in the strip below the header.")
            Spacer()
            // v0.35.0: the protection shortcut + the DEFCON
            // status, on the main screen (Glenn's direction):
            // how protected this Mac is, at a glance, from its
            // own settings — and one click to the Protection
            // home that shows the whole posture. The badge
            // waits for the first status readout; the button
            // is always there.
            // v0.93.6 (Glenn): DEFCON + Protection are
            // ONE button — shield, level, and label in a
            // single pill that opens Settings → Protection.
            Button {
                model.settingsSection = .protection
                model.section = .settings
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "shield.fill")
                    if let status = model.status {
                        let level = ProtectionStatus.current(status: status)
                        Circle().fill(level.color)
                            .frame(width: 7, height: 7)
                        Text("DEFCON \(level.level) · \(level.label)")
                    } else {
                        Text("Protection")
                    }
                }
                .font(.callout)
                .fontWeight(.medium)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(
                    model.status.map {
                        ProtectionStatus.current(status: $0).color.opacity(0.16)
                    } ?? GusTheme.surfaceMuted))
                .foregroundColor(.primary)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help(model.status.map {
                "Protection — DEFCON \(ProtectionStatus.current(status: $0).level) \(ProtectionStatus.current(status: $0).label). \(ProtectionStatus.current(status: $0).summary(status: $0)) One click to the whole posture (Settings → Protection)."
            } ?? "Protection — the whole posture on one screen: Governor enforcement, the Shield gate, budget, and the rest (Settings → Protection).")
            .accessibilityLabel("Protection status, opens Protection settings")
            // v0.100.16: pop the live call out over the
            // board (or tuck it back to the full stage).
            // Only while a call runs; the button is also
            // the always-visible way back from the edge
            // tab, so hiding can never strand the call.
            if model.voiceInCall {
                Button {
                    if model.callPopoutMode == .full {
                        model.setCallPopoutMode(.mini, openBoard: true)
                    } else {
                        model.section = .chat
                        model.setCallPopoutMode(.full)
                    }
                } label: {
                    Label(model.callPopoutMode == .full
                          ? "Board + call" : "Full call",
                          systemImage: model.callPopoutMode == .full
                          ? "rectangle.on.rectangle" : "arrow.up.left.and.arrow.down.right")
                        .font(.callout)
                        .fontWeight(.medium)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(GusTheme.surfaceMuted))
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)
                .gusHandCursor()
                .help(model.callPopoutMode == .full
                      ? "See the Endeavor board during this call — the call shrinks to a movable mini panel over the board, with mute, end, board refresh, and Share screen on it. Drag it anywhere, dock or hide it to any side."
                      : "Back to the full call stage in Chat")
            }
            VoiceCallButton(model: model)
            Button {
                model.invite()
            } label: {
                Label("Invite", systemImage: "person.badge.plus")
                    .font(.callout)
                    .fontWeight(.medium)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(GusTheme.surfaceMuted))
                    .foregroundColor(.primary)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("Invite someone to get GUS — opens this Mac's share sheet with a line about GUS and the public page link, to send by Messages, Mail, or AirDrop. GUS has no accounts, so there is nothing to join; the invite points at where to get it.")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(GusTheme.paper)
    }
}

/// The Chats slide-over (v0.10.1 — the operator's layout
/// call, the Muse app's arrangement): the conversation
/// list slides over the window from the top bar's button
/// instead of living in a sidebar, and the sidebar keeps
/// only the icon rail and navigation. Honest contents: the
/// panel keeps ONE durable operator conversation — this
/// window, Telegram, and voice all land in it — so the list
/// is that conversation, shown with its live shape (last
/// words, message count, last activity), plus New chat.
/// Selecting the conversation goes to Chat and closes the
/// panel; a tap on the scrim closes it too.
struct ChatsSlideOver: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.25)
                .onTapGesture { model.chatsPanelPresented = false }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Chats")
                        .font(.headline)
                    Spacer()
                    Button {
                        model.chatsPanelPresented = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .gusHandCursor()
                    .help("Close the chat list")
                }
                .padding(12)
                Divider()
                Button {
                    model.section = .chat
                    model.chatsPanelPresented = false
                } label: {
                    conversationRow
                }
                .buttonStyle(.plain)
                .gusHandCursor()
                .help("Open the conversation — the Chat home screen shows the whole transcript")
                Button {
                    model.newChat()
                    model.chatsPanelPresented = false
                } label: {
                    Label("New chat", systemImage: "square.and.pencil")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .gusHandCursor()
                .help("New chat — a fresh turn in the same durable conversation, with the composer focused and ready")
                Divider()
                Text("GUS keeps one durable conversation: messages from this window, Telegram, and voice calls all land in it, and the transcript is the record. A new chat is a fresh turn in that conversation, not a separate thread.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(12)
                Spacer()
            }
            .frame(width: 280)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(GusTheme.paper)
            .shadow(radius: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.move(edge: .leading))
    }

    private var conversationRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Current conversation")
                .fontWeight(.semibold)
            if let last = model.chatMessages.last {
                Text(last.text)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                Text("\(model.chatMessages.count) message\(model.chatMessages.count == 1 ? "" : "s") · last at \(GusFormat.time(last.ts))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            } else {
                Text("No messages yet — say hello from the Chat screen.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(model.section == .chat ? GusTheme.gold.opacity(0.22) : Color.clear)
    }
}

/// The slim icon rail: Chat · Search (Desktop 2, disabled) ·
/// Jobs · Approvals · Gateways · Shield · New chat, and at
/// the bottom the Menu alone (Check for updates and Settings
/// live inside it — v0.75.0 removed the duplicate rail
/// buttons for both, the operator's direction). Icon-only,
/// always visible. GUI polish (2026-11-16) brought it to parity with
/// the layout target's rail — under the house rule that every
/// entry is either a real destination/action or an honest
/// disabled placeholder: Approvals opens the queue + history
/// as a section (the same records the right sidebar carries),
/// the download icon runs the app's real Check for Updates,
/// and the hamburger is a menu of real actions (no dead
/// entries anywhere). v0.10.1: every entry's tooltip is a
/// real blurb — what it is and what it does — not the bare
/// name the icon already implies (the operator's field
/// report: the side panel's buttons explained nothing).
/// v0.72.0 (the operator's direction): the blurbs move
/// from the system tooltip into a bubble of the app's own
/// that pops up beside the button on hover — quicker to
/// arrive, big enough to read — and the rail gains the
/// Shield entry it was missing.
struct RailView: View {
    @ObservedObject var model: DesktopModel
    /// Board & intake toggle (default ON; off in the Board
    /// pane itself = full back-out, rail entry gone).
    @AppStorage("gus.board.enabled") private var boardEnabled = true
    @AppStorage("gus.board.placement") private var boardPlacement = "main"
    @AppStorage("gus.board.sideVisible") private var boardSideVisible = true
    /// v0.100.10: rail buttons toggleable in Settings →
    /// General (focused/enterprise customization), persisted
    /// per button. The bottom Menu is NEVER toggleable — it
    /// carries Settings, the way back to these switches —
    /// and Chat reappears if New chat is also hidden, so
    /// the home screen can never be stranded away.
    @AppStorage("gus.rail.chat") private var showChat = true
    @AppStorage("gus.rail.search") private var showSearch = true
    @AppStorage("gus.rail.jobs") private var showJobs = true
    @AppStorage("gus.rail.approvals") private var showApprovals = true
    @AppStorage("gus.rail.gateways") private var showGateways = true
    @AppStorage("gus.rail.shield") private var showShield = true
    @AppStorage("gus.rail.newChat") private var showNewChat = true
    private var chatVisible: Bool { showChat || !showNewChat }
    /// The rail entry currently wearing the hover bubble
    /// (its label), and the delayed-show work behind it —
    /// the bubble waits a beat so a pointer sweeping the
    /// rail doesn't strobe every blurb it crosses.
    @State private var bubbleLabel: String?
    @State private var bubbleWork: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 8) {
            if chatVisible {
            railButton(symbol: "bubble.left.and.bubble.right", label: "Chat",
                       help: "Chat — the home screen: talk to GUS here. Every message goes through the same scan, caps, and receipts as any channel. Clicking pops out the conversation list; ⌘J jumps here from anywhere in the window.",
                       selected: model.section == .chat) {
                model.section = .chat
                model.chatsPanelPresented = true
            }
            }
            // Search is a Desktop 2 feature — present in the layout,
            // disabled with the reason rather than fake-working.
            // v0.75.0: it wears the same hover bubble as every
            // other entry (the operator's field report: it was
            // the one icon with no words at all). The button
            // itself stays disabled; the wrapper carries the
            // hover, so the bubble arrives anyway.
            if showSearch {
            ZStack {
                Button {
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18))
                        .frame(width: 38, height: 38)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(true)
            }
            .onHover { hoverChanged($0, label: "Search") }
            .overlay(alignment: .center) {
                if bubbleLabel == "Search" {
                    hoverBubble(label: "Search",
                                blurb: "Search — find a past message or job. ⌘K opens the conversation list today; full search arrives in Desktop 2.")
                }
            }
            .accessibilityLabel("Search")
            }
            if showJobs {
            railButton(symbol: "checklist", label: "Jobs",
                       help: "Jobs — everything GUS has run, newest first: state, cost in dollars, outcome, and the settlement receipt for each job.",
                       selected: model.section == .jobs) {
                model.section = .jobs
            }
            }
            // Approvals & history as a section (GUI polish,
            // 2026-11-16): the pending queue and its resolution
            // history, badged with the parked count — which is
            // also what keeps parked approvals visible when the
            // window is narrow and the right sidebar is folded.
            if showApprovals {
            railButton(symbol: "doc.text", label: "Approvals",
                       help: "Approvals — consequential actions parked for your yes or no, with the history of how past ones were resolved. The badge counts what's waiting.",
                       selected: model.section == .approvals,
                       badge: model.approvals.count) {
                model.section = .approvals
            }
            }
            if showGateways {
            railButton(symbol: "square.grid.2x2", label: "Gateways",
                       help: "Gateways — the connections on file: model provider, the Agent-Shield gate, Telegram, the Mac bridge, delegates, and the Governor's caps.",
                       selected: model.section == .gateways) {
                model.section = .gateways
            }
            }
            if boardEnabled {
                railButton(symbol: "list.bullet.rectangle", label: "Endeavor board",
                           help: "Endeavor board — the full Portal board embedded in the main pane, or the glance popped to the side panel beside Chat (Settings → General). The highlights strip across the top pulls down into the full board. Your Portal token powers the glance and highlights; the web board carries its own sign-in.",
                           selected: model.section == .board
                               || (boardPlacement == "side" && boardSideVisible)) {
                    if boardPlacement == "side" {
                        boardSideVisible.toggle()
                        if boardSideVisible && model.section == .board {
                            model.section = .chat
                        }
                    } else {
                        model.section = .board
                    }
                }
            }
            // v0.72.0: the Shield's own rail entry (the
            // operator's direction) — protection is the
            // headline, and the rail was the one surface
            // that didn't carry it. The same destination as
            // the top bar's Protection button.
            if showShield {
            railButton(symbol: "shield.fill", label: "Shield",
                       help: "Shield — the protection home: Governor enforcement, the Shield gate, budget, and the rest of the posture on one screen (Settings → Protection). The D-number badge on the icon is this Mac's DEFCON level right now, the same readout the top bar carries.",
                       selected: model.section == .settings && model.settingsSection == .protection,
                       defcon: model.status.map { ProtectionStatus.current(status: $0) }) {
                model.settingsSection = .protection
                model.section = .settings
            }
            }
            if showNewChat {
            Divider()
                .frame(width: 30)
            railButton(symbol: "square.and.pencil", label: "New chat",
                       help: "New chat — jump to Chat with the composer focused, ready for a fresh message.",
                       selected: false) {
                model.newChat()
            }
            }
            Spacer()
            // The bottom hamburger (v0.75.0, the operator's
            // direction): the rail's ONE bottom door. Through
            // v0.74.0 the bottom also carried a Check for
            // updates button and a Settings gear, duplicating
            // this menu's own items — both are gone, and the
            // menu itself is down to the two things that
            // belong here: Check for updates (the app
            // delegate owns the check, and the install
            // prompt after it) and Settings (the gear's old
            // notification). New chat keeps its own rail
            // button above; the setup guide lives in
            // Settings → General, where it always also was.
            Menu {
                Button("Check for updates") {
                    NotificationCenter.default.post(name: .gusCheckForUpdates, object: nil)
                }
                Button("Settings") {
                    NotificationCenter.default.post(name: .gusOpenSettings, object: nil)
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 18))
                    .frame(width: 38, height: 38)
                    .foregroundColor(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 38, height: 38)
            .onHover { hoverChanged($0, label: "Menu") }
            .overlay(alignment: .center) {
                if bubbleLabel == "Menu" {
                    hoverBubble(label: "Menu",
                                blurb: "Menu — Check for updates and Settings.")
                }
            }
            .accessibilityLabel("Menu")
        }
        .padding(.vertical, 12)
        .frame(width: 64)
        .background(GusTheme.surfaceMuted.opacity(0.65))
        .animation(.easeInOut(duration: 0.12), value: bubbleLabel)
    }

    private func railButton(symbol: String, label: String, help: String, selected: Bool, badge: Int = 0, defcon: ProtectionStatus? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(selected ? GusTheme.gold.opacity(0.28) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(selected ? GusTheme.gold.opacity(0.55) : Color.clear)
                )
                .foregroundColor(selected ? GusTheme.navy : .secondary)
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange))
                            .foregroundColor(.white)
                    }
                }
                // The DEFCON badge (v0.75.0, the operator's
                // direction): the Shield entry carries this
                // Mac's level on the icon itself — D4 and
                // its kin, in the level's own color, the way
                // the iPhone's Shield shows it.
                .overlay(alignment: .bottomTrailing) {
                    if let defcon {
                        Text("D\(defcon.level)")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 3)
                            .padding(.vertical, 0.5)
                            .background(Capsule().fill(defcon.color))
                            .foregroundColor(.white)
                            .offset(x: 5, y: 5)
                    }
                }
        }
        .buttonStyle(.plain)
        .onHover { hoverChanged($0, label: label) }
        .overlay(alignment: .center) {
            if bubbleLabel == label {
                hoverBubble(label: label, blurb: help)
            }
        }
        .accessibilityLabel(label)
    }

    /// The hover bookkeeping behind the bubbles (v0.72.0):
    /// entering an entry schedules its bubble a beat out
    /// (a pointer sweeping the rail shows nothing);
    /// leaving cancels the schedule and drops the bubble.
    /// v0.75.0: entering also pushes the clickable
    /// cursor and leaving pops it, so it rides exactly
    /// the entries the bubbles do. v0.90.3: that cursor
    /// is the Shield spear now (GusCursor.swift), the
    /// same one every clickable in the window wears.
    private func hoverChanged(_ inside: Bool, label: String) {
        bubbleWork?.cancel()
        if inside {
            GusHandCursor.push()
            let work = DispatchWorkItem { bubbleLabel = label }
            bubbleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        } else {
            GusHandCursor.pop()
            if bubbleLabel == label {
                bubbleLabel = nil
            }
        }
    }

    /// The hover bubble itself: the entry's name in bold
    /// over its blurb — the same words the system tooltip
    /// carried through v0.71.x, in a bubble that arrives
    /// in 0.4 s and is big enough to read. It floats to
    /// the right of the 38 pt button (hence the offset:
    /// half the button, a gap, half the bubble), never
    /// takes the pointer, and is gone when the hover ends.
    private func hoverBubble(label: String, blurb: String) -> some View {
        let body = blurb.hasPrefix("\(label) — ")
            ? String(blurb.dropFirst(label.count + 3))
            : blurb
        return VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.callout)
                .fontWeight(.semibold)
            Text(body)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 230, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                .fill(GusTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                .stroke(GusTheme.hairline)
        )
        .shadow(radius: 6)
        .offset(x: 19 + 8 + 115)
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}
