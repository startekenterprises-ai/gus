import ShieldKit
import SwiftUI

/// The app's root: the launch gate in front, the tabs behind
/// it. Until the core reports a live identity session, the
/// only thing on screen is LoginView — no call, chat, or
/// activity behind it (the Mac app's gate discipline, v0.14.5).
/// One deliberate opening (chunk 2): an install that has signed
/// in before may open OFFLINE when the core is unreachable, so
/// an on-device call works in airplane mode; a never-signed-in
/// install still meets the gate.
struct RootView: View {
    @StateObject private var session = SessionModel()
    /// v0.100.16: the live call, observed here so the mini
    /// bar can float over the tabs (board included) while
    /// the full call cover is down. The session is shared
    /// (CallSession.shared) — minimizing dismisses the
    /// cover, never the call.
    @ObservedObject private var call = CallSession.shared
    @State private var showExpandedCall = false
    @AppStorage("gus.call.miniEdge") private var miniEdgeRaw =
        CallMiniEdge.top.rawValue
    @StateObject private var watchBuilder = WatchSnapshotBuilder()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showBrainSetup = false
    @State private var showVisionCrashNotice = false
    /// v0.36.0: start-in-a-voice-call — the cover flag and
    /// its once-per-process latch. RootView's @State is born
    /// with the process, so the latch IS the cold-launch
    /// boundary: it can fire at most once per app run, and
    /// only from the signed-in shell's first appearance
    /// below. Warm foregrounding re-runs neither (the shell
    /// stays in the hierarchy; scenePhase changes do not
    /// re-fire onAppear), so returning to the app never
    /// re-starts a call.
    @State private var showStartCall = false
    @State private var didStartInCall = false
    /// The first-launch wake-up (v0.80.0): its cover flag
    /// and once-per-process latch, the start-in-call pair's
    /// shape. The latch is per process (RootView's @State
    /// is born with it); the PERSISTENT once-per-install
    /// record is FirstLaunch's completion flag, which the
    /// call screen marks the moment the wake-up call goes
    /// live — so the moment happens exactly once per
    /// install, and dismissing the cover uncalled simply
    /// owes it again next launch, the brain sheet's own
    /// discipline.
    @State private var showFirstLaunch = false
    @State private var didFirstLaunch = false
    /// The Shield tab's DEFCON badge (v0.62.0): the level
    /// that used to ride in Chat's header as a pill now
    /// rides on the Shield tab itself — the same persisted
    /// Shield settings the hub's toggles write (the keys
    /// ARE ShieldSettings' keys), run through the one
    /// derivation, so the badge, the hub's banner, and the
    /// scanner can never hold different truths.
    /// Bottom tabs by stable id (v0.100.14, Glenn): Chat |
    /// Endeavor board (middle) | Shield (right). Personas
    /// leaves the bar — it lives behind the avatar tap in
    /// Chat / on the call screen and in Settings → Personas,
    /// so nothing is lost. Restore is by id, never index:
    /// reordering tabs can never land someone on the wrong
    /// screen. The legacy integer key migrates once:
    /// 0 Chat, 1 Shield, 2 Personas (gone → Chat), 3 Board.
    enum RootTab: String { case chat, board, shield }
    @AppStorage("gus.lastTabID") private var lastTabID = ""
    @AppStorage("gus.lastTab") private var legacyLastTab = -1
    @State private var selectedTab: RootTab = .chat
    /// v0.100.1: Board & intake tab toggle (default ON;
    /// Settings → General flips it off = full back-out).
    @AppStorage("gus.board.enabled") private var boardEnabled = true
    @AppStorage("gus.shield.enabled") private var shieldEnabled = true
    /// v0.100.30: Caretaker iPad mode — when on, the
    /// signed-in shell opens into the caretaker surface
    /// (full-screen cover); exiting in the mode or
    /// Settings → Caretaker flips this off and the tabs
    /// return. Never stranded.
    @AppStorage("gus.caretaker.enabled") private var caretakerEnabled = false
    @State private var showCaretaker = false
    /// v0.100.53: Personal Trainer locked mode, same
    /// cover discipline as Caretaker.
    @AppStorage("gus.trainer.enabled") private var trainerEnabled = false
    @State private var showTrainer = false
    /// v0.100.53: Recovery Companion locked mode,
    /// same cover discipline as Caretaker/Trainer.
    @AppStorage("gus.recovery.enabled") private var recoveryEnabled = false
    @State private var showRecovery = false
    @AppStorage("gus.shield.posture") private var shieldPostureRaw = ShieldPosture.standard.rawValue

