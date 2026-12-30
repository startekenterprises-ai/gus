import Combine
import Foundation
import MediaPlayer

/// Builds the Watch snapshot (v0.25.0) and keeps it fresh
/// while the app is alive: on launch, on every sign-in state
/// change, on every return to the foreground, and on a slow
/// timer — the wrist should never show a picture the phone
/// itself has moved past without the timestamp saying so.
///
/// Every refresh is cheap where it counts: the Shield side
/// folds only the receipts past the highlights cache's
/// watermark (never a log re-read), and the core side is the
/// status probe — the same /api/status the Activity tab
/// already uses — plus, when signed in, the approvals and
/// jobs reads that fill the wrist's approvals section
/// (v0.27.0). Nothing here touches the voice path.
@MainActor
final class WatchSnapshotBuilder: ObservableObject {
    private let cache = ShieldHighlightsCache()
    private var stateProvider: () -> SessionModel.State = { .checking }
    private var timer: Timer?
    private var started = false
    /// First build after launch forces the avatar and
    /// board-image transfers (v0.92.16): the revision
    /// gate alone meant a reinstalled Watch app never
    /// got the portrait back — the phone believed it
    /// had already sent it. One small file per launch
    /// is cheap insurance against a stock-face wrist.
    private var forcedSyncDone = false
    private var cancellables: Set<AnyCancellable> = []

