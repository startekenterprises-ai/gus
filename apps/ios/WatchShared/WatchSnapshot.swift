import Foundation

// The Watch snapshot (v0.25.0): everything the wrist view
// shows, computed on the iPhone and carried to the Watch by
// WatchConnectivity's application context. This file is the
// ONE source file both targets compile (the WatchShared
// synchronized group) — Foundation only, no app logic: the
// phone fills the snapshot in, the Watch renders it verbatim.
//
// Freshness is part of the model, not a UI afterthought:
// `generatedAt` is when the PHONE last built the snapshot,
// and the Watch shows that age on its face. A snapshot is a
// statement about the past, never a claim about right now.

/// The WatchConnectivity application-context key the snapshot
/// data rides under.
enum WatchLink {
    static let contextKey = "gusWatchSnapshot"

    /// The Watch → phone message key for an approval
    /// resolution (v0.27.0): the message's value is a
    /// dictionary with "id" (the core's approval id) and
    /// "approve" (Bool). The phone answers through the
    /// message's reply handler with "ok" (Bool) and "detail"
    /// (the core's own words) — the Watch displays exactly
    /// that answer and nothing it invented.
    static let resolutionKey = "gusWatchApprovalResolution"

    /// The app group the Watch app shares with its
    /// complication extension (v0.92.1): the Watch app
    /// mirrors each snapshot's data into the group
    /// defaults under `snapshotDefaultsKey`, and the
    /// "GUS status" complication reads it back. The same
    /// group identifier the iPhone app and its Broadcast
    /// extension use — on the wrist it is the Watch app's
    /// and its extension's shared ground.
    static let appGroup = "group.com.startekenterprises.gus"

    /// The defaults key the mirrored snapshot data rides
    /// under, in both the Watch app's own defaults and
    /// the shared app group.
    static let snapshotDefaultsKey = "gus.watch.lastSnapshot"
    /// Watch -> phone persona pick (v0.100.32): one
    /// persona truth both ways.
    static let personaPickKey = "gusWatchPersonaPick"
    /// Watch -> phone brain mode (v0.100.32):
    /// "onDevice" or "core", phone confirms by snapshot.
    static let brainModeKey = "gusWatchBrainMode"
}

/// One parked approval, in plain words for a wrist (v0.27.0):
/// the same record the panel's approvals list shows — what
/// job it belongs to, what it wants to do, why it needs the
/// operator, and its two clocks (parked since, expires at) —
/// carried in the snapshot so the operator can decide from
/// the Watch. The id is the core's approval id, verbatim:
/// resolution re-validates it at the core, so a stale
/// snapshot's id resolves nothing it shouldn't.
struct WatchApproval: Codable, Identifiable, Sendable {
    let id: String
    /// What job: the job's kind when the phone could name
    /// it from the jobs list, else a plain fallback.
    let jobLabel: String
    /// What it wants to do (the panel's summary).
    let summary: String
    /// Why it needs approval (the classifier's reason).
    let reason: String
    let createdAt: Date
    let expiresAt: Date
}

/// One caught Shield item, in plain words for a wrist: what
/// happened ("Blocked a risky request") and where ("In
/// something you said"). Derived from a ShieldReceipt on the
/// phone by the highlights cache; the content itself never
/// leaves the receipt log (receipts store hashes, not text).
struct WatchHighlight: Codable, Identifiable, Sendable {
    /// The receipt's per-device sequence number — stable id.
    let seq: Int
    let date: Date
    let title: String
    let detail: String

    var id: Int { seq }
}

/// One Endeavor board row, wrist-sized (v0.100.4):
/// title and due date only — read-only basics. The
/// Portal token never leaves the iPhone; the phone
/// fetches with it and the wrist renders this.
struct WatchBoardItem: Codable, Identifiable, Sendable {
    let id: Int
    let title: String
    let dueDate: String?
}