    private var shieldStatus: ShieldProtectionStatus {
        ShieldProtectionStatus.current(
            enabled: shieldEnabled,
            posture: ShieldPosture(rawValue: shieldPostureRaw) ?? .standard)
    }

    var body: some View {
        Group {
            switch session.state {
            case .checking:
                ProgressView("One moment…")
            case .needsConnection, .needsLogin:
                LoginView(model: session)
            case .signedIn, .signedInOffline:
                // Chat is home (v0.29.0, Glenn — Muse's shape):
                // there is no Call tab anymore; the call is a
                // full-screen cover presented from Chat's
                // header phone button, and ending it returns
                // here. v0.30.0: five tabs, Muse's count —
                // the Shield log and the persona picker move
                // out of Settings' depths to the top level.
                // v0.35.0: Settings LEAVES the tab bar — it
                // lives behind Chat's top-left hamburger now
                // (with New Chat and About), so four tabs
                // remain: Chat, Activity, Shield, Personas.
                // The Shield tab is the Shield HUB: the
                // protection controls on top, the log below
                // (ShieldHubView hosts the same ShieldLogView
                // Settings links to). The Settings doors to
                // the log and the picker stay where they were.
                // v0.50.0 (Glenn, 2026-11-28): THREE tabs —
                // Chat, Shield, Personas. Shield takes the
                // CENTER slot (the heart of the app, in the
                // slot Muse gives its lightbulb), and
                // Activity leaves the bar: the core's job
                // feed folds into the Shield hub, under the
                // protection controls, beside the log.
                //
                // Tab-bar visibility (v0.32.0): nothing in
                // this app ever asks to hide the bar — no
                // toolbar placement, no appearance hack —
                // yet on 0.30.0+ it sometimes vanished and
                // only a fresh presentation cycle (Glenn's
                // photo-picker open-and-cancel) brought it
                // back. The bar is the floating iOS 26-style
                // bar, which the system minimizes
                // contextually; after the call's
                // full-screen cover (or a stack of sheets)
                // dismisses, that minimized state can stick
                // instead of restoring, and a new
                // presentation forces the toolbar
                // reconciliation that unsticks it — which is
                // exactly why the picker trick worked. The
                // fix pins both ends: the TabView refuses
                // contextual minimizing outright (iOS 26+;
                // older systems have no minimize behavior
                // to refuse), and every tab root asserts the
                // bar visible, so whichever tab the operator
                // returns to re-asserts it the moment a
                // presentation leaves it hidden. The
                // assertions live here, on the three roots —
                // the only places they're set, on purpose.
                TabView(selection: $selectedTab) {
                    ChatView(session: session)
                        .toolbar(.visible, for: .tabBar)
                        .tabItem { Label("Chat", systemImage: "message") }
                        .tag(RootTab.chat)
                    // v0.100.14: Endeavor board takes the
                    // MIDDLE slot; toggle-gated as before.
                    // Disconnected shows a connect state
                    // and no data.
                    if boardEnabled {
                        BoardView()
                            .toolbar(.visible, for: .tabBar)
                            .tabItem { Label("Endeavor board", systemImage: "list.bullet.rectangle") }
                            .tag(RootTab.board)
                    }
                    NavigationStack {
                        ShieldHubView()
                    }
                    .toolbar(.visible, for: .tabBar)
                    // The DEFCON badge (v0.62.0): "D4" at
                    // Standard — the level in two characters
                    // on the tab, the full status inside.
                    .badge("D\(shieldStatus.level)")
                    .tabItem { Label("Shield", systemImage: "shield") }
                    .tag(RootTab.shield)
                }
                .tabBarNeverMinimizes()
                // v0.100.16: mini call bar over the tabs
                // while a call is live and no call cover
                // of this root's is up. Overlay alignment
                // only — the bar takes its own hits and
                // the board underneath keeps the rest.
                // (Chat's own call cover is modal above
                // this; minimizing it lands here.)
                .overlay(
                    alignment: (CallMiniEdge(rawValue: miniEdgeRaw)
                                ?? .top).alignment
                ) {
                    if (call.phase == .live
                        || call.phase == .connecting)
                        && !showExpandedCall
                        && !showStartCall && !showFirstLaunch {
                        CallMiniBar {
                            showExpandedCall = true
                        }
                    }
                }
                .fullScreenCover(isPresented: $showExpandedCall) {
                    // Expand: the same session, no restart
                    // (autoStart off; startCall would no-op
                    // on a live call regardless).
                    CallView(autoStart: false)
                }
                .onAppear {
                    // Restore by stable id; migrate the
                    // legacy index once (2 was Personas,
                    // now gone → Chat; board off → Chat).
                    var restored = RootTab(rawValue: lastTabID)
                    if restored == nil {
                        switch legacyLastTab {
                        case 1: restored = .shield
                        case 3: restored = .board
                        default: restored = .chat
                        }
                    }
                    if restored == .board && !boardEnabled { restored = .chat }
                    selectedTab = restored ?? .chat
                    lastTabID = selectedTab.rawValue
                }
                .onChange(of: selectedTab) { _, t in lastTabID = t.rawValue }
                .onReceive(NotificationCenter.default.publisher(
                    for: .gusShowBoardTab)) { _ in
                    if boardEnabled { selectedTab = .board }
                }
                .onChange(of: boardEnabled) { _, enabled in
                    if !enabled && selectedTab == .board { selectedTab = .chat }
                }
                // Kokoro prepares itself (Glenn, 2026-11-20 —
                // no "Prepare voice" tap): warm-up starts the
                // moment the signed-in shell opens, on the
                // offline gate too, so the voice is ready
                // before the first call. warmUp() is idempotent.
                .onAppear {
                    // Vision crash safe-mode (v0.100.13):
                    // a leftover look marker means the
                    // last look took the app down. Say so,
                    // turn Vision auto-start off so calls
                    // don't crash-loop, clear the marker.
                    if LlamaVisionEngine.leftoverCrashMarker() != nil {
                        LlamaVisionEngine.clearCrashMarker()
                        VisionSettings.autoStartOnCall = false
                        VisionTrail.note("crash-marker-found")
                        showVisionCrashNotice = true
                    }
                    KokoroRuntime.shared.warmUp()
                    // Start in a voice call (v0.36.0): with
                    // the preference on, a COLD launch opens
                    // straight into the call screen, call
                    // started — GUS greets first (on-device)
                    // or starts listening (Core). This is the
                    // only place the preference is read, and
                    // the latch makes it once per process:
                    // the shell's onAppear fires when the
                    // signed-in shell is first presented and
                    // not on warm foregrounding, so coming
                    // back to the app never re-triggers it.
                    // No double-start is possible: no call
                    // screen exists before this cover, and
                    // CallView's own autoStart latch plus
                    // CallSession.startCall's phase guard
                    // stand behind it. Permissions and a
                    // missing brain are the call screen's
                    // own business — its existing permission
                    // flow and "brain isn't ready" state run
                    // there, in context, so the launch never
                    // dead-ends. The call wins over the
                    // first-launch brain sheet below when
                    // both would fire: the call screen names
                    // a missing brain itself, and two
                    // presentations must never race.
                    if caretakerEnabled {
                        showBrainSetup = false
                    } else if FirstLaunch.isPending && !didFirstLaunch {
                        // First launch (v0.80.0): the
                        // wake-up wins over both doors below
                        // on its one launch — the defaults
                        // settle and the vision pair's
                        // silent download starts HERE, at
                        // shell open, so it lands while the
                        // person reads the pre-prompt — and
                        // the cover below presents the call
                        // screen in its first-launch shape.
                        // No picker, no sheet, no setup
                        // wizard: the bootstrap is silent
                        // and the moment is the interface.
                        didFirstLaunch = true
                        FirstLaunch.bootstrap()
                        showFirstLaunch = true
                        showBrainSetup = false
                    } else if StartInCall.enabled && !didStartInCall {
                        didStartInCall = true
                        showStartCall = true
                        showBrainSetup = false
                    } else if !ActiveBrain.anyPresent {
                        // First-launch brain setup (v0.21.0):
                        // a phone with NO brain on it gets
                        // the friendly download prompt the
                        // moment the shell opens — nobody
                        // should have to hunt Settings for
                        // it (Glenn, 2026-11-27). A phone
                        // with any brain never sees it.
                        showBrainSetup = true
                    }
                }
                .alert("Vision was interrupted", isPresented: $showVisionCrashNotice) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("GUS closed during a Vision look last time, likely out of memory. Vision auto-start is off now so calls stay stable — you can turn it back on in Settings, and looks now check free memory before starting.")
                }
                .sheet(isPresented: $showBrainSetup) {
                    BrainSetupSheet()
                }
                // The start-in-call cover (v0.36.0): the
                // same call screen Chat's phone button
                // presents, with the same one-tap autoStart.
                .fullScreenCover(isPresented: $showStartCall) {
                    CallView(autoStart: true)
                }
                // The first-launch cover (v0.80.0): the
                // same call screen again, in its wake-up
                // shape — the flow runs there (pre-prompt,
                // permissions, the look), and ending or
                // dismissing it returns here like any call.
                .fullScreenCover(isPresented: $showFirstLaunch) {
                    CallView(autoStart: false, firstLaunch: true)
                }
                .fullScreenCover(isPresented: $showCaretaker) {
                    CaretakerView()
                }
                .fullScreenCover(isPresented: $showTrainer) {
                    TrainerView()
                }
                .fullScreenCover(isPresented: $showRecovery) {
                    RecoveryView()
                }
                .onAppear {
                    if caretakerEnabled { showCaretaker = true }
                    else if trainerEnabled { showTrainer = true }
                    else if recoveryEnabled { showRecovery = true }
                }
                .onChange(of: caretakerEnabled) { _, on in
                    showCaretaker = on
                }
                .onChange(of: trainerEnabled) { _, on in
                    showTrainer = on
                }
                .onChange(of: recoveryEnabled) { _, on in
                    showRecovery = on
                }
            }
        }
        .task {
            if session.state == .checking {
                await session.refresh()
            }
            // Watch view v1 (v0.25.0): keep the wrist's
            // snapshot fresh from the moment the app opens —
            // the builder folds the Shield highlights cache
            // incrementally and republishes on state changes,
            // foregrounding, and a slow timer.
            watchBuilder.start { session.state }
        }
        .onChange(of: session.state) { _, _ in
            watchBuilder.refreshNow()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                watchBuilder.refreshNow()
            }
        }
    }
}

/// The TabView half of the v0.32.0 tab-bar fix (see the
/// TabView comment in RootView): the floating bar's
/// contextual minimize behavior is iOS 26's, and the app
/// deploys to iOS 17, so the refusal is availability-
/// wrapped — on older systems there is no minimize
/// behavior and the modifier is a pass-through. `.never`
/// is the whole point: the bar is this app's way home,
/// and it does not get to wander off on scroll or after a
/// presentation dismisses.
private struct TabBarNeverMinimizes: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.never)
        } else {
            content
        }
    }
}

extension View {
    fileprivate func tabBarNeverMinimizes() -> some View {
        modifier(TabBarNeverMinimizes())
    }
}
