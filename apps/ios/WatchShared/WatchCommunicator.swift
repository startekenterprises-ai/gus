import Foundation

// The wrist communicator (v0.92.2): talk to a persona from
// the Watch, Muse-pattern — full-screen avatar, call /
// chat / mic — kicked up a notch with the whole persona
// shelf on the crown and a display board Muse doesn't
// have. The Watch still holds no credentials and talks to
// no core and no cloud: an utterance rides WatchConnectivity
// to the iPhone, the phone runs it through the same Shield
// gate and persona brain route as a typed chat message
// (receipts and all), and the reply rides back to be shown
// and spoken on the wrist. This file is shared vocabulary
// only — Foundation, no app logic — compiled into the
// iPhone, the Watch, and the complication extension alike.

extension WatchLink {
    /// The Watch → phone message key for a communicator
    /// utterance (v0.92.2): the value is a dictionary with
    /// "text" (what the operator said) and "personaID"
    /// (who they said it to — the shelf pick on the wrist,
    /// which need not be the phone's current pick). The
    /// phone answers through the reply handler with "ok"
    /// (Bool), "reply" (the persona's words, post-Shield),
    /// "personaName", and "detail" (plain words when it
    /// could not answer). A live message, like approvals:
    /// a conversation is now or it is honestly not.
    static let utteranceKey = "gusWatchUtterance"

    /// App-group defaults keys (v0.92.2): the communicator's
    /// own kept state on the wrist — recent turns, the
    /// display board, and the shelf pick — in the group the
    /// Watch app shares with its complications, so the
    /// state survives relaunch and stays on the wrist.
    static let turnsDefaultsKey = "gus.watch.turns"
    static let displayBoardDefaultsKey = "gus.watch.displayBoard"
    static let personaPickDefaultsKey = "gus.watch.personaPick"
    /// Display-board keep-showing toggle (v0.92.12),
    /// kept on the wrist, default off.
    static let boardAlwaysOnDefaultsKey = "gus.watch.boardAlwaysOn"
    /// Display-board image (v0.92.12): the operator's
    /// photo/logo, picked on the iPhone and synced as a
    /// file transfer like the avatar portrait. Empty
    /// data at a newer revision means removed.
    static let boardImageFileKind = "boardImage"
    static let boardImageDefaultsKey = "gus.watch.boardImage"
    static let boardImageRevisionKey = "gus.watch.boardImageRevision"
    /// Tap-to-talk options (v0.92.12), kept on the
    /// wrist: double-tap / long-press the display to
    /// start a call, and a short chirp when a call
    /// starts. Defaults: double-tap on, long-press
    /// off, chirp on. (Crown long-press is Siri's —
    /// Apple reserves it; no app can claim it.)
    static let doubleTapCallDefaultsKey = "gus.watch.doubleTapCall"
    static let longPressCallDefaultsKey = "gus.watch.longPressCall"
    static let chirpDefaultsKey = "gus.watch.chirpOnCallStart"
    /// Launch-into-call (v0.92.13), kept on the wrist,
    /// default off: opening GUS starts a voice call at
    /// once — the Siri "open GUS" route for a chest-worn
    /// communicator, where hunting for Call is the effort
    /// being removed.
    static let launchIntoCallDefaultsKey = "gus.watch.launchIntoCall"

    /// Streaming extras (v0.92.3): reply audio and the
    /// imported-avatar portrait ride WatchConnectivity
    /// FILE transfers (queued, reliable, bigger than a
    /// live message should carry), told apart by the
    /// "kind" in each transfer's metadata. Audio chunks
    /// carry the exchange id the wrist minted for its
    /// utterance plus their sentence sequence, so the
    /// wrist can queue them in order and ignore audio
    /// for an exchange it already fell back from.
    static let fileKindKey = "gusWatchFileKind"
    static let audioFileKind = "replyAudio"
    /// Watch → phone recorded utterance (v0.92.6):
    /// Speech does not exist on watchOS, so Call mode
    /// records on the wrist and the audio file rides
    /// here for the iPhone to transcribe. Metadata
    /// carries exchange + persona, like reply audio.
    static let utteranceAudioFileKind = "utteranceAudio"
    static let personaIDKey = "personaID"
    /// Phone → Watch reply to a recorded utterance
    /// (v0.92.6): a live message, since a file transfer
    /// has no reply handler — "exchangeID", "ok",
    /// "reply", "personaName", "detail", "userText"
    /// (the transcript, so the wrist chat shows what
    /// the phone heard).
    static let replyKey = "gusWatchReply"
    /// Phone -> Watch live call state (v0.100.1): the
    /// iPhone voice call's active flag + current caption,
    /// so opening GUS on the wrist mid-call shows
    /// captions like a wearable badge. Payload:
    /// ["active": Bool, "caption": String].
    static let phoneCallKey = "gusWatchPhoneCall"
    static let avatarFileKind = "customAvatarPortrait"
    static let exchangeIDKey = "exchangeID"
    static let sequenceKey = "sequence"
    static let totalKey = "total"
    static let revisionKey = "revision"

    /// App-group key for the synced imported-avatar
    /// portrait (v0.92.3): JPEG data, downscaled on the
    /// phone. The operator's own imported file, synced
    /// at runtime between their own devices — never
    /// bundled, never committed. Personal-use license:
    /// replace with a licensed avatar before any App
    /// Store distribution.
    static let customAvatarDefaultsKey = "gus.watch.customAvatarPortrait"
    static let customAvatarRevisionKey = "gus.watch.customAvatarRevision"
}

/// One persona on the wrist shelf (v0.92.2): identity and
/// face only. The words, the voice, and the brain stay on
/// the phone — the snapshot carries who can be talked to,
/// never what makes them who they are. `faceImageName`
/// names a portrait in the Watch app's own asset catalog
/// (downscaled copies of the phone's portraits, decoded at
/// build from .b64 masters like every binary asset).
struct WatchPersona: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let faceImageName: String

    /// The shelf a wrist shows before the phone has ever
    /// published one: Gus alone, so the communicator is
    /// never an empty room. The first snapshot replaces
    /// this with the operator's real shelf.
    static let fallbackShelf: [WatchPersona] = [
        WatchPersona(id: "gus", name: "Gus", faceImageName: "Avatar"),
    ]
}

/// One finished communicator exchange, kept on the wrist
/// (v0.92.2): what was said, what came back, and who
/// answered. The chat page shows the recent ones; the
/// captions board shows the newest reply big. Capped —
/// a wrist keeps a handful, the phone keeps the history.
struct WatchTurn: Codable, Identifiable, Sendable {
    let id: UUID
    let date: Date
    let personaID: String
    let personaName: String
    let userText: String
    let replyText: String

    /// How many turns the wrist keeps.
    static let keepLimit = 20
}

/// The display board (v0.92.2) — the wrist as a sign:
/// a name tag, a message ("On a call — back in five"),
/// or live captions of the last reply, big enough to
/// read across a table. Name and message are set on the
/// iPhone (Settings → Watch face, carried in the snapshot)
/// or dictated on the wrist; the wrist's own edit wins
/// until the phone sends a newer one.
struct WatchDisplayBoard: Codable, Sendable {
    var nameTag: String
    var message: String

    static let empty = WatchDisplayBoard(nameTag: "", message: "")
}