struct WatchSnapshot: Codable, Sendable {
    /// When the phone built this snapshot.
    let generatedAt: Date
    /// Plain words: "Core connected", "Core unreachable",
    /// "On-device only", "No core connected".
    let connectionLine: String
    /// The phone's last word on whether the core answered.
    let coreReachable: Bool
    /// The headline: "Ready", "Ready — on-device",
    /// "Stopped — the kill switch is on", or the setup ask.
    let statusLine: String
    /// The active on-device brain's plain name, when one is
    /// downloaded (the About row's name, v0.22.0).
    let brainName: String?
    /// Phone brain mode truth (v0.100.32): "onDevice"
    /// or "core". Nil in older snapshots.
    let brainMode: String?
    /// Every caught item the phone's receipt log holds —
    /// the highlights below are only the newest few.
    let caughtTotal: Int
    /// The newest caught items, newest first, capped for a
    /// wrist. The full log stays on the phone.
    let highlights: [WatchHighlight]
    /// Parked approvals the operator can resolve from the
    /// wrist (v0.27.0), oldest first — the order the panel
    /// lists them, and the order they expire in. Capped like
    /// the highlights; the total says how many there really
    /// are, so a long queue is never hidden by the cap.
    let pendingApprovals: [WatchApproval]
    /// Every parked approval the core holds, capped or not.
    let pendingApprovalTotal: Int
    /// The persona shelf for the wrist communicator
    /// (v0.92.2), in the operator's arranged order —
    /// identity and face only; the brains stay on the
    /// phone. Empty in snapshots from before v0.92.2,
    /// and the wrist falls back to Gus alone.
    let personas: [WatchPersona]
    /// The persona picked on the phone right now — where
    /// the wrist shelf starts when it has no pick of its
    /// own saved.
    let activePersonaID: String?
    /// The display board's name tag and message as set on
    /// the iPhone (Settings → Watch face). Empty means
    /// "not set on the phone" — the wrist's own dictated
    /// board stands.
    let boardName: String
    let boardMessage: String
    /// Now Playing for the display board (v0.92.13):
    /// the Apple Music track on the iPhone, title and
    /// artist as text only — never artwork. Nil when
    /// nothing is playing, when the operator has not
    /// turned it on (Settings → Watch face), or when
    /// iOS will not share it: the system music player
    /// is Apple Music only, and other apps' playback
    /// is not exposed to GUS at all.
    let nowPlayingTitle: String?
    let nowPlayingArtist: String?
    /// Why Song mode has no title (v0.92.16): "off",
    /// "denied", "nothing", or "playing" — the board
    /// says the true one instead of always claiming
    /// nothing is playing.
    let nowPlayingState: String?
    /// Board type (v0.92.20, Glenn): family
    /// ("default"/"rounded"/"serif"/"monospaced"),
    /// size in points, weight
    /// ("regular"/"semibold"/"bold"/"heavy") —
    /// picked on the iPhone, worn on the wrist.
    /// Nil in older snapshots; the board defaults.
    let boardFontFamily: String?
    let boardFontSize: Double?
    let boardFontWeight: String?
    /// Endeavor board glance (v0.100.4, Glenn: Watch
    /// should see board basics): top blockers/decisions
    /// and waiting-on-you rows, computed on the iPhone
    /// from the Portal with the phone's token — no
    /// token, no web portal on the wrist. State is
    /// "ok", "notConnected" (no token on phone),
    /// "off" (Board toggle off), or "error" (fetch
    /// failed this pass). Nil in older snapshots.
    let endeavorBoardState: String?
    let endeavorBlockers: [WatchBoardItem]
    let endeavorBlockerTotal: Int
    let endeavorWaiting: [WatchBoardItem]
    let endeavorWaitingTotal: Int
    /// Cloud identity summary (v0.100.40 prep): role and
    /// tenant words only, following the iPhone's Google
    /// sign-in. No JWT, no device credential, no email
    /// ever rides to the wrist. Nil when signed out or in
    /// older snapshots.
    let cloudRole: String?
    let cloudTenantId: String?

    /// How many highlights ride a snapshot — a wrist shows
    /// a handful, not a history.
    static let highlightLimit = 5

    /// How many approvals ride a snapshot. Approvals are
    /// decisions, not a feed: five is a lot to make from a
    /// wrist, and the rest wait on the phone, counted above.
    static let approvalLimit = 5

    /// How many board rows of each kind ride a snapshot.
    static let boardLimit = 5
}

extension WatchSnapshot {
    /// Decoding that tolerates snapshots written before
    /// v0.27.0 (the Watch persists its last snapshot across
    /// app updates): a missing approvals field decodes as
    /// "none known", never as a failed snapshot that would
    /// blank the wrist's last picture. Encoding stays the
    /// synthesized one — the wire keys are the property
    /// names either way.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try c.decode(Date.self, forKey: .generatedAt)
        connectionLine = try c.decode(String.self, forKey: .connectionLine)
        coreReachable = try c.decode(Bool.self, forKey: .coreReachable)
        statusLine = try c.decode(String.self, forKey: .statusLine)
        brainName = try c.decodeIfPresent(String.self, forKey: .brainName)
        brainMode = try c.decodeIfPresent(String.self, forKey: .brainMode)
        caughtTotal = try c.decode(Int.self, forKey: .caughtTotal)
        highlights = try c.decode([WatchHighlight].self, forKey: .highlights)
        pendingApprovals = try c.decodeIfPresent([WatchApproval].self, forKey: .pendingApprovals) ?? []
        pendingApprovalTotal = try c.decodeIfPresent(Int.self, forKey: .pendingApprovalTotal) ?? pendingApprovals.count
        // v0.92.2 communicator fields, same tolerance: an
        // older phone's snapshot decodes with no shelf and
        // no board, and the wrist carries on with Gus.
        personas = try c.decodeIfPresent([WatchPersona].self, forKey: .personas) ?? []
        activePersonaID = try c.decodeIfPresent(String.self, forKey: .activePersonaID)
        boardName = try c.decodeIfPresent(String.self, forKey: .boardName) ?? ""
        boardMessage = try c.decodeIfPresent(String.self, forKey: .boardMessage) ?? ""
        nowPlayingTitle = try c.decodeIfPresent(String.self, forKey: .nowPlayingTitle)
        nowPlayingArtist = try c.decodeIfPresent(String.self, forKey: .nowPlayingArtist)
        nowPlayingState = try c.decodeIfPresent(String.self, forKey: .nowPlayingState)
        boardFontFamily = try c.decodeIfPresent(String.self, forKey: .boardFontFamily)
        boardFontSize = try c.decodeIfPresent(Double.self, forKey: .boardFontSize)
        boardFontWeight = try c.decodeIfPresent(String.self, forKey: .boardFontWeight)
        endeavorBoardState = try c.decodeIfPresent(String.self, forKey: .endeavorBoardState)
        endeavorBlockers = try c.decodeIfPresent([WatchBoardItem].self, forKey: .endeavorBlockers) ?? []
        endeavorBlockerTotal = try c.decodeIfPresent(Int.self, forKey: .endeavorBlockerTotal) ?? endeavorBlockers.count
        endeavorWaiting = try c.decodeIfPresent([WatchBoardItem].self, forKey: .endeavorWaiting) ?? []
        endeavorWaitingTotal = try c.decodeIfPresent(Int.self, forKey: .endeavorWaitingTotal) ?? endeavorWaiting.count
        cloudRole = try c.decodeIfPresent(String.self, forKey: .cloudRole)
        cloudTenantId = try c.decodeIfPresent(String.self, forKey: .cloudTenantId)
    }
}