    /// Begin keeping the snapshot fresh. RootView calls this
    /// once, with a provider for the session model's current
    /// state (the builder never owns the session — the launch
    /// gate does).
    func start(stateProvider: @escaping () -> SessionModel.State) {
        guard !started else { return }
        started = true
        self.stateProvider = stateProvider
        WatchBridge.shared.activate()
        // Watch approvals (v0.27.0): the bridge hands wrist
        // resolutions here, where the session state and the
        // client live. The resolution itself is the core's —
        // this closure only gates on the operator being
        // signed in on THIS phone and carries the core's
        // answer back verbatim; then the snapshot rebuilds,
        // so the wrist's list reflects what actually happened.
        // Wrist communicator (v0.92.2): utterances route
        // to the handler, which owns the Shield gate and
        // the persona brain route; it reads the same
        // session state this builder was handed.
        WatchCommunicatorHandler.shared.stateProvider = stateProvider
        // One persona/brain truth (v0.100.32): a pick
        // on either device republishes at once; the
        // wrist pick lands on the phone's own shelf.
        PersonaSelection.shared.$prompt
            .dropFirst()
            .sink { [weak self] _ in self?.refreshNow() }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(
            forName: .gusBrainModeChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshNow() }
        // Cloud identity follows the phone (v0.100.40
        // prep): sign-in/out republishes role/tenant.
        CloudIdentityStore.shared.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refreshNow() }
            }
            .store(in: &cancellables)
        WatchBridge.shared.personaPickHandler = { [weak self] personaID in
            if let starter = LocalBrain.starter(id: personaID) {
                LocalBrain.customPrompt = starter.effectivePrompt
                if let voice = KokoroVoice.all.first(
                    where: { $0.id == starter.assignedVoiceID }) {
                    KokoroVoice.selected = voice
                }
            }
            self?.refreshNow()
        }
        WatchBridge.shared.brainModeHandler = { [weak self] mode in
            if let mode = CallMode(rawValue: mode) {
                CallMode.preferred = mode
            }
            self?.refreshNow()
        }
        WatchBridge.shared.utteranceHandler = { text, personaID, exchangeID in
            await WatchCommunicatorHandler.shared.answer(
                text: text, personaID: personaID, exchangeID: exchangeID)
        }
        WatchBridge.shared.utteranceAudioHandler = { url, personaID, exchangeID in
            await WatchCommunicatorHandler.shared.answerAudio(
                fileURL: url, personaID: personaID, exchangeID: exchangeID)
        }
        WatchBridge.shared.approvalResolver = { [weak self] id, approve in
            guard let self else {
                return (ok: false, detail: "GUS isn't ready on this iPhone — nothing was resolved.")
            }
            guard case .signedIn = self.stateProvider() else {
                return (ok: false, detail: "Open GUS on your iPhone and sign in to resolve approvals.")
            }
            do {
                let result = try await GUSClient.shared.resolveApproval(id: id, approve: approve)
                self.refreshNow()
                return (ok: result.ok, detail: result.detail)
            } catch {
                return (ok: false, detail: "Couldn't reach the core — nothing was resolved. (\(error.localizedDescription))")
            }
        }
        // Song mode freshness (v0.92.16): rebuild the
        // moment Apple Music changes track or state,
        // not up to a minute later.
        let player = MPMusicPlayerController.systemMusicPlayer
        player.beginGeneratingPlaybackNotifications()
        // Real MediaPlayer names (v0.92.18 archive fix):
        // these are Notification.Name constants, not
        // members of MPMusicPlayerController.
        for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                     Notification.Name.MPMusicPlayerControllerPlaybackStateDidChange] {
            NotificationCenter.default.addObserver(
                forName: name, object: player, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshNow() }
            }
        }
        refreshNow()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.refreshNow() }
        }
    }

    /// The Apple Music track playing now, or nil —
    /// off, ungranted, paused, or another app's music
    /// all read the same honest nil.
    /// Now Playing (v0.92.16): the system music player
    /// IS the right API for Apple Music (the
    /// MPNowPlayingInfoCenter only ever describes our
    /// own app). The field failure was staleness and
    /// silence about the reason: the snapshot rebuilt
    /// once a minute and every nil read as "nothing
    /// playing" — including the toggle being off or
    /// access denied. Now the state rides the snapshot
    /// in plain words, playback notifications rebuild
    /// at once, and a paused-but-loaded track still
    /// names itself.
    private static func nowPlaying() -> (title: String?, artist: String?, state: String) {
        guard UserDefaults.standard.bool(forKey: "gus.watch.nowPlayingEnabled") else {
            return (nil, nil, "off")
        }
        guard MPMediaLibrary.authorizationStatus() == .authorized else {
            return (nil, nil, "denied")
        }
        let player = MPMusicPlayerController.systemMusicPlayer
        guard let item = player.nowPlayingItem,
              let title = item.title, !title.isEmpty,
              player.playbackState == .playing || player.playbackState == .paused
        else { return (nil, nil, "nothing") }
        return (title, item.artist, "playing")
    }

    func refreshNow() {
        Task { await build() }
    }

    private func build() async {
        cache.foldNewReceipts()

        let state = stateProvider()
        var coreReachable = false
        var killed = false
        if GUSSettings.isConfigured,
           let status = try? await GUSClient.shared.status() {
            coreReachable = true
            killed = status.killed
        }

        // Brain mode truth (v0.100.32): the wrist said
        // "Core connected" while the phone ran
        // On-device. Mode leads; core reachability is
        // only the line in Core mode.
        let brainMode = CallMode.preferred
        var connectionLine: String
        var statusLine: String
        switch state {
        case .checking:
            connectionLine = "Checking…"
            statusLine = "One moment…"
        case .needsConnection:
            connectionLine = "No core connected"
            statusLine = "Open GUS on your iPhone to set up"
        case .needsLogin:
            connectionLine = coreReachable ? "Core connected" : "Core unreachable"
            statusLine = "Open GUS on your iPhone to sign in"
        case .signedIn:
            connectionLine = coreReachable ? "Core connected" : "Core not answering"
            statusLine = killed ? "Stopped — the kill switch is on" : "Ready"
        case .signedInOffline:
            connectionLine = "Core unreachable — on-device only"
            statusLine = "Ready — on-device"
        }

        if brainMode == .onDevice {
            connectionLine = "On-device"
            if case .signedIn = state { statusLine = "Ready — on-device" }
            if case .signedInOffline = state { statusLine = "Ready — on-device" }
        } else if case .signedIn = state {
            connectionLine = coreReachable ? "Core connected" : "Core not answering"
        }
        // Parked approvals ride the snapshot (v0.27.0) when
        // the operator is signed in and the core answered
        // this pass: the panel's own approvals list, with
        // the job's kind joined in from the jobs list when
        // it can be named (the same two reads the Activity
        // tab makes). Any other state — signed out, core
        // unreachable — publishes an empty list under a
        // connection line that already says why, so the
        // wrist never shows a stale queue as a live one:
        // approvals expire, and yesterday's list presented
        // as today's would invite resolving ghosts. (A tap
        // on a genuinely stale entry is still safe — the
        // core re-validates at resolution — but the list
        // itself only ever claims what this pass just read.)
        var pendingApprovals: [WatchApproval] = []
        var pendingApprovalTotal = 0
        if case .signedIn = state, coreReachable,
           let pending = try? await GUSClient.shared.approvals() {
            pendingApprovalTotal = pending.count
            let kinds = Dictionary(
                ((try? await GUSClient.shared.jobs()) ?? []).map { ($0.id, $0.kind) },
                uniquingKeysWith: { first, _ in first })
            pendingApprovals = pending.prefix(WatchSnapshot.approvalLimit).map { approval in
                WatchApproval(
                    id: approval.id,
                    jobLabel: kinds[approval.jobId] ?? "A job",
                    summary: approval.summary,
                    reason: approval.reason,
                    createdAt: Date(timeIntervalSince1970: approval.createdAt / 1000),
                    expiresAt: Date(timeIntervalSince1970: approval.expiresAt / 1000))
            }
        }

        // Endeavor board glance (v0.100.4): the phone
        // fetches with its Keychain Portal token and
        // the wrist renders titles/counts only — no
        // token, no web portal on the Watch. Toggle
        // off or no token publishes that state plainly;
        // a failed fetch publishes "error", never a
        // stale list dressed as live.
        var endeavorState = "off"
        var endeavorBlockers: [WatchBoardItem] = []
        var endeavorBlockerTotal = 0
        var endeavorWaiting: [WatchBoardItem] = []
        var endeavorWaitingTotal = 0
        let boardOn = UserDefaults.standard.object(
            forKey: "gus.board.enabled") as? Bool ?? true
        if boardOn {
            if !BoardSettings.isConnected {
                endeavorState = "notConnected"
            } else if let rows = try? await BoardClient().activeRows() {
                endeavorState = "ok"
                let blockers = rows.filter {
                    $0.isBlockerish || ($0.priority ?? 9) <= 1
                }.sorted {
                    ($0.due_date ?? "9999", $0.priority ?? 9)
                        < ($1.due_date ?? "9999", $1.priority ?? 9)
                }
                let waiting = rows.filter {
                    $0.todo_owner != nil && $0.isBlockerish
                }
                endeavorBlockerTotal = blockers.count
                endeavorWaitingTotal = waiting.count
                endeavorBlockers = blockers.prefix(WatchSnapshot.boardLimit).map {
                    WatchBoardItem(id: $0.id, title: $0.title, dueDate: $0.due_date)
                }
                endeavorWaiting = waiting.prefix(WatchSnapshot.boardLimit).map {
                    WatchBoardItem(id: $0.id, title: $0.title, dueDate: $0.due_date)
                }
            } else {
                endeavorState = "error"
            }
        }

        let snapshot = WatchSnapshot(
            generatedAt: Date(),
            connectionLine: connectionLine,
            coreReachable: coreReachable,
            statusLine: statusLine,
            brainName: ActiveBrain.displayName(ActiveBrain.runningNowEntry()),
            brainMode: brainMode.rawValue,
            caughtTotal: cache.caughtTotal,
            highlights: Array(cache.highlights.prefix(WatchSnapshot.highlightLimit)),
            pendingApprovals: pendingApprovals,
            pendingApprovalTotal: pendingApprovalTotal,
            // The communicator shelf (v0.92.2): the
            // operator's arranged personas, identity and
            // face only, plus the phone's current pick and
            // the display board words from Settings.
            personas: PersonaShelf.shared.visibleShelf.map {
                WatchPersona(id: $0.id, name: $0.name, faceImageName: $0.face.imageName)
            },
            activePersonaID: LocalBrain.activeStarter?.id,
            boardName: UserDefaults.standard.string(forKey: "gus.watch.boardName") ?? "",
            boardMessage: UserDefaults.standard.string(forKey: "gus.watch.boardMessage") ?? "",
            // Now Playing (v0.92.13): Apple Music track
            // as text for the board's Song mode, only
            // when the operator turned it on and granted
            // Music access. iOS exposes the system music
            // player (Apple Music) and nothing else —
            // other apps' playback stays theirs.
            nowPlayingTitle: Self.nowPlaying().title,
            nowPlayingArtist: Self.nowPlaying().artist,
            nowPlayingState: Self.nowPlaying().state,
            boardFontFamily: UserDefaults.standard.string(
                forKey: "gus.watch.boardFontFamily") ?? "default",
            boardFontSize: UserDefaults.standard.object(
                forKey: "gus.watch.boardFontSize") as? Double ?? 36,
            boardFontWeight: UserDefaults.standard.string(
                forKey: "gus.watch.boardFontWeight") ?? "bold",
            endeavorBoardState: endeavorState,
            endeavorBlockers: endeavorBlockers,
            endeavorBlockerTotal: endeavorBlockerTotal,
            endeavorWaiting: endeavorWaiting,
            endeavorWaitingTotal: endeavorWaitingTotal,
            // Role/tenant words only — never a credential.
            cloudRole: CloudIdentityStore.shared.identity?.role,
            cloudTenantId: CloudIdentityStore.shared.identity?.tenantId)
        WatchBridge.shared.publish(snapshot)
        // Imported-avatar portrait for the wrist
        // (v0.92.3): captured from the stage on this
        // phone, synced when its revision moves.
        // Display-board image (v0.92.12): picked in
        // Settings → Watch face, synced when its
        // revision moves (removal included).
        WatchBridge.shared.syncBoardImage(
            revision: UserDefaults.standard.integer(
                forKey: "gus.watch.boardImageRevision"),
            jpeg: UserDefaults.standard.data(
                forKey: "gus.watch.boardImageJPEG"),
            force: !forcedSyncDone)
        if CustomAvatarStore.shared.isActive,
           let portrait = CustomAvatarStore.shared.watchPortraitJPEG() {
            WatchBridge.shared.syncCustomAvatarPortrait(
                revision: CustomAvatarStore.shared.revision, jpeg: portrait,
                force: !forcedSyncDone)
        }
        forcedSyncDone = true
    }
}
