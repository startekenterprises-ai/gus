import AVFoundation
import Foundation
import ShieldKit
import Speech
import UIKit

// The live call (v0.15.0, R4) — a REAL call, never push-to-talk
// (Glenn's ruling, 2026-11-19): tap Call, talk, interrupt GUS
// mid-sentence and it stops and listens. This class owns the
// phone side of the panel's voice-session protocol (v0.9.1,
// the same one the Mac app speaks):
//
//   start      → POST /api/voice/session/start — the core
//                resolves the call's speech modes by probe.
//   hearing    → sttMode "local": this phone's Speech
//                recognizer (on-device whenever the system
//                allows) streams partials for the live strip;
//                finals go up as session transcripts. sttMode
//                "endpoint": mic buffers convert to PCM16 and
//                stream to the core as audio chunks.
//   speaking   → the playback pump polls next-audio in seq
//                order: audio segments play as audio; text
//                segments (built-in TTS mode) are spoken by the
//                resolved SpeechEngine — Kokoro, the call's only
//                built-in voice (the Apple fallback voice was
//                removed in v0.15.4, Glenn's ruling).
//   barge-in   → a final/partial transcript while GUS is
//                speaking cuts local playback AND posts the
//                session interrupt, so unfetched sentences are
//                dropped unsaid on the core too.
//   end        → POST /api/voice/session/end; the audio
//                session deactivates.
//
// The on-device transport (chunk 2) runs behind this same
// state machine: same recognizer, same phases, same speech
// seams, same barge-in — only where a turn is answered
// differs. In on-device mode (the default for calls) the
// phone's own LocalBrain answers and the resolved SpeechEngine
// speaks, with no core session at all: the call works in
// airplane mode. Core mode is byte-for-byte the chunk-1
// behavior above.
//
// v0.41.0 adds an input MODE to that same call: hands-free
// (the default — everything above, unchanged) or
// push-to-talk, where the call screen's hold button gates
// when a spoken turn is released. The call stays live and
// full-duplex in both modes; only the turn's door differs.

/// Where a call's brain lives. On-device is the default (the
/// spec: on-device mode is the default for calls and the demo);
/// Core hands the call to the operator's GUS core exactly as
/// chunk 1 built it. Persisted; Settings carries the picker.
enum CallMode: String, CaseIterable, Identifiable {
    case onDevice
    case core

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .onDevice: return "On-device — brain and voice on this iPhone"
        case .core: return "Core — brain on your GUS core"
        }
    }

    static var preferred: CallMode {
        get {
            let raw = UserDefaults.standard.string(forKey: "gus.call.mode") ?? ""
            return CallMode(rawValue: raw) ?? .onDevice
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "gus.call.mode")
            NotificationCenter.default.post(
                name: .gusBrainModeChanged, object: nil)
        }
    }
}

extension Notification.Name {
    static let gusBrainModeChanged =
        Notification.Name("gus.brainModeChanged")
    static let gusReleaseOtherBrains =
        Notification.Name("gus.releaseOtherBrains")
}

/// Start in a voice call (v0.36.0): the operator's launch
/// preference — when on, a COLD launch opens straight into
/// the call screen with the call started, so GUS greets the
/// operator right away instead of waiting to be summoned
/// (Settings → Call mode). RootView reads it once, when the
/// signed-in shell first appears — the cold-launch moment.
/// Warm foregrounding never re-reads it: the shell stays in
/// the hierarchy across backgrounding, and ambushing the
/// operator with a call every time they return to the app
/// would be wrong. Default off.
enum StartInCall {
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "gus.call.startInCall") }
        set { UserDefaults.standard.set(newValue, forKey: "gus.call.startInCall") }
    }
}

/// Call input mode (v0.41.0): how the operator's speech
/// becomes a turn. Hands free is the call as it has always
/// been — continuous recognition, and a pause (or the
/// recognizer's own final) ends the turn. Push to talk
/// gates the turn on the call screen's hold button: the
/// recognizer still runs and its words still show, but
/// nothing dispatches and nothing barges in until the
/// button is released (Claude's framing, from Glenn's
/// screenshots 2026-11-27 — open-mic end-of-turn misfires
/// are the top voice-mode complaint across the competitor
/// teardown). Persisted; Settings carries the picker.
/// CallSession reads the preference ONCE, in startCall: a
/// call runs in the mode it started in, and a change made
/// in Settings mid-call applies to the NEXT call — it
/// never hot-swaps under the operator's thumb.
enum CallInputMode: String, CaseIterable, Identifiable {
    case handsFree
    case pushToTalk

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .handsFree: return "Hands free"
        case .pushToTalk: return "Push to talk"
        }
    }

    static var preferred: CallInputMode {
        get {
            let raw = UserDefaults.standard.string(forKey: "gus.call.inputMode") ?? ""
            return CallInputMode(rawValue: raw) ?? .handsFree
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "gus.call.inputMode") }
    }
}

/// Auto hang-up (v0.91.6): how long a call may sit in
/// silence before GUS ends it itself — the on-device
/// mirror of the core's voice.json choice (same three
/// values, same default). Three minutes is the shipped
/// rule and the default: a live mic does not stay open on
/// a quiet room unless the operator said so. Off never
/// auto-ends — with an on-device brain a call costs no
/// tokens, so keeping one open is the operator's choice,
/// microphone and battery included. This pick governs
/// ON-DEVICE calls; a Core call runs under the Mac's
/// Settings → Voice pick, and the Settings caption says
/// so. Dog Companion sessions are exempt under every
/// pick: long silence beside a crate is the product
/// working. Persisted; Settings carries the picker.
/// CallSession reads it once per call, in startCall.
enum AutoHangUp: String, CaseIterable, Identifiable {
    case off
    case threeMinutes = "3min"
    case tenMinutes = "10min"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return "Off — keep the call open"
        case .threeMinutes: return "After 3 minutes of silence"
        case .tenMinutes: return "After 10 minutes of silence"
        }
    }

    /// The silence window this pick allows — nil when the
    /// call never ends for silence.
    var idleSeconds: TimeInterval? {
        switch self {
        case .off: return nil
        case .threeMinutes: return 180
        case .tenMinutes: return 600
        }
    }

    static var preferred: AutoHangUp {
        get {
            let raw = UserDefaults.standard.string(forKey: "gus.call.autoHangUp") ?? ""
            return AutoHangUp(rawValue: raw) ?? .threeMinutes
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "gus.call.autoHangUp") }
    }
}

/// One camera moment on the call screen (v0.36.0): the
/// photo the operator took mid-call (or, with imageData
/// nil, the plain-words record of why no photo happened —
/// permission denied, no camera). Memory only, in every
/// mode: nothing here is ever written to a store on this
/// phone — the entries are born with the call screen's
/// session and cleared at the next call's start. In a
/// Core-mode call the photo itself rides to the Mac like
/// the call's audio does (the v0.34.0 incognito boundary:
/// the Mac side of a call is the call); on-device, it
/// never leaves this struct.
struct CallPhotoEntry: Identifiable {
    let id = UUID()
    /// The capture, after the chat pipeline's transport
    /// treatment (long edge ≤1568 px, JPEG q0.8).
    let imageData: Data?
    /// What happened to the photo, in plain words — set at
    /// capture, and rewritten if the Core refuses or the
    /// post fails, so the record never claims a delivery
    /// that didn't happen.
    var note: String
    /// turns.count at capture: the entry renders in the
    /// transcript panel just before the turn that followed
    /// it — in Core mode, the photo's own reply turn.
    let turnAnchor: Int
}

/// A user turn held by Agent Shield (v0.15.7): the scanned
/// text and the rule that caught it, for the call screen's
/// override prompt. The receipt is already written by the time
/// this exists — the prompt is the operator's one-time decision
/// about THIS turn, not a re-scan.
struct ShieldQuarantine {
    let text: String
    let ruleID: String
}

@MainActor
final class CallSession: NSObject, ObservableObject {
    enum Phase { case idle, connecting, live, ended }

    /// The one live call (v0.100.16): the session outlives
    /// the call screen now — minimizing to the board
    /// dismisses the cover while the call keeps going,
    /// and the mini bar over the tabs (RootView) observes
    /// this same session. startCall() resets per-call
    /// state, so one shared session serves call after
    /// call; ending is always explicit (End on the call
    /// screen or the mini bar), never a side effect of a
    /// view going away.
    static let shared = CallSession()

    /// Whether any call is live right now (v0.33.0): set
    /// where a call goes live (both transports) and cleared
    /// where one ends or fails. Its one consumer is the
    /// voice preview (VoicePreviewPlayer / VoicePreviewButton):
    /// an audition is never offered into a live call. It is
    /// a plain flag, not a control — nothing in the call
    /// path reads it.
    ///
    /// nonisolated(unsafe): writes happen only on the main
    /// actor, inside CallSession; the preview's reader is
    /// off-actor and uses it as an advisory gate, where a
    /// one-frame-stale read is harmless.
    nonisolated(unsafe) static private(set) var isAnyCallLive = false

    @Published private(set) var phase: Phase = .idle
    /// The core's word for the moment: listening | thinking |
    /// speaking | ended — drives the call screen's status line.
    @Published private(set) var corePhase: String = ""
    @Published private(set) var liveTranscript: String = ""
    /// The reply being spoken right now, sentence by sentence
    /// (v0.23.0): speakText appends each sentence as its
    /// playback STARTS, so the call screen's transcript shows
    /// GUS's words as he says them instead of only when the
    /// finished turn lands in `turns`. Cleared when a new user
    /// turn begins (spoken final or typed send). The screen
    /// renders it as the in-flight GUS row and drops it once
    /// the completed turn carries the same text — this is a
    /// display seam on the existing turn flow, not a second
    /// transcript store.
    @Published private(set) var liveReplyText: String = ""
    @Published private(set) var turns: [VoiceSessionState.Turn] = []
    /// v0.84.0: which of this call's turns already joined
    /// the text chat (on-device calls only — a Core call's
    /// turns are recorded core-side as they settle, and the
    /// phone syncing them back is the same records, never a
    /// second copy). Turn indexes, split by side because a
    /// turn's transcript lands before its reply. Reset at
    /// call start with `turns` itself.
    private var chatRecordedTranscripts: Set<Int> = []
    private var chatRecordedReplies: Set<Int> = []
    /// v0.36.0: the call's camera moments (CallPhotoEntry),
    /// rendered in the transcript panel at their turn
    /// anchors. Memory only — see the struct.
    @Published private(set) var photoEntries: [CallPhotoEntry] = []

    // Watch mode (v0.37.0): the call's eyes. The operator's
    // per-call tap (CallView's Watch control) is the ONLY
    // way in — Watch never starts itself, not even on a
    // start-in-call launch. While on, the WatchCapture
    // controller runs the camera(s). In Core mode this
    // session samples its latest frames to the core, which
    // holds them in memory as the session's eyes and drops
    // them when Watch turns off or the call ends. On-device
    // (v0.63.0) the phone keeps the frames and does its own
    // seeing — the look loop below — and nothing leaves the
    // phone.
    @Published private(set) var watchOn = false
    /// Vision mode (v0.82.0): what the eyes are FOR —
    /// Look / Listen / Auto / Pin a task
    /// (VisionModes.swift, mirrored on the Mac).
    /// Persisted across calls; the call screen's bar
    /// carries the buttons.
    @Published private(set) var visionMode: VisionMode = VisionMode.current
    /// The active persona's pin (v0.86.0): one per
    /// persona, shared with chat — refreshed at call
    /// start so a pin made in chat is inherited here.
    @Published private(set) var pinnedTask: String =
        VisionMode.pinnedTask(forPersona: LocalBrain.activeMemoryPersonaID)
    /// Capture flash (v0.86.0): bumped every time a
    /// Watching snapshot is grabbed for analysis; the
    /// call screen pulses the camera border on it.
    @Published private(set) var captureFlashSeq = 0
    /// Vision-brain offer (v0.86.0): non-nil while the
    /// one-tap switch/download offer stands. Watching
    /// (or a photo) asked to start while this
    /// persona's brain can't see.
    @Published var visionBrainOffer: VisionBrainOffer?
    struct VisionBrainOffer: Identifiable {
        let id = UUID()
        let needsDownload: Bool
        let photoData: Data?
    }
    private var visionDownloadWatchTask: Task<Void, Never>?
    /// The newest ambient observation, kept for Listen
    /// mode's grounding (and Pinned's): silent looks
    /// land here instead of being spoken, and the next
    /// conversational turn carries it as a stage
    /// direction. Memory only, like every frame.
    private var latestWatchObservation: String?
    /// Auto vision's facts (v0.99.0), supplied to the
    /// pure AutoVisionPolicy: when the operator last
    /// spoke (a changed partial or a final, stamped in
    /// handleTranscript — the echo guard has already
    /// run, so GUS's own voice never stamps it), what
    /// they last said (the scene-question check), and
    /// when an observation was last spoken aloud in
    /// ANY mode, so switching to Auto right after Look
    /// narrated does not narrate again. Reset per call
    /// in startCall: silence is measured from the call
    /// starting, not from a previous call's talk.
    private var lastHumanSpeechAt: Date?
    private var lastHumanText = ""
    private var lastObservationSpokenAt: Date?
    /// The selected camera (v0.86.0): persisted, so a
    /// front-camera choice survives the call it was
    /// made in — Watching snapshots from the camera
    /// actually selected, and says which.
    @Published private(set) var watchMode: WatchCameraMode =
        WatchCameraMode(rawValue:
            UserDefaults.standard.string(forKey: "gus.watch.camera") ?? "") ?? .back
    /// A Watch problem, in plain words for the call screen:
    /// permission off, the on-device explanation, a start
    /// the core refused. Set where it happens, cleared when
    /// Watch next turns on or off cleanly.
    @Published private(set) var watchNotice: String?
    @Published private(set) var watchTorchOn = false
    /// The torch can only exist while the back camera is
    /// live and the device has one — recomputed at every
    /// mode change (refreshWatchTorch).
    @Published private(set) var watchTorchUsable = false
    /// Whether this phone can run both cameras at once —
    /// read from the controller when Watch turns on; the
    /// Both control exists only when this is true.
    @Published private(set) var watchBothSupported = false
    private let watchCapture = WatchCaptureController()
    private var watchSamplerTask: Task<Void, Never>?

    // On-device Watch (v0.63.0): the phone's own looks.
    // The loop task ticks cheap checks; a look itself is
    // one engine call, guarded by watchLookInFlight so a
    // second can never start behind it (no backlog — the
    // design's first rule). The schedule carries the
    // change/pacing decision (WatchLookPacing.swift). A
    // turn the operator speaks mid-look is HELD in
    // watchHeldTurn and dispatched the moment the look
    // completes — the words are never dropped, and the
    // newest held words win, like the frames.
    private var watchLookTask: Task<Void, Never>?
    private var watchLookInFlight = false
    private var watchSchedule = WatchLookSchedule()
    private var watchHeldTurn: String?
    /// A failed look leaves ONE transcript note per Watch
    /// session, not one per attempt — the trail and the
    /// failure log carry the rest.
    private var watchLookFailureNoted = false

    // Dog Companion session (v0.89.0): captured at call
    // start from the active persona — a mid-call persona
    // switch does not turn a crate session into a chat
    // or the reverse. The entries are the report's raw
    // material (DogCompanion.swift); the timer is the
    // long-pause cadence; lines are canned, never the
    // brain improvising at the dog.
    @Published private(set) var dogSessionActive = false
    /// Dog cadence mode (v0.90.4): Demo / Medium /
    /// Rest-Night — how much company. Persisted;
    /// changing it mid-session retimes the cadence
    /// without restarting the call.
    @Published private(set) var dogCadenceMode: DogCompanion.CadenceMode =
        DogCompanion.CadenceMode.current
    private var dogName: String?
    private var dogNames: [String] = []
    private var dogSessionStartedAt: Date?
    private var dogEntries: [DogCompanion.Entry] = []
    private var dogLastState: DogCompanion.DogState = .unknown
    private var dogLastSpokeAt: Date?
    private var dogLinesSpoken = 0
    private var dogLineRotation = 0
    private var dogTimerTask: Task<Void, Never>?

    // Screen viewing (v0.45.0): Watch's sibling — the
    // operator shares their SCREEN into a Core call. The
    // sharing itself is started from the system's own
    // broadcast UI (CallView's Share screen control hosts
    // the system picker; per-session consent is Apple's
    // rule), and the frames are captured and posted by the
    // Broadcast Upload Extension, a separate process. This
    // session's part is the coordination: when a Core call
    // goes live it writes the session info into the shared
    // app group (ScreenShare.swift) so the extension knows
    // where frames go, then polls the group state the
    // extension maintains — that poll is how the app (and,
    // through its screen-share posts, the core) learns
    // sharing started and, more importantly, STOPPED: the
    // extension process is torn down as the broadcast
    // finishes, so its own goodbye is not the signal; the
    // group flag it clears on the way out, or a heartbeat
    // gone stale, is. On-device calls can't be shared into
    // (the local brain has no vision) — the control says
    // so in plain words and no picker is ever presented.
    @Published private(set) var screenSharing = false
    /// The operator's shared screen, as the extension last
    /// posted it — the rolling preview frame from the app
    /// group, for the call's "Your screen" tile. Memory
    /// only, like everything the call sees.
    @Published private(set) var screenPreview: UIImage?
    /// A screen-share word for the call screen: the
    /// on-device explanation, in the watchNotice shape.
    @Published private(set) var screenNotice: String?
    private var screenShareTask: Task<Void, Never>?
    private var screenShareArmed = false
    /// v0.100.16: which board-snapshot revision the
    /// on-device brain has already been handed. Local
    /// turns carry the snapshot once per refresh (the
    /// brain's history keeps it); Core calls carry it in
    /// the persona context, which the core replaces
    /// rather than accumulates.
    private var boardContextSentRevision = -1
    private var screenPreviewModified: Date?
    /// The app left the foreground mid-watch: the capture
    /// session is stopped (the camera is off while the app
    /// is away — the background-audio mode keeps the CALL,
    /// never the camera) and sampling is paused. Foreground
    /// return resumes both, if the call is still live.
    private var watchSuspended = false
    private var watchBackgroundObserver: NSObjectProtocol?
    private var watchForegroundObserver: NSObjectProtocol?
    /// The baseline sampling cadence: a fresh frame set
    /// every 12 s while watching (SerenAI's proven 15 s
    /// comment rhythm, a touch quicker) — plus an immediate
    /// grab whenever a turn ends, so an answer is grounded
    /// in the view as it is, not as it was.
    private static let watchSampleSeconds: UInt64 = 12

    /// The capture's preview surface, for the call screen
    /// to embed while watching.
    var watchPreviewView: UIView { watchCapture.previewView }

    /// Eye reflection (v0.90.5): the newest frame for the
    /// pupil reflections on the call stage. The front
    /// camera is the reflection's face whenever it is
    /// running (front or Both); back-only Watching falls
    /// back to the back frame rather than showing nothing.
    /// Reuses the capture's latest-frame store — no new
    /// session, no new preview layer, presentation only.
    var eyeReflectionIsFront: Bool {
        watchMode.slots.contains(.front)
    }
    func eyeReflectionImage() -> UIImage? {
        let slot: WatchCameraSlot = eyeReflectionIsFront ? .front : .back
        guard let frame = watchCapture.latestFrame(for: slot)
        else { return nil }
        return UIImage(cgImage: frame)
    }

    /// Dual-lens glasses (v0.92.16, Glenn): in Both
    /// mode the left lens is the front camera and the
    /// right lens is the rear — you in one mirror, the
    /// room in the other. Outside Both both lenses
    /// show the one running camera, as before.
    var eyeReflectionBoth: Bool { watchMode == .both }
    func eyeReflectionImage(front: Bool) -> UIImage? {
        guard let frame = watchCapture.latestFrame(
            for: front ? .front : .back)
        else { return nil }
        return UIImage(cgImage: frame)
    }
    @Published private(set) var isMuted: Bool = false
    /// Output route: speaker (the default — calls start on
    /// speaker) or earpiece, toggled from the call screen.
    @Published private(set) var isSpeakerOn: Bool = true
    @Published private(set) var gusSpeaking: Bool = false
    /// The 3D stage's action channel (v0.77.0): when the
    /// operator's own words ask the avatar to DO something
    /// ("spin around", "wave", "take a bow", "nod"), the
    /// ask is published here — a name and a rising
    /// sequence number — and the VRM face, when it is the
    /// face on screen, performs it. A parlour trick with
    /// a serious shape: the words are the operator's, the
    /// scan is a fixed word list, and nothing the BRAIN
    /// says can trigger it (only user turns are scanned).
    @Published private(set) var avatarActionName: String?
    @Published private(set) var avatarActionSeq: Int = 0

    /// Scan one of the operator's own turns for an avatar
    /// action ask. The word list is deliberately small
    /// and the matching blunt (whole words, padded) — a
    /// miss costs nothing and a false positive costs a
    /// wave.
    func noteAvatarAction(in text: String) {
        let padded = " " + text.lowercased() + " "
        let action: String?
        // v0.94.15 (Glenn): face-me before turn so
        // "turn around and face me" lands facing him;
        // spin is a full 360 ending facing forward.
        // v0.100.52 Trainer exercise demos by voice.
        if padded.contains("squat") {
            action = "squat"
        } else if padded.contains("push-up") || padded.contains("push up")
            || padded.contains("pushup") {
            action = "pushUp"
        } else if padded.contains("sit-up") || padded.contains("sit up")
            || padded.contains("crunch") {
            action = "sitUp"
        } else if padded.contains("lunge") {
            action = "lunge"
        } else if padded.contains("jumping jack") {
            action = "jumpingJack"
        } else if padded.contains("plank") {
            action = "plank"
        } else if padded.contains("bicep curl") || padded.contains("curl") {
            action = "bicepCurl"
        } else if padded.contains("overhead press")
            || padded.contains("shoulder press") {
            action = "overheadPress"
        } else if padded.contains("glute bridge") {
            action = "gluteBridge"
        } else if padded.contains("face me") || padded.contains("face forward")
            || padded.contains("face the camera") || padded.contains("turn back") {
            action = "faceMe"
        } else if padded.contains(" spin ") || padded.contains("spin around") {
            action = "spin"
        } else if padded.contains("turn around") {
            action = "turnAround"
        } else if padded.contains(" dance") || padded.contains("dancing") {
            action = "dance"
        } else if padded.contains(" jump") || padded.contains("hop ") {
            action = "jump"
        } else if padded.contains("bend over") || padded.contains("bend down") {
            action = "bend"
        } else if padded.contains("wave")
            && (padded.contains("both arms")
                || padded.contains("both hands")
                || padded.contains("two arms")) {
            // v0.88.0: "wave both arms" and kin — both
            // arms up, probed directions, back to idle.
            action = "waveBoth"
        } else if padded.contains(" wave ") || padded.contains("wave at") {
            action = "wave"
        } else if padded.contains("take a bow") || padded.contains(" bow ") {
            action = "bow"
        } else if padded.contains(" nod ") || padded.contains("nod your head") {
            action = "nod"
        } else {
            action = nil
        }
        if let action {
            playAvatarAction(action)
        }
    }
    /// Manual Moves buttons (v0.94.15): same channel
    /// the voice scan uses, tapped instead of spoken.
    func playAvatarAction(_ action: String) {
        avatarActionName = action
        avatarActionSeq += 1
    }
    /// Kokoro's playback amplitude, 0...1 — the call
    /// screen's avatar moves its mouth with this (v0.15.5).
    /// Fed once per utterance by the speech engine, from
    /// the samples it is already playing; zero whenever
    /// GUS is not speaking. Nothing in the hearing path
    /// (recognizer, watchdog, echo guard) ever reads it.
    @Published private(set) var voiceLevel: Float = 0
    /// The mouth's current sentence (v0.54.0): the viseme
    /// timeline for the sentence now playing and the moment
    /// its playback started, so the call screen can read
    /// mouth shapes off the playback clock (VisemeSync).
    /// Empty whenever no local sentence is playing — Core
    /// mode's speech is never named by an engine, and the
    /// face keeps its amplitude flap there. Fed once per
    /// sentence by the speech engine, beside voiceLevel;
    /// nothing in the hearing path ever reads it.
    @Published private(set) var utteranceVisemes: [VisemeSync.Segment] = []
    @Published private(set) var utteranceStartedAt: Date?
    /// Which transport this call is running (CallView captions
    /// it, so the operator can SEE where the brain lives).
    @Published private(set) var callMode: CallMode = CallMode.preferred
    /// The input mode THIS call runs in (v0.41.0):
    /// CallInputMode.preferred, read once in startCall.
    /// The call screen shows its hold button only when
    /// this is .pushToTalk, and the transcript path gates
    /// its end-of-turn dispatch on it.
    @Published private(set) var inputMode: CallInputMode = .handsFree
    /// The auto hang-up pick THIS call runs under
    /// (v0.91.6): AutoHangUp.preferred, read once in
    /// startCall — a Settings change mid-call governs the
    /// next call. On-device calls enforce it here; Core
    /// calls run under the Mac's pick (the core's clock).
    @Published private(set) var autoHangUp: AutoHangUp = .threeMinutes
    /// A push-to-talk hold is in progress (v0.41.0): the
    /// call screen's button is down and the recognizer's
    /// words are being captured for the release dispatch.
    @Published private(set) var pttHolding = false
    /// A note about the voice, when there is one: the core's
    /// speech notice, or the local note that Kokoro is still
    /// getting ready (it prepares itself; the first sentence
    /// of a first call waits for it — there is no fallback
    /// voice to borrow in the meantime).
    @Published private(set) var speechNotice: String?
    /// The voice this call is speaking with (v0.91.3,
    /// mid-call voice switching): seeded from the live
    /// pick at call start and moved by switchVoice(to:)
    /// in the same beat the pick itself moves, so the
    /// call screen's Voice button and switcher sheet
    /// redraw on the new voice at once. The pick store
    /// (KokoroVoice.selected) stays the truth synthesis
    /// reads; this is its published mirror for the UI.
    @Published private(set) var currentVoiceID: String =
        KokoroVoice.selected.id
    /// The last mid-call voice switch, in words
    /// (v0.91.3): shown in the status block as the
    /// visual confirmation, and the same words land in
    /// the transcript panel and the text chat (see
    /// switchVoice). Nil until a switch happens this
    /// call; reset at call start with the other notes.
    @Published private(set) var voiceSwitchNote: String?
    /// A user turn Shield quarantined (v0.15.7): held before
    /// the brain ever saw it, waiting on the operator's
    /// one-time override or drop on the call screen. While a
    /// turn is held, new finals wait — the held turn takes
    /// precedence. Always nil when Shield is off, in Strict
    /// (quarantine is block there), and in Permissive (nothing
    /// is ever held).
    @Published var pendingShieldQuarantine: ShieldQuarantine?
    @Published var errorText: String?
    /// On-device brain load failed (v0.100.32): the
    /// call screen offers one-tap Core retry.
    @Published private(set) var brainLoadFailed = false
    /// The core session a refused start pointed at
    /// (v0.50.1): when the core answers a start with
    /// "a call is already in progress", the refusal carries
    /// the LIVE session's id — this phone's own previous
    /// call, most likely, whose end never landed. The call
    /// screen shows the recovery button while this is set
    /// (endStuckCallAndStart). Nil on every other path.
    @Published private(set) var stuckSessionId: String?

    private let client = GUSClient.shared
    private var sessionId: String?
    /// The live Core session's id, mirrored outside the
    /// main actor (v0.50.1): deinit is not main-actor
    /// isolated, and the dismissal safety net in deinit
    /// reads the id from here (the isAnyCallLive pattern,
    /// applied to an instance). Written exactly where
    /// sessionId is written — set in connect(), cleared in
    /// endCall() — so the two never disagree while a Core
    /// call is live.
    private nonisolated(unsafe) var teardownSessionId: String?
    private var sttMode: String = "local"
    /// The persona context the core currently holds for this
    /// call (v0.40.0): the composed prompt this phone sent at
    /// start, or with the latest accepted update.
    /// syncCorePersonaContext compares the live composition
    /// against it and posts only a difference — the Core
    /// call's version of the on-device brain's staleness
    /// reload. The context's content lives nowhere else on
    /// this phone beyond LocalBrain's own composition inputs,
    /// and on the core it is session memory only.
    private var corePersonaContext: String?

    // On-device transport (chunk 2): the local brain, its
    // in-flight answer, and the sentence pump that speaks the
    // answer while it is still generating.
    private enum Transport { case core, local }
    private var transport: Transport = .core
    private var localBrain: LocalBrain?
    private var localAnswerTask: Task<Void, Never>?
    private var localPumpTask: Task<Void, Never>?
    private var localSentenceQueue: [String] = []
    private var localGenerationDone = true
    private var localCompletedReply: String?
    private var localTurnCounter = 0
    /// Spoken hang-up (v0.91.5): the local turn whose
    /// goodbye, once the pump has spoken it, ends the
    /// call through endCall() — the End Call button's
    /// own path, dog report included.
    private var endAfterGoodbyeTurnID: Int?
    // Synthesize-ahead lineup (v0.17.1; two deep since
    // v0.17.4): the Shield verdicts for the next sentences
    // in the local queue, scanned early — while an earlier
    // sentence is still playing — so their synthesis can
    // run ahead of playback instead of inside the silent
    // gap after it. The lineup always describes a PREFIX of
    // the queue, in order: entry i is the verdict for queue
    // sentence i, and the pump consumes the front entry
    // when it pops that sentence. One scan, one receipt per
    // sentence, always before its synthesis and speech. A
    // sentence recorded blocked here is never prepared; the
    // pump speaks the canned line for it at pop time,
    // exactly as a pop-time block is handled.
    private var preparedLineup: [(text: String, blocked: Bool)] = []
    private let preparedLineupDepth = 2
    private var speaker: SpeechEngine = SpeechEngineResolver.resolve()
    private var pollTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var lastSeq: Int = 0

    // Hearing (local recognizer).
    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionGeneration: Int = 0
    // End-of-speech watchdog (v0.15.2): with on-device
    // recognition the system withholds `isFinal` until the
    // audio request ends — in a live call that can mean never
    // (field report 2026-11-20: perfect live transcripts, zero
    // completed turns, no reply in any mode, because a turn
    // only dispatches on a final). A partial that has stopped
    // changing for a beat IS the end of the utterance: the
    // watchdog dispatches it as the final and restarts the
    // recognizer (the generation guard drops the stale task's
    // own late final, so nothing double-fires).
    private var lastPartialText = ""
    private var lastPartialChangeAt = Date()
    private var watchdogTask: Task<Void, Never>?
    /// The auto hang-up clock (v0.91.6): the on-device
    /// silence watchdog, started when an on-device call
    /// goes live and cancelled wherever the call ends.
    /// Never started for a Dog Companion session or an
    /// Off pick — those calls end only when the operator
    /// ends them.
    private var autoHangUpTask: Task<Void, Never>?
    // Echo guard (v0.15.3): on speaker, the recognizer hears
    // GUS's own voice. Unguarded, the echo reads as barge-in
    // (cutting the reply mid-sentence) and then, frozen as a
    // partial, as a fresh turn — GUS answering himself, the
    // cut-and-repeat loop in the 2026-11-20 field report.
    // Partials that match what is being spoken, or what was
    // spoken in the last two seconds, are echo and are
    // ignored entirely: never barge-in, never a turn.
    private var speakingText = ""
    private var lastSpokenText = ""
    private var lastSpokenAt = Date.distantPast
    // System voice processing (v0.18.0): enabled on the call
    // engine's input node in startHearing, before the tap is
    // installed — the Voice Processing I/O unit's echo
    // cancellation, noise suppression and automatic gain.
    // Playback shares this same engine (the session hands it
    // to the speech engine in startCall), which is what gives
    // the canceller its reference: it subtracts the engine's
    // own output from the mic. Set once per engine; the
    // setting survives the engine's stops and restarts.
    private var voiceProcessingEnabled = false
    // Barge-in debounce (v0.18.0): the first partial heard
    // while GUS is speaking is only a CANDIDATE cut — see
    // bargeInConfirmed. Residual echo and recognizer
    // fragments arrive as lone partials; a person talking
    // over GUS sustains theirs.
    private var bargeCandidateText = ""
    private var bargeCandidateAt = Date.distantPast
    // Push-to-talk capture (v0.41.0): the current hold's
    // words, in three pieces because the recognizer's
    // partials are CUMULATIVE within a run and a run ends
    // at every final. pttCapturedText holds the hold's
    // finalized segments; pttPartialText is the live run's
    // contribution so far; pttBaselineText is the run's
    // text as of the press — words the recognizer already
    // had are the baseline, not the turn (the turn is what
    // is said while holding). The release joins captured +
    // partial into the one turn it dispatches. All three
    // clear at press, at release, and whenever a call
    // starts, ends, or fails — a capture never survives
    // its own hold.
    private var pttCapturedText = ""
    private var pttPartialText = ""
    private var pttBaselineText = ""

    // Hearing (endpoint mode): mic buffers → PCM16 chunks.
    private var pcmConverter: AVAudioConverter?
    private var pendingPCM = Data()
    private static let pcmTargetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)

    // Speaking (audio segments).
    private var audioPlayer: AVAudioPlayer?
    private var segmentContinuation: CheckedContinuation<Void, Never>?
    // Playback failures this call (v0.22.0): speakText counts
    // what VoiceFailureLog gained while a sentence was being
    // spoken; at two, the call screen says so in plain words
    // instead of letting the call run silent to its end.
    private var playbackFailuresThisCall = 0

    // Audio lifecycle (v0.31.0, item 8): the observers that
    // let a call survive the phone's ordinary life —
    // interruptions (another call, Siri, an alarm), route
    // changes (a Bluetooth device coming and going), and
    // the media-services reset. Registered at call start,
    // removed when the call ends; they handle lifecycle
    // only and never touch the playback graph.
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var mediaResetObserver: NSObjectProtocol?
    /// An interruption is in progress: hearing and playback
    /// are stalled by the system, and the resume path runs
    /// when it ends. The call itself is NOT ended — an
    /// interruption is weather, not a hang-up.
    private var audioInterrupted = false

    /// Whether the call's audio is ACTUALLY coming out of
    /// the built-in speaker right now (v0.31.0, item 10) —
    /// read from the session's current route, refreshed on
    /// every route change. The speaker button shows THIS,
    /// not the toggle's intent: a button that lights for a
    /// route the phone isn't using is a lie on the call
    /// screen (Glenn's field report: the button toggled,
    /// the route never moved). `isSpeakerOn` remains the
    /// operator's selected route — the intent the
    /// reassertion points re-apply.
    @Published private(set) var outputRouteIsSpeaker: Bool = true

    // MARK: - Lifecycle

    /// The dismissal safety net (v0.50.1): EVERY path that
    /// leaves the call screen tears this session down with
    /// its cover — the Done pill, End's own dismiss, the
    /// cover being dismissed at either presentation site
    /// (Chat's phone button, the start-in-call cold
    /// launch), app teardown best-effort. If a Core session
    /// is still live at that moment (its end never sent —
    /// the orphan behind the 2026-11-28 stuck-call field
    /// report), fire the same end POST endCall() sends,
    /// fire-and-forget, so the core is never left holding a
    /// call nobody is on. End's normal path clears the
    /// mirrored id first, so this fires only for a session
    /// that was never ended. (All of this session's
    /// long-lived closures capture self weakly — the audio
    /// tap, the lifecycle observers, the poll/playback
    /// tasks — so dismissal really does release the
    /// session and this runs.)
    deinit {
        if let id = teardownSessionId {
            teardownSessionId = nil
            Self.isAnyCallLive = false
            Task { _ = try? await GUSClient.shared.voiceSessionEnd(sessionId: id) }
        }
    }

    func startCall() {
        guard phase == .idle || phase == .ended else { return }
        brainLoadFailed = false
        CallTones.playOpen()
        phase = .connecting
        observeAudioLifecycle()
        errorText = nil
        stuckSessionId = nil
        liveTranscript = ""
        liveReplyText = ""
        turns = []
        chatRecordedTranscripts = []
        chatRecordedReplies = []
        photoEntries = []
        // Watch is per-call and never survives into a new
        // one: a previous call's watch was stopped when it
        // ended, and this is the belt to that suspender.
        if watchOn { stopWatch(announce: false) }
        watchNotice = nil
        // Auto vision's clocks (v0.99.0) start with the
        // call: the operator has not spoken yet, and no
        // observation has been spoken — but the silence
        // Auto measures runs from here, so a greeting is
        // never talked over by a first look.
        lastHumanSpeechAt = Date()
        lastHumanText = ""
        lastObservationSpokenAt = nil
        latestWatchObservation = nil
        pinnedTask = VisionMode.pinnedTask(
            forPersona: LocalBrain.activeMemoryPersonaID)
        // Dog Companion (v0.89.0): the session shape is
        // decided here, with the persona pick, and the
        // dog's name is read from the pin when it names
        // one ("Speak only to Fred…").
        dogSessionActive =
            LocalBrain.activeStarter?.id == DogCompanion.personaID
        dogCadenceMode = DogCompanion.CadenceMode.current
        dogNames = DogCompanion.dogNames(fromPin: pinnedTask)
        dogName = dogNames.first
        dogSessionStartedAt = nil
        dogEntries = []
        dogLastState = .unknown
        dogLastSpokeAt = nil
        dogLinesSpoken = 0
        dogLineRotation = 0
        visionBrainOffer = nil
        boardContextSentRevision = -1
        lastSeq = 0
        playbackFailuresThisCall = 0
        callMode = CallMode.preferred
        // The input mode is read ONCE, here (v0.41.0): the
        // call runs in the mode it started in. A Settings
        // change made while this call is live applies to
        // the next call — never a hot-swap mid-call.
        inputMode = CallInputMode.preferred
        // The auto hang-up pick is read once, here
        // (v0.91.6), the input mode's rule.
        autoHangUp = AutoHangUp.preferred
        resetPushToTalkCapture()
        // The call's ONE audio engine (v0.18.0): this session's
        // hearing engine is handed to the speech engine, so
        // Kokoro playback and the microphone share an engine —
        // the precondition for system echo cancellation (see
        // the voice-processing note at the properties).
        speaker = SpeechEngineResolver.resolve(callAudioEngine: audioEngine)
        // The avatar's mouth (v0.15.5): the engine reports
        // the level of the samples it plays; hop to the main
        // actor and publish. Once per utterance — never per
        // frame, and the hearing paths never see it.
        speaker.onLevelChange = { [weak self] level in
            Task { @MainActor in self?.voiceLevel = level }
        }
        // The viseme mouth (v0.54.0): when a sentence starts
        // playing, the engine names it — text and duration —
        // and the session lays its viseme timeline against
        // the playback clock. Once per sentence, on the main
        // actor; the audio path never sees it.
        speaker.onUtteranceChange = { [weak self] text, duration, timeline in
            Task { @MainActor in self?.beginUtterance(text: text, duration: duration, timeline: timeline) }
        }
        // Synthesize-ahead (v0.17.1; two deep since
        // v0.17.4): when a sentence starts playing, top the
        // lineup up behind it, so playback stops starving
        // between sentences. In Core mode the lineup is a
        // no-op (there is no local sentence queue; the core's
        // pump is unchanged).
        speaker.onPlaybackStarted = { [weak self] in
            Task { @MainActor in self?.prepareNextLocalSentence() }
        }
        speechNotice = nil
        // The voice mirror (v0.91.3) re-seeds from the
        // live pick — a persona picked since the last
        // call moved it — and last call's switch note
        // does not ride into this one.
        currentVoiceID = KokoroVoice.selected.id
        voiceSwitchNote = nil
        // Kokoro prepares itself: warm-up starts on its own
        // when the signed-in shell opens, and a call that
        // arrives before it finishes kicks it here. There is
        // no other built-in voice to borrow while it gets
        // ready (Glenn, 2026-11-20 — the Apple fallback voice
        // is gone), so the notice says the voice is getting
        // ready, and the first sentence simply waits for it:
        // KokoroRuntime.synthesize joins the warm-up.
        if !KokoroRuntime.shared.isReady {
            KokoroRuntime.shared.warmUp()
            speechNotice = "Getting your voice ready — Kokoro prepares itself once, then it's just ready."
        }
        if callMode == .onDevice {
            Task { await connectLocal() }
        } else {
            Task { await connect() }
        }
    }

    /// Permissions + the call's audio session — identical for
    /// both transports; a call that cannot hear or be heard
    /// fails here, in words, not mid-sentence.
    private func prepareCallAudio() async -> Bool {
        let speechStatus = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            fail("Speech recognition isn't allowed for GUS — enable it in Settings → GUS → Speech Recognition, then call again.")
            return false
        }
        let micGranted = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
        }
        guard micGranted else {
            fail("The microphone isn't allowed for GUS — enable it in Settings → GUS → Microphone, then call again.")
            return false
        }
        do {
            let session = AVAudioSession.sharedInstance()
            // Mode .default, NOT .voiceChat (v0.18.0, the quiet-
            // call fix): .voiceChat puts the session on the
            // voice-processing path, whose output gain is staged
            // for handset voice chat — through the speaker it
            // caps the call well below what the same samples
            // play at in .default, which is why the v0.15.4 gain
            // stage (samples peak-normalized to 0.89, near full
            // scale) still sounded soft and why the speaker
            // toggle barely changed anything. And .voiceChat
            // never gave this app echo cancellation in return:
            // AVAudioEngine clients get AEC from the ENGINE's
            // voice processing (startHearing enables it), which
            // is specified against the .default mode. Full-
            // volume speaker output from .default; echo
            // cancellation from the engine. Both, not either.
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
            // Speaker means speaker (v0.22.0): .defaultToSpeaker
            // is a preference the system can quietly drop —
            // engaging the engine's voice processing puts the
            // session on the handset-voice path, and nothing in
            // the call ever reasserted the route, so output
            // could land in the receiver while every screen
            // said "speaker" (at arm's length: silence, with
            // the level meter still moving). The port is
            // asserted outright — through applySelectedRoute,
            // the one route owner since v0.31.0: at call start
            // the selection defaults to speaker, and every
            // later reassertion re-applies the OPERATOR's
            // selection, never a hard-coded speaker. The route
            // the system reports is written to the voice log,
            // so a field report can see where sound went.
            applySelectedRoute()
            refreshOutputRoute()
            VoiceFailureLog.shared.recordInfo("Call route: \(session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ", ")) — speaker \(isSpeakerOn ? "on" : "off").")
        } catch {
            fail("The call's audio couldn't be set up: \(error.localizedDescription)")
            return false
        }
        return true
    }

    // MARK: - Audio lifecycle & routes (v0.31.0)

    private static let interruptionNotice = "Call interrupted — another app or call has the audio. GUS will pick up again when it clears."

    /// Register the lifecycle observers for this call
    /// (idempotent — a re-call after an ended call reuses
    /// them). Background continuation itself needs no
    /// observer: the audio background mode (Info.plist,
    /// UIBackgroundModes = audio) plus this call's active
    /// session and running engine are what keep the
    /// process alive while the app is backgrounded or the
    /// phone is locked — hearing, synthesis, and playback
    /// all keep running because nothing here ever suspends
    /// them on a scene change.
    private func observeAudioLifecycle() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        if interruptionObserver == nil {
            interruptionObserver = center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: session, queue: nil) { [weak self] note in
                guard let self,
                      let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw)
                else { return }
                Task { @MainActor in
                    switch type {
                    case .began: self.handleInterruptionBegan()
                    case .ended: self.handleInterruptionEnded(note)
                    @unknown default: break
                    }
                }
            }
        }
        if routeChangeObserver == nil {
            routeChangeObserver = center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: session, queue: nil) { [weak self] note in
                let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                Task { @MainActor in
                    guard let self else { return }
                    self.refreshOutputRoute()
                    // A device that vanished (Bluetooth
                    // dropped, headphones unplugged) leaves
                    // the route wherever the system dropped
                    // it — put the OPERATOR's selection back.
                    // A change the operator made themselves
                    // (the route picker, the toggle) already
                    // carries their intent and is never fought.
                    if reasonRaw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
                       self.phase == .live {
                        self.applySelectedRoute()
                        self.refreshOutputRoute()
                    }
                }
            }
        }
        if mediaResetObserver == nil {
            mediaResetObserver = center.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in self?.handleMediaServicesReset() }
            }
        }
        // Watch's foreground discipline (v0.37.0): the
        // camera suspends when the app leaves the foreground
        // and resumes on return — registered with the call's
        // lifecycle observers, removed with them, and inert
        // whenever Watch is off (the handlers check).
        if watchBackgroundObserver == nil {
            watchBackgroundObserver = center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in self?.handleWatchBackground() }
            }
        }
        if watchForegroundObserver == nil {
            watchForegroundObserver = center.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in self?.handleWatchForeground() }
            }
        }
    }

    private func removeAudioLifecycleObservers() {
        let center = NotificationCenter.default
        if let interruptionObserver { center.removeObserver(interruptionObserver) }
        if let routeChangeObserver { center.removeObserver(routeChangeObserver) }
        if let mediaResetObserver { center.removeObserver(mediaResetObserver) }
        if let watchBackgroundObserver { center.removeObserver(watchBackgroundObserver) }
        if let watchForegroundObserver { center.removeObserver(watchForegroundObserver) }
        interruptionObserver = nil
        routeChangeObserver = nil
        mediaResetObserver = nil
        watchBackgroundObserver = nil
        watchForegroundObserver = nil
        audioInterrupted = false
    }

    /// An interruption began (a phone call, Siri, an
    /// alarm): the system stalls the call's audio on its
    /// own. Nothing is torn down — the graph, the hearing,
    /// and the session all stay exactly as built, so the
    /// resume below is a reactivation, not a rebuild. The
    /// operator is told, in words, on the call screen.
    private func handleInterruptionBegan() {
        guard phase == .live || phase == .connecting else { return }
        audioInterrupted = true
        if speechNotice == nil { speechNotice = Self.interruptionNotice }
        VoiceFailureLog.shared.recordInfo("Audio interruption began — the call waits it out.")
    }

    /// The interruption ended: reactivate the session,
    /// re-apply the operator's route, and restart hearing
    /// (recognizer tasks do not survive interruptions; the
    /// restart is the call's ordinary recovery path, and
    /// starting the shared engine is also what brings
    /// playback back). If the system says don't resume,
    /// the call still re-arms hearing — the operator is
    /// here and the call screen says the call is live;
    /// ending the call is their tap, not an inference.
    private func handleInterruptionEnded(_ note: Notification) {
        guard phase == .live, audioInterrupted else { return }
        audioInterrupted = false
        if speechNotice == Self.interruptionNotice { speechNotice = nil }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            VoiceFailureLog.shared.recordInfo("Audio session couldn't reactivate after the interruption (\(error.localizedDescription)).")
        }
        applySelectedRoute()
        refreshOutputRoute()
        if !isMuted { restartHearing() }
        VoiceFailureLog.shared.recordInfo("Audio interruption ended — session reactivated, hearing restarted.")
    }

    /// The media services daemon restarted: every audio
    /// object the call holds is invalid, and rebuilding the
    /// graph mid-call is exactly what this class never does
    /// silently. The honest move is to end the call in
    /// words and let the operator call again into a fresh
    /// graph.
    private func handleMediaServicesReset() {
        guard phase == .live || phase == .connecting else { return }
        VoiceFailureLog.shared.recordInfo("Media services were reset by the system — the call was ended.")
        fail("The phone's audio system restarted itself, so this call had to end. Please call again.")
    }

    /// The operator's selected route, applied — the ONE
    /// place a route override is written during a call
    /// (v0.31.0, item 10). Speaker on: the built-in speaker,
    /// outright. Speaker off: no override — the earpiece,
    /// the private route. An EXTERNAL output (Bluetooth,
    /// AirPlay, wired headphones, a car) owns the route
    /// while it is connected and is never overridden here:
    /// the route picker's choice outranks the toggle until
    /// the device goes away. Call start defaults to speaker
    /// because isSpeakerOn does; once the operator toggles,
    /// every reassertion point (call setup, hearing starts,
    /// interruption resume, a device vanishing) re-applies
    /// THEIR selection, never a hard-coded speaker.
    private func applySelectedRoute() {
        let session = AVAudioSession.sharedInstance()
        let hasExternalOutput = session.currentRoute.outputs.contains { output in
            switch output.portType {
            case .builtInSpeaker, .builtInReceiver: return false
            default: return true
            }
        }
        guard !hasExternalOutput else { return }
        try? session.overrideOutputAudioPort(isSpeakerOn ? .speaker : .none)
    }

    /// What the route actually is, for the call screen's
    /// speaker button (item 10): read from the live route,
    /// never inferred from the toggle.
    private func refreshOutputRoute() {
        outputRouteIsSpeaker = AVAudioSession.sharedInstance()
            .currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    /// Voice processing on the call engine's input (v0.18.0;
    /// factored out in v0.29.1 so call setup and hearing
    /// starts make the one same attempt): it can only be set
    /// while the engine is stopped — a call's first attempt
    /// always runs stopped, and the setting then persists
    /// for the engine's life, so restarts during playback
    /// simply find it already on. A failure here is not
    /// fatal: unprocessed input still works, defended by the
    /// echo guard and the barge-in debounce exactly as
    /// before v0.18.0 — but it is SAID (v0.22.0): through
    /// v0.21.0 the equivalent catch was empty, so no field
    /// report could ever tell whether voice processing had
    /// engaged, which playback path that left the call on,
    /// or why the echo canceller was absent.
    private func enableVoiceProcessingIfNeeded() {
        guard !voiceProcessingEnabled, !audioEngine.isRunning else { return }
        do {
            try audioEngine.inputNode.setVoiceProcessingEnabled(true)
            voiceProcessingEnabled = true
        } catch {
            VoiceFailureLog.shared.recordInfo("Voice processing couldn't be enabled (\(error.localizedDescription)) — echo cancellation off for this call.")
        }
    }

    /// The call-start audio proof (v0.29.1): with the audio
    /// session configured (prepareCallAudio) and voice
    /// processing enabled, the speech engine primes its
    /// playback graph BEFORE the first sentence can be
    /// spoken — the shared engine is cycled once and a
    /// breath of silence is played through the player — and
    /// settles whether this call speaks through the shared
    /// engine or the player's private fallback engine (see
    /// KokoroPlayer.primeCallAudio for the two builds of
    /// field evidence). Hearing starts after this
    /// (startHearing), so the recognizer is never running
    /// across the engine cycle.
    private func primeCallAudioPath() {
        enableVoiceProcessingIfNeeded()
        speaker.primeCallAudio()
    }

    private func connect() async {
        guard await prepareCallAudio() else { return }
        primeCallAudioPath()
        transport = .core
        do {
            // v0.40.0: the phone's composed persona prompt
            // opens the call — the core answers as the persona
            // picked here, memories included, from the first
            // turn. Over the transport cap the call starts
            // without it and says so (the core's own door
            // words it the same way); the marker stays nil, so
            // the sync below keeps offering the composition
            // and a trim mid-call brings the persona along.
            let persona = PersonaContextTransport.current()
            // v0.84.0: incognito at call start rides along —
            // the core records a normal call's turns into the
            // chat transcript as they settle, and an incognito
            // call's never. Read once, here: the flag describes
            // the conversation being opened.
            let state = try await client.voiceSessionStart(
                personaContext: persona.context,
                incognito: IncognitoMode.shared.isOn,
                // v0.91.6: Dog Companion is exempt from the
                // core's auto hang-up clocks — it hears so
                // at start, the incognito flag's sibling.
                dogCompanion: dogSessionActive)
            guard state.ok, let id = state.sessionId else {
                fail(state.detail)
                return
            }
            sessionId = id
            teardownSessionId = id
            corePersonaContext = persona.context
            sttMode = state.sttMode ?? "local"
            if let notice = state.speechNotice { speechNotice = notice }
            if persona.overCap, speechNotice == nil {
                speechNotice = "The persona context from your phone was over the 16 KB limit, so this call runs without it — trim the persona's prompt or its remembered lines on the phone to bring it along."
            }
            corePhase = state.phase ?? "listening"
            phase = .live
            Self.isAnyCallLive = true
            maybeAutoStartVision()
            // Screen viewing (v0.45.0): a live Core call is
            // a call the operator CAN share their screen
            // into — arm the extension's door (session info
            // in the app group) and start watching the
            // group for the broadcast's state.
            armScreenShare(sessionId: id)
            startHearing()
            if dogSessionActive { beginDogSession() }
            startWatchdog()
            pollTask = Task { [weak self] in await self?.pollLoop() }
            playbackTask = Task { [weak self] in await self?.playbackLoop() }
        } catch {
            // The already-in-progress refusal is not a dead
            // end (v0.50.1): the refusal names the session
            // the core still holds, so instead of failing
            // with the core's words alone, remember WHICH
            // session it is — the call screen offers to end
            // that call and start this one
            // (endStuckCallAndStart). Every other failure
            // keeps the plain fail() path.
            if let stuck = (error as? GUSClient.ClientError)?.alreadyInProgressSessionId {
                stuckSessionId = stuck
                fail("GUS on your Mac thinks a call is still going — it may be the one you just left.")
            } else {
                fail(error.localizedDescription)
            }
        }
    }

    /// End the call the core still holds and start this
    /// one (v0.50.1): the recovery the call screen offers
    /// when a start was refused as already-in-progress.
    /// One tap, exactly one end POST for the stuck session
    /// and exactly one fresh start after it — if that start
    /// is refused again, the refusal path above simply sets
    /// stuckSessionId again and the offer stands. A no-op
    /// when nothing is stuck.
    func endStuckCallAndStart() {
        guard let stuck = stuckSessionId else { return }
        stuckSessionId = nil
        errorText = nil
        Task {
            _ = try? await client.voiceSessionEnd(sessionId: stuck)
            startCall()
        }
    }

    /// Bring the core's held persona context current
    /// (v0.40.0): recompose the phone's prompt (LocalBrain
    /// .activePrompt folds in the persona pick, that
    /// persona's memories, and the session style) and post
    /// it when it differs from what the core already holds.
    /// Only an ACCEPTED post moves the marker, so a failed
    /// update is retried by the next sync rather than lost.
    /// An over-cap composition posts nothing — the call
    /// keeps the context it already had, the same refusal
    /// the core's own door makes. Called from the poll loop
    /// (so a change made on another screen while the call
    /// runs in the background lands within a beat, and turns
    /// the core starts itself — endpoint transcription,
    /// Watch observations — are covered) and awaited ahead
    /// of the turns this phone dispatches itself, so a
    /// change made a breath before speaking is already
    /// there when the turn runs.
    private func syncCorePersonaContext() async {
        guard transport == .core, let id = sessionId else { return }
        let current = PersonaContextTransport.current()
        // Vision steering (v0.82.0) rides the persona
        // context into a Core call, so the Mac brain
        // stays on the pinned task; the phone's silent
        // observations stay on the phone (the core has
        // its own eyes in Core mode).
        let steering = visionMode.steeringInstruction(
            task: pinnedTask, latestObservation: nil)
        // v0.100.16: the board snapshot rides the same
        // field, plainly labeled in its own text. The
        // core caps the field at 16 KB and refuses an
        // over-cap post whole — the snapshot stands down
        // rather than taking the persona down with it.
        var combined = [current.context, steering]
            .compactMap { $0 }
            .joined(separator: "\n\n")
        if let board = BoardCallContextStore.shared.snapshotText {
            let withBoard = combined.isEmpty
                ? board : combined + "\n\n" + board
            if withBoard.utf8.count <= 15_000 {
                combined = withBoard
            }
        }
        guard !combined.isEmpty, combined != corePersonaContext else { return }
        let context = combined
        if let result = try? await client.voiceSessionContext(sessionId: id, personaContext: context),
           result.ok {
            corePersonaContext = context
        }
    }

    /// Board context landed (v0.100.16): push it into a
    /// live Core call now instead of waiting for the next
    /// poll beat. On-device calls pick it up on the next
    /// turn (beginLocalAnswer, once per revision).
    func boardContextRefreshed() {
        Task { await syncCorePersonaContext() }
    }

    /// On-device connect: no core session, no network at all.
    /// The brain loads once and stays loaded across calls (a
    /// 2.5 GB model is not re-read per call) while it is still
    /// CURRENT (v0.31.0): a library switch or a persona pick
    /// makes a kept brain stale — the old file, the old
    /// prompt — and a stale brain is dropped here and
    /// reloaded in-process, so a switch never asks for an app
    /// restart. A missing or unloadable brain fails the call
    /// loudly, in words, with the way out named.
    private func connectLocal() async {
        guard await prepareCallAudio() else { return }
        // One resident brain (v0.100.32): chat/watch
        // holders release theirs before the call loads
        // — three resident brains starved this load in
        // the field ("No on-device brain would load").
        NotificationCenter.default.post(
            name: .gusReleaseOtherBrains, object: nil)
        primeCallAudioPath()
        transport = .local
        // A call is a new conversation session (v0.33.0):
        // the session style state (depth-offer suppression,
        // length stance) starts fresh, and it resets BEFORE
        // the staleness check below so the brain this call
        // loads composes its prompt from the fresh state.
        PersonaSessionStyle.reset()
        if let kept = localBrain, !kept.isCurrent() {
            localBrain = nil
        }
        if localBrain == nil {
            // The ACTIVE PERSONA's brain (v0.21.0; v0.57.0 —
            // resolved for the picked persona: its
            // assignment-or-default when that's on the phone,
            // else the app-wide resolution: the person's
            // library pick, else the standard brain, else any
            // downloaded brain — presence-aware throughout,
            // so a deleted pick falls back instead of
            // dead-ending the call).
            // v0.94.21: load with fallback — a missing or
            // unloadable persona/picked brain stands aside
            // for the best downloaded brain that loads,
            // with a plain-words receipt, never a dead end.
            guard let loaded = LocalBrain.loadWithFallback(
                personaID: LocalBrain.activeStarter?.id) else {
                brainLoadFailed = true
                fail(ActiveBrain.anyPresent
                    ? "No on-device brain would load just now — close some apps and try again, or switch calls to Core mode in Settings."
                    : "The on-device brain isn't downloaded yet — get it in Settings → On-device models, or switch calls to Core mode in Settings.")
                return
            }
            localBrain = loaded.brain
            if let receipt = loaded.receipt {
                appendPhotoEntry(imageData: nil, note: receipt)
            }
        }
        sttMode = "local"
        corePhase = "listening"
        phase = .live
        Self.isAnyCallLive = true
        maybeAutoStartVision()
        startHearing()
        startWatchdog()
        startAutoHangUpClock()
        // GUS speaks first (v0.31.0): the greeting turn goes
        // out through the same pump as any answer.
        // v0.64.0: a Wildcard character opens with its own
        // rolled greeting line through the canned-turn
        // path — the dice composed the line with the
        // character, so the first words are the character's
        // own, in character, with no generation wait.
        if dogSessionActive {
            // The dog gets a few canned words, not a
            // brain-composed hello (v0.89.0).
            beginDogSession()
        } else if let roll = WildcardSession.activeRoll {
            speakCannedLocalTurn(transcript: nil, canned: roll.greetingLine)
        } else {
            greetLocally()
        }
    }

    /// The greeting (v0.31.0, item 9): a connected call
    /// opens with GUS speaking first — a short hello in the
    /// ACTIVE PERSONA's character (the brain carries the
    /// persona prompt, and the shared style block keeps it
    /// brief) — instead of dead air while the operator
    /// wonders if anything connected. It rides the ordinary
    /// answer turn with a stage-direction input and NO
    /// transcript: nothing the operator said is being
    /// answered, so nothing is scanned as their words and
    /// no line appears in the transcript as if they spoke.
    /// The reply itself still passes the reply-side Shield
    /// seam in the pump, like every spoken sentence. Core
    /// calls don't greet (report): the core's voice session
    /// opens by listening and has no kickoff turn to send —
    /// a synthetic transcript would put words in the
    /// operator's mouth in the core's own record.
    /// v0.81.0: the stock-opener ban. The v0.80.1 field
    /// greeting opened "Hello there! Welcome to our call.
    /// How can I assist you today?" — a call-center script,
    /// not a person. The instruction now names the banned
    /// shapes so the hello lands as someone noticing you.
    private static let greetingInstruction = "The call just connected and the person is listening. Greet them now like a person who is glad they called: a short, warm hello in character — one or two sentences — and invite them to tell you what they need. Never a stock opener: no 'Welcome to our call', no 'How can I assist you today', no announcing yourself like a service desk."

    private func greetLocally() {
        guard localBrain != nil, phase == .live else { return }
        beginLocalTurn(input: Self.greetingInstruction, transcript: nil)
    }

    func endCall() {
        guard phase == .live || phase == .connecting else { return }
        CallTones.playClose()
        // The owner's report lands before teardown
        // (v0.89.0): chat keeps it, the call screen
        // notes it, incognito keeps neither.
        finishDogSession()
        phase = .ended
        Self.isAnyCallLive = false
        // The camera stops with the call (v0.37.0): capture
        // off, sampler off, and the core told to drop the
        // eyes it holds — before the session end below, so
        // the drop lands while the session still exists.
        stopWatch(announce: false)
        restoreVisionBorrow()
        // Screen viewing stops with the call too (v0.45.0):
        // the core is told sharing is off (it drops the
        // screen frame it holds) and the extension's door
        // is cleared — same before-the-end discipline.
        stopScreenShare()
        removeAudioLifecycleObservers()
        pendingShieldQuarantine = nil
        resetPushToTalkCapture()
        watchdogTask?.cancel(); watchdogTask = nil
        autoHangUpTask?.cancel(); autoHangUpTask = nil
        pollTask?.cancel(); pollTask = nil
        playbackTask?.cancel(); playbackTask = nil
        if transport == .local { interruptLocalAnswer() }
        stopHearing()
        cutSpeech()
        // The shared call engine stops with the call (v0.18.0:
        // stopHearing no longer stops it — see there).
        if audioEngine.isRunning { audioEngine.stop() }
        voiceLevel = 0
        utteranceVisemes = []
        utteranceStartedAt = nil
        if let id = sessionId {
            Task { _ = try? await client.voiceSessionEnd(sessionId: id) }
        }
        sessionId = nil
        // The end is sent: the deinit safety net's mirrored
        // id clears with it, so dismissal after a normal
        // hang-up never double-ends (v0.50.1).
        teardownSessionId = nil
        stuckSessionId = nil
        // v0.40.0: the core drops the call's persona context
        // with the session; the phone's marker goes with it.
        corePersonaContext = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func fail(_ message: String) {
        // v0.84.0: whatever was discussed before the failure
        // is still the conversation — flush it to the chat.
        recordCallTurnsInChat(includePartialReply: true)
        errorText = message
        voiceLevel = 0
        stopWatch(announce: false)
        restoreVisionBorrow()
        stopScreenShare()
        removeAudioLifecycleObservers()
        pendingShieldQuarantine = nil
        resetPushToTalkCapture()
        phase = .ended
        Self.isAnyCallLive = false
        watchdogTask?.cancel(); watchdogTask = nil
        autoHangUpTask?.cancel(); autoHangUpTask = nil
        if audioEngine.isRunning { audioEngine.stop() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Hearing

    private func startHearing() {
        guard phase == .live, !isMuted else { return }
        // Route reassertion (v0.22.0; ownership v0.31.0):
        // hearing restarts ride session reactivations and
        // route changes that can reset the output port —
        // the OPERATOR's route choice is restated here so
        // it survives them, through the one route owner
        // (applySelectedRoute): their earpiece choice is
        // re-applied exactly as faithfully as speaker, and
        // an external device's route is never fought.
        applySelectedRoute()
        refreshOutputRoute()
        recognitionGeneration += 1
        let generation = recognitionGeneration
        let input = audioEngine.inputNode
        input.removeTap(onBus: 0)
        // Voice processing BEFORE the format is read (v0.18.0):
        // enabling it swaps the input to the Voice Processing
        // I/O unit, whose output format is the one the tap must
        // use. Call setup (primeCallAudioPath) normally made
        // this attempt already, before the prime; this is the
        // same one attempt for any hearing start that gets
        // here first.
        enableVoiceProcessingIfNeeded()
        let format = input.outputFormat(forBus: 0)

        if sttMode == "local" {
            guard let recognizer = speechRecognizer, recognizer.isAvailable else { return }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            recognitionRequest = request
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    let isFinal = result.isFinal
                    Task { @MainActor in
                        guard generation == self.recognitionGeneration else { return }
                        self.handleTranscript(text, isFinal: isFinal)
                    }
                }
                if error != nil || (result?.isFinal ?? false) {
                    Task { @MainActor in
                        guard generation == self.recognitionGeneration else { return }
                        self.restartHearing()
                    }
                }
            }
        } else if let target = Self.pcmTargetFormat {
            pcmConverter = AVAudioConverter(from: format, to: target)
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            if self.sttMode == "local" {
                self.recognitionRequest?.append(buffer)
            } else {
                self.accumulatePCM(buffer)
            }
        }
        audioEngine.prepare()
        try? audioEngine.start()
    }

    private func restartHearing() {
        stopHearing()
        guard phase == .live, !isMuted else { return }
        startHearing()
    }

    private func stopHearing() {
        recognitionGeneration += 1
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        // The engine is the call's SHARED engine (v0.18.0):
        // Kokoro playback runs on it too, so stopping hearing
        // takes the tap off but must NOT stop the engine — a
        // recognizer restart mid-reply would cut the voice
        // itself. With no tap and no connection, the input
        // node pulls no mic data (mute stays mute). The engine
        // stops at endCall / fail, when the call is over.
        audioEngine.inputNode.removeTap(onBus: 0)
        pendingPCM.removeAll()
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        if muted {
            stopHearing()
        } else if phase == .live {
            startHearing()
        }
    }

    /// Speaker on/off from the call screen (field report,
    /// Glenn 2026-11-20: the call screen had no speaker
    /// button at all). The toggle records the OPERATOR's
    /// selection and applies it through the one route owner
    /// (v0.31.0, item 10 — the field defect this fixes: the
    /// button once only changed its own highlight while
    /// other code paths quietly re-asserted speaker over
    /// the operator's earpiece choice). On = the built-in
    /// speaker, outright; off = no override, the earpiece —
    /// hold the phone to your ear for a private call. The
    /// session's category is never touched here, because
    /// its echo behavior comes from the engine's voice
    /// processing (v0.18.0), which the output-port override
    /// does not touch. The button's face follows the ACTUAL
    /// route (outputRouteIsSpeaker), refreshed here and on
    /// every route change.
    func setSpeaker(_ on: Bool) {
        isSpeakerOn = on
        applySelectedRoute()
        refreshOutputRoute()
        VoiceFailureLog.shared.recordInfo("Route selected: speaker \(on ? "on" : "off") — now \(AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ", ")).")
        verifySelectedRoute()
    }

    /// The route verification pass (v0.50.0, Glenn's field
    /// report: tapping Speaker did not reliably drop the
    /// call to the earpiece). An output-port override is a
    /// request the system honors until the next route
    /// reconfiguration — and a call reconfigures its route
    /// often (the hearing engine's voice processing
    /// engaging, a recognizer restart, an interruption
    /// coming and going), any of which can land a breath
    /// AFTER the tap and quietly restore the old route,
    /// leaving the button showing the operator's choice
    /// while the sound comes from somewhere else. So a
    /// selection is verified once it has had a moment to
    /// settle: if the ACTUAL route disagrees with the
    /// selection — and no external output owns the route
    /// (a connected Bluetooth device outranks the toggle
    /// until it goes away, as applySelectedRoute has
    /// always held) — the selection is re-applied through
    /// the one route owner and the outcome is written to
    /// the voice log either way, so a field report can see
    /// whether the first application landed or the verify
    /// had to land it. One pass per tap; a new tap cancels
    /// the pending pass, and the pass is inert once the
    /// call is no longer live.
    private var routeVerifyTask: Task<Void, Never>?

    private func verifySelectedRoute() {
        routeVerifyTask?.cancel()
        routeVerifyTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled,
                  self.phase == .live || self.phase == .connecting else { return }
            self.refreshOutputRoute()
            let session = AVAudioSession.sharedInstance()
            let hasExternalOutput = session.currentRoute.outputs.contains { output in
                switch output.portType {
                case .builtInSpeaker, .builtInReceiver: return false
                default: return true
                }
            }
            guard !hasExternalOutput,
                  self.outputRouteIsSpeaker != self.isSpeakerOn else { return }
            self.applySelectedRoute()
            self.refreshOutputRoute()
            VoiceFailureLog.shared.recordInfo("Route verify: the tap's route didn't land (wanted speaker \(self.isSpeakerOn ? "on" : "off")) — re-applied; now \(session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ", ")).")
        }
    }

    /// A typed message sent mid-call (v0.23.0, Glenn's
    /// "type while talking"): it enters the conversation
    /// through EXACTLY the doors a spoken final takes, so it
    /// gets the same treatment end to end — on-device, the
    /// Shield gate in answerLocally scans it before the
    /// brain sees it (quarantine holds it for the same
    /// one-time prompt); on the core, it posts as a session
    /// transcript, which the core Shield-scans server-side
    /// like any spoken final. The reply is spoken by the
    /// call's normal pump, as part of the call.
    ///
    /// Interaction choices: the keyboard changes NOTHING
    /// about hearing — the mic tap, the recognizer, the echo
    /// guard and the barge-in debounce all keep running
    /// exactly as in a hands-free call (keystrokes make no
    /// sound a recognizer could mistake for sustained
    /// speech, and a stray partial still has to pass the
    /// echo guard and the two-word/0.35 s debounce to cut
    /// anything). The operator can talk and type in the same
    /// call. The one deliberate act: pressing Send while GUS
    /// is mid-reply cuts the reply, locally and on the core —
    /// a typed send is a turn, with a spoken final's manners.
    /// The call itself never ends, and mute is untouched.
    func sendTypedMessage(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .live, !text.isEmpty else { return }
        // Typed words are the operator talking too
        // (v0.99.0): Auto's clock and scene-question
        // check read them the same as spoken words.
        lastHumanSpeechAt = Date()
        lastHumanText = text
        noteAvatarAction(in: text)
        liveReplyText = ""
        if gusSpeaking {
            cutSpeech()
            if transport == .local { interruptLocalAnswer() }
            if let id = sessionId {
                Task { _ = try? await client.voiceSessionInterrupt(sessionId: id) }
            }
        }
        if transport == .local {
            answerLocally(text)
        } else if let command = VisionMode.pinCommand(in: text),
                  handleCorePinCommand(command, text: text) {
            return
        } else if let id = sessionId {
            Task {
                // Persona (v0.40.0): the core's context is
                // brought current first, so a persona switch
                // or memory write made a breath ago already
                // shapes this turn.
                await self.syncCorePersonaContext()
                // Watch (v0.37.0): the fresh frame goes
                // FIRST, awaited, so the core's eyes are
                // current before this message's turn runs —
                // the answer is grounded in the view as it
                // is. A no-op unless Watch is on.
                await self.uploadWatchFrames(turnRefresh: true)
                _ = try? await client.voiceSessionTranscript(sessionId: id, text: text)
            }
        }
    }

    /// Pin commands typed into a Core call (v0.86.0):
    /// pin/unpin/stay are machinery handled here with
    /// the read-back on the record and the steering
    /// re-synced to the core; get-back sends the
    /// resume instruction as the turn. Returns false
    /// when the words should travel as a normal turn
    /// (no pin stands to act on).
    private func handleCorePinCommand(
        _ command: VisionMode.PinCommand, text: String
    ) -> Bool {
        switch command {
        case .pin(let task):
            pinnedTask = task
            if !IncognitoMode.shared.isOn {
                VisionMode.setPinnedTask(
                    task, forPersona: LocalBrain.activeMemoryPersonaID)
            }
            setVisionMode(.pinned)
            appendPhotoEntry(
                imageData: nil, note: VisionMode.readBackLine(task: task))
            Task { await syncCorePersonaContext() }
            return true
        case .unpin where !pinnedTask.isEmpty:
            unpinVisionTask(transcript: nil)
            Task { await syncCorePersonaContext() }
            return true
        case .stayOnTask where !pinnedTask.isEmpty:
            appendPhotoEntry(
                imageData: nil, note: "Staying on it: \(pinnedTask).")
            return true
        case .getBackToTask where !pinnedTask.isEmpty:
            guard let id = sessionId else { return false }
            let instruction = VisionMode.getBackInstruction(task: pinnedTask)
            Task {
                await self.syncCorePersonaContext()
                _ = try? await client.voiceSessionTranscript(
                    sessionId: id, text: instruction)
            }
            return true
        default:
            return false
        }
    }

    // MARK: - Camera turns (v0.36.0)

    /// One captured photo, sent as the operator's turn.
    /// The capture is run through the chat pipeline's ONE
    /// transport treatment (ChatModel.transportPhotoData —
    /// long edge ≤1568 px, JPEG q0.8) and recorded as a
    /// CallPhotoEntry BEFORE anything is dispatched, so the
    /// transcript panel always shows that a photo was taken
    /// and what happened to it — a capture is never silently
    /// dropped. Then:
    ///
    /// - On-device: the photo is NOT dispatched — the
    ///   LocalBrain has no vision projector, so it could
    ///   only pretend to look. The entry carries the
    ///   established honest line (the same words chat stamps
    ///   on an on-device photo) and GUS says it out loud
    ///   through the normal pump, as a "[Photo]" turn.
    /// - Core: the photo rides the voice-session transcript
    ///   post as a photo-only turn — the same door a chat
    ///   photo takes into the pipeline (the core frames it
    ///   for its vision-capable brain; its turn record keeps
    ///   the count). The reply arrives through the normal
    ///   poll-and-speak flow and is SPOKEN. If GUS is mid-
    ///   reply, the photo barges in exactly like a typed
    ///   message does. If the core refuses the post or the
    ///   post fails, the entry's note is rewritten with the
    ///   refusal's own words — the record never claims a
    ///   delivery that didn't happen.
    ///
    /// Incognito: the photo lives only in this session's
    /// memory (the entry) — nothing is written to any store
    /// on this phone in any mode. In a Core-mode incognito
    /// call it travels to the Mac exactly like the call's
    /// audio does; that is the v0.34.0 boundary, unchanged.
    func sendPhotoTurn(rawImageData: Data) {
        guard phase == .live else { return }
        let data = ChatModel.transportPhotoData(rawImageData)
        if transport == .local {
            // The vision gate (v0.86.0) covers Analyze
            // Photo too: a seeing brain looks right
            // here; a non-vision brain stands the
            // one-tap offer instead of dead-ending.
            let activeBrain = ActiveBrain.resolved(
                forPersonaID: LocalBrain.activeStarter?.id)
            if let activeBrain, activeBrain.canSeePhotos,
               ModelStore.isPresent(activeBrain) {
                describePhotoLocally(data)
            } else {
                visionBrainOffer = VisionBrainOffer(
                    needsDownload: ActiveBrain.bestVisionEntry() == nil,
                    photoData: data)
            }
            return
        }
        guard let id = sessionId else { return }
        appendPhotoEntry(
            imageData: data,
            note: "Photo sent to your Mac — GUS can see it there.")
        guard let entryID = photoEntries.last?.id else { return }
        liveReplyText = ""
        if gusSpeaking {
            cutSpeech()
            Task { _ = try? await client.voiceSessionInterrupt(sessionId: id) }
        }
        Task {
            do {
                // Persona (v0.40.0): the core's context is
                // brought current before the photo's turn
                // runs (see sendTypedMessage).
                await self.syncCorePersonaContext()
                let result = try await client.voiceSessionTranscript(
                    sessionId: id, text: "", images: [data])
                if !result.ok {
                    self.updatePhotoEntryNote(
                        entryID, "The photo wasn't sent — \(result.detail)")
                }
            } catch {
                self.updatePhotoEntryNote(
                    entryID,
                    "The photo wasn't sent — \(error.localizedDescription)")
            }
        }
    }

    /// Record, in plain words in the transcript panel, why
    /// a camera tap produced no photo — permission denied,
    /// no camera on this device. The call screen calls this
    /// from its permission gate; the words are the record.
    func notePhotoProblem(_ note: String) {
        guard phase == .live else { return }
        appendPhotoEntry(imageData: nil, note: note)
    }

    private func appendPhotoEntry(imageData: Data?, note: String) {
        photoEntries.append(CallPhotoEntry(
            imageData: imageData, note: note, turnAnchor: turns.count))
    }

    // MARK: - Screen viewing (v0.45.0)

    /// A Core call went live: write the session info the
    /// broadcast extension needs (core address, token,
    /// session id) into the shared app group, and start
    /// the once-a-second poll of the group state the
    /// extension maintains. The token transits only
    /// through the group container (ScreenShare.swift) —
    /// it is never logged here or there.
    private func armScreenShare(sessionId id: String) {
        ScreenShareSessionInfo.write(
            baseURL: GUSSettings.baseURLString,
            token: GUSSettings.token,
            sessionId: id)
        screenShareArmed = true
        screenShareTask?.cancel()
        screenShareTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.phase == .live,
                      self.transport == .core else { return }
                self.pollScreenShareState()
            }
        }
    }

    /// One poll of the extension's group state: the
    /// broadcast's active flag with a fresh heartbeat
    /// means sharing is on; the flag cleared (the
    /// extension's broadcastFinished) or a heartbeat gone
    /// stale (the extension died without finishing) means
    /// it stopped. Transitions are the events: the core is
    /// told (its held screen frame drops on the off post),
    /// the transcript records them in plain words, and
    /// while sharing runs the tile's preview follows the
    /// rolling frame file the extension overwrites.
    private func pollScreenShareState() {
        let active = ScreenShareGroup.broadcastActive
        if active, !screenSharing {
            screenSharing = true
            screenNotice = nil
            appendPhotoEntry(
                imageData: nil,
                note: "Screen sharing on — GUS can see your screen while sharing is on. Frames aren't saved.")
            if let id = sessionId {
                Task { _ = try? await client.voiceSessionScreenShare(sessionId: id, on: true) }
            }
        } else if !active, screenSharing {
            screenSharing = false
            screenPreview = nil
            screenPreviewModified = nil
            appendPhotoEntry(imageData: nil, note: "Screen sharing off.")
            if let id = sessionId {
                Task { _ = try? await client.voiceSessionScreenShare(sessionId: id, on: false) }
            }
        }
        if screenSharing, let url = ScreenShareGroup.previewURL {
            let modified = (try? FileManager.default.attributesOfItem(
                atPath: url.path))?[.modificationDate] as? Date
            if let modified, modified != screenPreviewModified,
               let data = try? Data(contentsOf: url),
               let image = UIImage(data: data) {
                screenPreview = image
                screenPreviewModified = modified
            }
        }
    }

    /// The call is ending (or failed): stop watching the
    /// group, tell the core sharing is off if it was on (it
    /// drops the held screen frame), and clear the session
    /// info — the extension's door closes with the call, so
    /// a broadcast started after the call has no live
    /// session to post into and finishes with its plain
    /// explanation instead.
    private func stopScreenShare() {
        screenShareTask?.cancel()
        screenShareTask = nil
        if screenSharing, let id = sessionId {
            Task { _ = try? await client.voiceSessionScreenShare(sessionId: id, on: false) }
        }
        screenSharing = false
        screenPreview = nil
        screenPreviewModified = nil
        if screenShareArmed {
            ScreenShareSessionInfo.clear()
            screenShareArmed = false
        }
    }

    /// The Share screen control on an on-device call
    /// (CallView): there is no picker to present — the
    /// local brain has no vision, so the control explains
    /// itself in plain words on the call screen and in the
    /// transcript, exactly the Watch toggle's on-device
    /// discipline. Nothing is captured, nothing starts.
    func screenShareRefused() {
        let words = "Sharing your screen needs Core mode — this brain can't see yet."
        screenNotice = words
        appendPhotoEntry(imageData: nil, note: words)
    }

    private func updatePhotoEntryNote(_ id: UUID, _ note: String) {
        guard let idx = photoEntries.firstIndex(where: { $0.id == id }) else { return }
        photoEntries[idx].note = note
    }

    // MARK: - Watch mode (v0.37.0)

    /// The Watch toggle (CallView's Watch control): the one
    /// and only way the camera starts. In Core mode the core
    /// is told first (its refusal, if any, is the answer the
    /// operator sees); only then does the capture start and
    /// the sampler run. On-device (v0.63.0) the phone does
    /// its own seeing — startLocalWatch below — through the
    /// same camera-permission discipline and the same
    /// plain-words refusals when a door is shut (vision off,
    /// the pair not downloaded, camera denied).
    func setWatch(on: Bool) {
        // Caretaker lock (v0.100.30): Vision off in
        // Caretaker Mode means the camera never starts —
        // no frames to the model, manual tap included.
        if on, CaretakerLock.isEnabled, !CaretakerLock.isFullControl,
           !CaretakerLock.visionEnabled {
            watchNotice = "Vision off — I can't see you. Turn Camera on in Talk if you want me to see."
            return
        }
        if on {
            startWatch()
        } else {
            stopWatch(announce: true)
        }
    }

    /// Auto-start Vision (v0.94.20, Glenn): when the
    /// toggle is on, Watching starts itself as the
    /// call goes live — same doors, same refusals in
    /// plain words as tapping Vision by hand (camera
    /// permission, vision-brain offer). Dog Companion
    /// is exempt: a crate session's camera is the
    /// operator's explicit act, never a default.
    private func maybeAutoStartVision() {
        // Caretaker Mode: the in-mode Vision toggle is
        // the one option and it decides auto-start.
        let autoStart = CaretakerLock.isEnabled
                && !CaretakerLock.isFullControl
            ? CaretakerLock.visionEnabled
            : VisionSettings.autoStartOnCall
        guard autoStart,
              !watchOn, !dogSessionActive else { return }
        startWatch()
    }

    private func startWatch() {
        guard phase == .live else { return }
        if transport == .local {
            startLocalWatch()
            return
        }
        guard let id = sessionId else {
            let words = "Watching needs Core mode — this brain can't see yet."
            watchNotice = words
            appendPhotoEntry(imageData: nil, note: words)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            beginWatch(sessionId: id)
        case .notDetermined:
            // The system's ask, in context, over the call
            // screen — the same discipline as the still
            // camera's gate (v0.36.0).
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard granted else {
                    self.watchPermissionDenied()
                    return
                }
                guard self.phase == .live, self.transport == .core,
                      let id = self.sessionId else { return }
                self.beginWatch(sessionId: id)
            }
        case .denied, .restricted:
            watchPermissionDenied()
        @unknown default:
            watchPermissionDenied()
        }
    }

    private func watchPermissionDenied() {
        let words = "Camera access is off for GUS — turn it on in Settings → GUS → Camera if you want GUS to watch."
        watchNotice = words
        appendPhotoEntry(imageData: nil, note: words)
    }

    // MARK: - On-device Watch (v0.63.0)

    /// Watch's on-device door: the phone does its own
    /// seeing, with the chat-proven vision pair, and no Mac
    /// is involved — the Core path above is untouched. The
    /// doors are checked in the order a person would check
    /// them, each refusal in plain words on the call screen
    /// and in the transcript, and NO frame is captured
    /// behind a shut door: the Settings kill switch (vision
    /// was turned off on purpose, so the toggle doesn't
    /// argue — it explains), the pair's one-time download,
    /// then the camera's own permission, asked in context
    /// exactly as the Core path asks it.
    private func startLocalWatch() {
        guard VisionSettings.enabled else {
            let words = "Watching needs on-device vision — it's turned off in Settings."
            watchNotice = words
            appendPhotoEntry(imageData: nil, note: words)
            return
        }
        // Vision-brain gate (v0.86.0): a persona whose
        // brain can't see never dead-ends into Settings
        // and never silently watches through a side
        // door — the one-tap offer stands instead.
        // Accept borrows Vision for the session (the
        // previous brain restores at call end); a
        // missing pair offers its download inline.
        let activeBrain = ActiveBrain.resolved(
            forPersonaID: LocalBrain.activeStarter?.id)
        if !(activeBrain?.canSeePhotos == true
             && activeBrain.map(ModelStore.isPresent) == true) {
            visionBrainOffer = VisionBrainOffer(
                needsDownload: ActiveBrain.bestVisionEntry() == nil,
                photoData: nil)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            beginLocalWatch()
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard granted else {
                    self.watchPermissionDenied()
                    return
                }
                guard self.phase == .live, self.transport == .local else { return }
                self.beginLocalWatch()
            }
        case .denied, .restricted:
            watchPermissionDenied()
        @unknown default:
            watchPermissionDenied()
        }
    }

    /// The local watch stands up: capture starts (ONE
    /// camera — a Both left over from a Core call clamps
    /// to the back camera, and the start note names the
    /// camera actually used, so the clamp is never silent),
    /// and the look loop starts ticking. The start note is
    /// the naming honesty the feature owes: snapshots
    /// checked while you talk, not live video.
    private func beginLocalWatch() {
        watchOn = true
        watchNotice = nil
        // Both cameras on-device too (v0.86.0): the
        // look stitches the two frames side by side,
        // so one engine call sees both. Offered only
        // where the device can run them together.
        watchBothSupported = WatchCaptureController.isMultiCamSupported
        if watchMode == .both, !watchBothSupported { watchMode = .back }
        watchSchedule.reset()
        watchLookFailureNoted = false
        watchCapture.onEffectiveModeChange = { [weak self] mode in
            Task { @MainActor in self?.watchFellBack(to: mode) }
        }
        watchCapture.onFailure = { [weak self] words in
            Task { @MainActor in
                guard let self else { return }
                self.watchNotice = words
                self.appendPhotoEntry(imageData: nil, note: words)
                self.stopWatch(announce: false)
            }
        }
        watchCapture.start(mode: watchMode)
        refreshWatchTorch()
        appendPhotoEntry(
            imageData: nil,
            note: "Watching on — GUS checks snapshots from the \(watchMode.label) while you talk and speaks up when something catches its eye. It isn't live video, and frames aren't saved.")
        startWatchLookLoop()
    }

    /// The look loop: a half-second tick of cheap checks —
    /// a flag, a clock, a hash — that can only ever START
    /// one look, never queue one. The sampler's 12 s Core
    /// cadence is not this: a fixed timer would look at
    /// unchanged rooms and miss changed ones, which is the
    /// failure the design names.
    private func startWatchLookLoop() {
        watchLookTask?.cancel()
        watchLookTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, self.watchOn, self.phase == .live,
                      !self.watchSuspended, !self.watchLookInFlight
                else { continue }
                self.maybeStartWatchLook()
            }
        }
    }

    /// Is a look due, and is the conversation quiet enough
    /// to take it? A look only starts into a listening
    /// call: no generation in flight, GUS not speaking, no
    /// Shield-held turn waiting on the operator. Anything
    /// else defers the look to a later tick — the scene
    /// will still be there, and the frame read is the
    /// capture's newest at the moment the look starts.
    private func maybeStartWatchLook() {
        guard transport == .local,
              corePhase == "listening", localGenerationDone, !gusSpeaking,
              pendingShieldQuarantine == nil
        else { return }
        // The selected camera IS the snapshot source
        // (v0.86.0): front, back, or both stitched —
        // flipping mid-Watch switches the very next
        // look, because the mode is read fresh here.
        let frames = watchMode.slots.compactMap {
            watchCapture.latestFrame(for: $0)
        }
        guard frames.count == watchMode.slots.count,
              let frame = frames.count == 1
                ? frames[0] : Self.stitchSideBySide(frames)
        else { return }
        let hash = WatchFrameEncoder.averageHash(of: frame)
        // The quality pick is read fresh at every tick:
        // a tier changed mid-call (the call screen's own
        // control writes the same key) governs the very
        // next look — its pace, its frame size, its ask.
        let quality = WatchQuality.current
        guard !hash.isEmpty,
              watchSchedule.lookDue(now: Date(), frameHash: hash, quality: quality)
        else { return }
        startWatchLook(frame: frame, hash: hash, quality: quality)
    }

    /// One look: encode the frame (in memory — nothing is
    /// written to any file), yield the engine slot, and
    /// ask the pair. The swap is the design's named risk,
    /// handled the way both brain holders already swap:
    /// the kept conversation brain is DROPPED before the
    /// pair loads (LLM.swift frees its context with the
    /// instance), so the two models never hold the phone's
    /// memory together, and the next turn reloads the
    /// conversation brain through beginLocalTurn's existing
    /// path. The latency cost is honest: a look runs
    /// ~15 s of CPU vision while the conversation waits —
    /// turns spoken during it are held, not lost (see
    /// answerLocally) — and the first turn after a look
    /// pays one brain reload. In exchange the look itself
    /// never slows a reply already being composed, because
    /// a look only starts into a listening call.
    private func startWatchLook(frame: CGImage, hash: String, quality: WatchQuality) {
        let entry = VisionRouting.activeVisionEntry() ?? GUSModelManifest.brainVision
        guard let projectorURL = ModelStore.projectorURL(for: entry),
              let encoded = WatchFrameEncoder.encode(frame)
        else { return }
        watchLookInFlight = true
        // The snapshot was just grabbed: pulse the
        // camera border (v0.86.0) so the operator sees
        // exactly when a frame was taken for analysis.
        if VisionMode.captureFlashEnabled { captureFlashSeq += 1 }
        let started = Date()
        // v0.82.0: the mode scopes the ask — captured
        // here, before the engine task, so a mid-look
        // mode change governs the NEXT look, not this one.
        // A crate look asks only about the dog
        // (v0.89.0) — the generic scene ask is what
        // produced walk-and-play narration in the field.
        let lookPrompt = dogSessionActive
            ? DogCompanion.observationPrompt
            : visionMode.observationPrompt(
                qualityPrompt: quality.observationPrompt,
                task: pinnedTask)
        localBrain = nil
        VisionTrail.note("watch-engine-start", entryID: entry.id)
        Task { [weak self] in
            var engine: VisionDescribing? = LlamaVisionEngine()
            let result = await engine!.describe(
                image: encoded.data,
                prompt: lookPrompt,
                modelURL: ModelStore.fileURL(for: entry),
                projectorURL: projectorURL,
                maxLongEdge: quality.frameMaxLongEdge)
            // Release the vision engine BEFORE anything
            // reloads the conversation brain (v0.86.0):
            // through v0.85.0 it stayed in scope until
            // this task ended, holding its memory while
            // dispatchHeldWatchTurn tried to reload the
            // brain beside it — the reload failed under
            // memory pressure and the operator was asked
            // to repeat themselves.
            engine = nil
            guard let self else { return }
            self.watchLookInFlight = false
            self.watchSchedule.noteLookFinished(
                hash: hash, endedAt: Date(),
                duration: Date().timeIntervalSince(started))
            switch result {
            case .success(let answer):
                VisionTrail.note("watch-engine-answered", entryID: entry.id)
                // v0.82.0: stored before the held-turn
                // check below — a question held behind
                // this very look is exactly the turn the
                // observation should ground.
                let observed = answer.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if !observed.isEmpty, observed != "NOTHING" {
                    self.latestWatchObservation = observed
                }
            case .failure(let error):
                VisionTrail.note("watch-\(error.trailLine)")
                VoiceFailureLog.shared.recordInfo(
                    "On-device Watch look failed: \(error.trailLine)")
            }
            // A held turn outranks the observation: the
            // operator's live words describe the present,
            // and narrating the just-seen past over them is
            // the failure mode the design names. The look
            // still counted — the schedule above keeps its
            // hash and pace — only the telling is skipped.
            if self.watchOn, self.phase == .live, self.watchHeldTurn == nil {
                switch result {
                case .success(let answer):
                    let text = answer.trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    // v0.82.0: every observation is kept
                    // for Listen/Pinned grounding; it is
                    // SPOKEN only where the mode speaks
                    // (Look, Pinned) and never when the
                    // pinned engine answered its silence
                    // word. In Listen the look is silent
                    // by design — conversation first.
                    // Auto (v0.99.0) asks the policy: the
                    // operator's voice and their pauses
                    // outrank the observation, a scene
                    // question is answered by the turn
                    // itself (grounded via steering, the
                    // held-turn rule above), and only a
                    // real silence earns spoken narration.
                    if !text.isEmpty, text != "NOTHING" {
                        if self.dogSessionActive {
                            // Logged for the owner's report,
                            // never narrated to the dog; a
                            // soothing line only on the
                            // cadence DogCompanion allows.
                            self.noteDogObservation(text)
                        } else if self.visionMode == .auto {
                            // Never over GUS's own reply or a
                            // turn being composed, either —
                            // overlap is the failure Auto
                            // exists to end.
                            if self.corePhase == "listening",
                               !self.gusSpeaking,
                               self.autoVisionDecision() == .speakObservation {
                                self.speakWatchObservation(text)
                            }
                            // staySilent and
                            // answerWithObservation both
                            // leave the observation stored
                            // above: silent grounding for
                            // the next turn, never narration
                            // over the operator.
                        } else if self.visionMode.speaksObservations {
                            self.speakWatchObservation(text)
                        }
                    }
                case .failure:
                    if !self.watchLookFailureNoted {
                        self.watchLookFailureNoted = true
                        self.appendPhotoEntry(
                            imageData: nil,
                            note: "A Watch look didn't work — GUS is still listening, and the next change gets another try.")
                    }
                }
            }
            self.dispatchHeldWatchTurn()
        }
    }

    // MARK: - Dog Companion session (v0.89.0)

    /// The session opens: the clock starts, a few canned
    /// words greet the dog, and the long-pause timer
    /// starts. Watching is the owner's tap, as ever —
    /// without it the session is presence lines and an
    /// honest no-looks report.
    private func beginDogSession() {
        dogSessionStartedAt = Date()
        if dogNames.isEmpty {
            dogNames = DogCompanion.dogNames(fromPin: pinnedTask)
            dogName = dogNames.first
        }
        speakDogLine(DogCompanion.greetingLine(
            dogName: dogName, mode: dogCadenceMode))
        startDogTimer()
        appendPhotoEntry(
            imageData: nil,
            note: "Dog Companion session (\(dogCadenceMode.displayName)) — "
                + "company lines on that cadence, nothing while "
                + "sleeping. Turn on "
                + "Watching to log rest and restless spells for the "
                + "report at the end. Say \"Gus\" to talk to GUS "
                + "yourself.")
    }

    /// The cadence timer, ticking at the mode's pace
    /// (v0.90.4; Demo tick 2s since v0.91.1): Demo
    /// checks every two seconds so its 8-second lines
    /// land on time, Rest barely wakes. The
    /// tick reads the mode fresh each round, and a
    /// mode change restarts the timer outright, so
    /// switching to Demo mid-session is felt at once
    /// instead of after a Rest-length sleep.
    private func startDogTimer() {
        dogTimerTask?.cancel()
        dogTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let tick = self.dogCadenceMode.tickSeconds
                try? await Task.sleep(
                    nanoseconds: UInt64(tick * 1_000_000_000))
                guard !Task.isCancelled, self.phase == .live,
                      self.dogSessionActive else { return }
                self.dogCadenceTick()
            }
        }
    }

    /// Pick a cadence mode from the call screen's bar
    /// (v0.90.4). Persists, and mid-session it lands
    /// immediately: the timer retimes and one cadence
    /// check runs now, so Demo starts demonstrating
    /// instead of waiting out the old quiet interval's
    /// remainder. No restart, the vision pick's own
    /// discipline.
    func setDogCadenceMode(_ mode: DogCompanion.CadenceMode) {
        dogCadenceMode = mode
        DogCompanion.CadenceMode.current = mode
        if dogSessionActive, phase == .live {
            startDogTimer()
            dogCadenceTick()
        }
    }

    /// Switch the voice mid-call (v0.91.3): the call
    /// screen's Voice button opens the catalog; picking
    /// one lands HERE, and the call never drops, the
    /// persona and session never reset, and the mic,
    /// Watching, and camera state are untouched — this
    /// method writes voice stores and re-lines speech,
    /// nothing else. The pick persists as the active
    /// persona's own voice in the existing store
    /// (gus.voice.persona.<id>, the Personas tab's card
    /// writing through the same door); with no persona
    /// on, it persists as the default voice
    /// (gus.voice.kokoroVoice). Either way the live pick
    /// (KokoroVoice.selected) moves in the same beat,
    /// which is the value synthesis reads at each
    /// sentence — so the next utterance speaks in the
    /// new voice, on both transports (a Core call's
    /// text segments are spoken by this phone's engine
    /// too).
    ///
    /// Synthesis already in flight is handled cleanly:
    /// the sentence playing or synthesizing finishes in
    /// the voice it started in (never cut, never
    /// overlapped), while the synthesize-ahead lineup —
    /// samples already made in the OLD voice for
    /// sentences not yet spoken — is discarded and the
    /// same sentences re-lined in the new voice, so no
    /// queued sentence comes out in the voice just
    /// left. The session's Shield verdicts for those
    /// sentences stand (preparedLineup is not touched);
    /// only the engine's samples are remade.
    ///
    /// Confirmation: the switch is noted in words in
    /// the status block, the transcript panel, and the
    /// text chat (incognito records nothing, the same
    /// gate every call record keeps) — and when the
    /// call is idle on-device, the new voice says so
    /// itself, one short canned line through the
    /// ordinary pump ("How's this one?"), so testing
    /// the voice is just talking back. Mid-answer there
    /// is no spoken line: the answer in progress is
    /// never interrupted or interleaved, and its next
    /// sentence already carries the new voice. A Dog
    /// Companion session gets no spoken line either —
    /// the dog's canned company simply uses the new
    /// voice from its next line, and the session's
    /// cadence, timer, and report are untouched. A
    /// Core call gets the words only: its segments
    /// arrive on the core's schedule, and a locally
    /// spoken line could land over one.
    func switchVoice(to voice: KokoroVoice) {
        guard phase == .live, voice.id != KokoroVoice.selected.id
        else { return }
        let persona = LocalBrain.activeStarter
        if let persona {
            PersonaVoiceAssignment.setVoiceID(
                voice.id, forPersona: persona.id)
        }
        KokoroVoice.selected = voice
        currentVoiceID = voice.id
        // Remake the lined-up samples in the new voice
        // (see above): discard first, then re-line the
        // same unblocked sentences in the same order.
        // The live pick already moved, so the fresh
        // preparations synthesize with it.
        speaker.discardPreparedSpeech()
        for entry in preparedLineup where !entry.blocked {
            speaker.prepare(entry.text)
        }
        let savedAs = persona.map {
            "saved as \($0.name)'s voice"
        } ?? "saved as the default voice"
        let note = "Voice switched to \(voice.displayName)"
            + " · \(voice.sourceLabel) — \(savedAs). "
            + "The call keeps going; the next sentence "
            + "speaks in it."
        voiceSwitchNote = note
        appendPhotoEntry(imageData: nil, note: note)
        if !IncognitoMode.shared.isOn {
            _ = ChatHistoryStore.shared.appendLocal(
                direction: "out", text: note)
        }
        VoiceFailureLog.shared.recordInfo(
            "Voice switched mid-call to \(voice.id) (\(savedAs)).")
        // Idle, honestly: listening, nothing speaking,
        // no generation still streaming sentences into
        // the queue. (A finished answer's task object
        // lingers non-nil, so it is not the idle signal;
        // the canned-turn door already stops a settled
        // brain harmlessly for dog and Watch lines.)
        if transport == .local, !dogSessionActive,
           corePhase == "listening", !gusSpeaking,
           localGenerationDone, localSentenceQueue.isEmpty {
            speakCannedLocalTurn(
                transcript: nil, canned: "How's this one?")
        }
    }

    /// One cadence check: speak only when the state and
    /// the quiet interval allow it, and never over a
    /// reply already being composed or spoken.
    private func dogCadenceTick() {
        guard corePhase == "listening" else { return }
        let since = dogLastSpokeAt.map {
            Date().timeIntervalSince($0)
        } ?? .infinity
        guard DogCompanion.shouldSpeak(
            state: dogLastState, mode: dogCadenceMode,
            secondsSinceLastSpoke: since)
        else { return }
        let lines = (dogLastState == .distressed
                     || dogLastState == .restless)
            ? DogCompanion.soothingLines(
                dogNames: dogNames, mode: dogCadenceMode)
            : DogCompanion.presenceLines(
                dogNames: dogNames, mode: dogCadenceMode)
        speakDogLine(lines[dogLineRotation % lines.count])
        dogLineRotation += 1
    }

    /// One canned line to the dog, counted for the
    /// report. The canned-turn path: transcript row,
    /// Shield scan at the pump, the persona's voice.
    private func speakDogLine(_ line: String) {
        dogLastSpokeAt = Date()
        dogLinesSpoken += 1
        speakCannedLocalTurn(transcript: nil, canned: line)
    }

    /// A crate look landed: classify, log, and let the
    /// cadence decide about a soothing line — distress
    /// does not wait for the timer's next tick.
    private func noteDogObservation(_ text: String) {
        let state = DogCompanion.classify(text)
        dogLastState = state
        dogEntries.append(DogCompanion.Entry(
            at: Date(), state: state, note: text))
        if state == .distressed || state == .restless {
            dogCadenceTick()
        }
    }

    /// A sound the recognizer turned into words: only
    /// bark/whine shapes enter the timeline; everything
    /// else is room noise the report does not claim.
    private func noteDogHeard(_ text: String) {
        let lowered = text.lowercased()
        let upset = ["bark", "woof", "whin", "howl"]
            .contains { lowered.contains($0) }
        guard upset else { return }
        dogLastState = .distressed
        dogEntries.append(DogCompanion.Entry(
            at: Date(), state: .distressed, note: text))
        dogCadenceTick()
    }

    /// The session ends: the owner's report joins the
    /// chat (the record that survives hang-up) and the
    /// call screen notes it. Incognito records nothing,
    /// the same gate every call record keeps.
    private func finishDogSession() {
        dogTimerTask?.cancel()
        dogTimerTask = nil
        guard dogSessionActive, let started = dogSessionStartedAt
        else { return }
        dogSessionStartedAt = nil
        let report = DogCompanion.report(
            dogName: dogName, startedAt: started, endedAt: Date(),
            entries: dogEntries, linesSpoken: dogLinesSpoken)
        if !IncognitoMode.shared.isOn {
            _ = ChatHistoryStore.shared.appendLocal(
                direction: "out", text: report)
        }
        appendPhotoEntry(imageData: nil, note: report)
    }

    /// Auto's call for this moment (v0.99.0): gather
    /// the facts, ask the pure policy. humanSpeaking is
    /// the best signal the session has — a live partial
    /// on screen that changed within the ordinary
    /// endpoint patience (the recognizer is mid-
    /// utterance); a stale partial is a pause, and the
    /// seconds-since-speech rule covers it. The scene
    /// question is read from the operator's latest
    /// words, partial or final, and only while it is
    /// fresh — a scene question from a minute ago was
    /// answered and must not silence Auto forever.
    /// Endpoint (core-STT)
    /// calls never reach the on-device look loop, so
    /// these clocks only govern where they are stamped.
    private func autoVisionDecision() -> AutoVisionPolicy.Decision {
        let now = Date()
        let partialAge = now.timeIntervalSince(lastPartialChangeAt)
        let humanSpeaking =
            !liveTranscript.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
            && partialAge <= AutoVisionPolicy.normalEndpointSilenceSeconds
        let secondsSinceHumanSpeech = lastHumanSpeechAt.map {
            now.timeIntervalSince($0)
        } ?? .infinity
        let secondsSinceObservationSpoken = lastObservationSpokenAt.map {
            now.timeIntervalSince($0)
        }
        let sceneText = liveTranscript.isEmpty
            ? lastHumanText : liveTranscript
        let sceneQuestion = AutoVisionPolicy.isSceneQuestion(sceneText)
            && secondsSinceHumanSpeech
                < AutoVisionPolicy.sceneQuestionFreshSeconds
        return AutoVisionPolicy.decide(
            humanSpeaking: humanSpeaking,
            secondsSinceHumanSpeech: secondsSinceHumanSpeech,
            secondsSinceObservationSpoken: secondsSinceObservationSpoken,
            sceneQuestion: sceneQuestion)
    }

    /// One Watch observation, spoken as its own turn: the
    /// canned-turn path with the watch marker, so the
    /// transcript labels it GUS LOOKED — nobody spoke — and
    /// the pump's reply-side Shield scan applies to it like
    /// everything else GUS says. Stamps Auto's last-spoken
    /// clock (v0.99.0) whichever mode spoke it.
    private func speakWatchObservation(_ text: String) {
        lastObservationSpokenAt = Date()
        speakCannedLocalTurn(transcript: nil, canned: text, watchObservation: true)
    }

    // MARK: - First-launch look (v0.80.0)

    /// The wake-up look's bookkeeping: the wait-for-a-
    /// quiet-moment task, the once-per-session latch, and
    /// the vision-off note's own latch — the note is the
    /// record of the graceful path, and it is written once
    /// however many doors report the same closed camera.
    private var firstLaunchLookTask: Task<Void, Never>?
    private var firstLaunchLookStarted = false
    private var firstLaunchVisionOffNoted = false

    /// The wake-up look's ask: a person, briefly, with the
    /// specific detail the greeting needs — the Balanced
    /// tier's frame, a greeter's prompt (the Watch tiers'
    /// prompts are ambient-scene asks; this one looks at
    /// a PERSON, on purpose).
    private static let firstLaunchLookPrompt = "Describe the person in this photo briefly — what they look like, and anything specific that stands out, like the color of their shirt or what is around them."

    /// The greeting the look feeds: a stage direction, in
    /// the connect greeting's own shape (no transcript —
    /// nobody spoke; the brain words the hello from what
    /// the engine reported seeing).
    private static func firstLaunchGreetingInstruction(observation: String) -> String {
        // v0.81.0: weave, don't caption. The v0.80.1 field
        // greeting glued a photo caption to a stock opener
        // ("…How can I assist you today? Man in front of a
        // grandfather clock."). The observation is what
        // Gus NOTICED, and the hello must say it the way a
        // person would — inside the greeting, addressed to
        // them, never as a description of a photo.
        "You have just woken up for the very first time, and through the camera you can see the person who just launched you. What you noticed: \(observation) Greet them like a person meeting someone and noticing them: weave ONE specific thing you noticed into the hello itself, spoken TO them — never as a caption or description ('I see a man…', 'Man in front of…'), and never a stock opener ('Welcome to our call', 'How can I assist you today'). Say you're glad to meet them and invite them to talk — two or three short sentences, warm, in character."
    }

    /// The pre-warm (the spec's note): once camera
    /// permission lands at the pre-prompt — before the
    /// call even connects — the front camera starts, so
    /// frames are already flowing when the look runs and
    /// the first frame isn't a cold start's wait. The
    /// capture is the Watch controller, borrowed: the
    /// look stops it when it is done, and stopWatch (every
    /// call ending runs it) stops it if the call ends
    /// first. Nothing is recorded; frames live in memory
    /// only, exactly as Watch's do.
    func prewarmFirstLaunchCamera() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        watchCapture.start(mode: .front)
    }

    /// The graceful path, recorded: the camera was
    /// declined or skipped at the pre-prompt, so the first
    /// hello happens by voice alone — the connect greeting
    /// is already the warm hello — and the transcript
    /// says Vision can be switched on later. Never a dead
    /// end, and never silent about what didn't happen.
    func noteFirstLaunchVisionOff() {
        guard !firstLaunchVisionOffNoted else { return }
        firstLaunchVisionOffNoted = true
        watchCapture.stop()
        appendPhotoEntry(
            imageData: nil,
            note: "Vision stayed off for the first hello — Gus can look later any time, from the Vision button on the call screen.")
    }

    /// The wake-up look's door (CallView's first-launch
    /// flow calls it the moment the call is live). Runs
    /// ONCE per session, on-device only — a Core first
    /// launch simply skips it (the pre-warmed camera is
    /// stopped, nothing noted: the moment's shape there
    /// is the core's own). The doors are checked in the
    /// order a person would check them, exactly as the
    /// on-device Watch checks them: the Settings kill
    /// switch, the pair's presence (the bootstrap's silent
    /// download may still be landing — then the hello
    /// stands alone and the note says why), then the
    /// camera's own permission, asked in context if the
    /// pre-prompt somehow didn't settle it. Every shut
    /// door lands on the same graceful note.
    func runFirstLaunchLook() {
        guard !firstLaunchLookStarted else { return }
        firstLaunchLookStarted = true
        // v0.81.0: the picker tells the truth. The wake-up
        // look runs at Balanced (FirstLaunch.greetingQuality)
        // whatever the stored pick says, so through v0.80.1
        // the call screen's Quick/Balanced/Detailed control
        // could show Quick while the greeting look ran
        // Balanced (Glenn's field shot). First launch is
        // the one moment overwriting the pick costs
        // nothing — there is no settled preference yet —
        // so the stored pick becomes the tier actually
        // used, and Watching continues at that tier.
        WatchQuality.current = FirstLaunch.greetingQuality
        guard transport == .local, phase == .live else {
            watchCapture.stop()
            return
        }
        guard VisionSettings.enabled,
              ActiveBrain.bestVisionEntry() != nil
        else {
            noteFirstLaunchVisionOff()
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startFirstLaunchLook()
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard granted, self.phase == .live else {
                    self.noteFirstLaunchVisionOff()
                    return
                }
                self.startFirstLaunchLook()
            }
        case .denied, .restricted:
            noteFirstLaunchVisionOff()
        @unknown default:
            noteFirstLaunchVisionOff()
        }
    }

    /// Wait for a front frame AND a quiet call, then look.
    /// The quiet is the Watch look's discipline, unchanged:
    /// a look only starts into a listening call — the
    /// connect greeting owns the first seconds, and
    /// dropping the brain mid-greeting to look would cut
    /// the very hello this build exists for. The wait is
    /// bounded (~20 s): no quiet moment, no look — the
    /// hello already landed by voice, which is the spec's
    /// own fallback ordering (greeting first, the specific
    /// comment a beat later — or not at all, never dead
    /// air while a look hunts for silence).
    private func startFirstLaunchLook() {
        watchCapture.start(mode: .front)
        firstLaunchLookTask = Task { [weak self] in
            var frame: CGImage?
            var quiet = false
            for _ in 0..<80 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.phase == .live, self.transport == .local
                else { return }
                if frame == nil {
                    frame = self.watchCapture.latestFrame(for: .front)
                }
                quiet = self.corePhase == "listening"
                    && self.localGenerationDone && !self.gusSpeaking
                if frame != nil && quiet { break }
            }
            guard let self else { return }
            guard let frame, quiet else {
                self.watchCapture.stop()
                return
            }
            self.performFirstLaunchLook(frame: frame)
        }
    }

    /// One look, with the Watch look's swap discipline
    /// verbatim: the kept conversation brain is DROPPED
    /// before the pair loads (the two models never hold
    /// the phone's memory together), the engine slot is
    /// marked owned (watchLookInFlight — so a turn the
    /// person speaks mid-look is HELD and dispatched on
    /// completion, exactly as during a Watch look), and
    /// the greeting turn that follows reloads the brain
    /// through beginLocalTurn's existing path. The answer
    /// comes back as the greeting's stage direction — the
    /// engine only reports what it saw; Gus words the
    /// hello. A failed look is a transcript note, never a
    /// silence: the hello already stood, and the note
    /// names the way back in.
    private func performFirstLaunchLook(frame: CGImage) {
        let entry = ActiveBrain.bestVisionEntry() ?? GUSModelManifest.brainVision
        guard let projectorURL = ModelStore.projectorURL(for: entry),
              let encoded = WatchFrameEncoder.encode(frame)
        else {
            watchCapture.stop()
            return
        }
        watchCapture.stop()
        watchLookInFlight = true
        localBrain = nil
        VisionTrail.note("first-launch-engine-start")
        Task { [weak self] in
            var engine: VisionDescribing? = LlamaVisionEngine()
            let result = await engine!.describe(
                image: encoded.data,
                prompt: Self.firstLaunchLookPrompt,
                modelURL: ModelStore.fileURL(for: entry),
                projectorURL: projectorURL,
                maxLongEdge: FirstLaunch.greetingQuality.frameMaxLongEdge)
            engine = nil
            guard let self else { return }
            self.watchLookInFlight = false
            switch result {
            case .success(let answer):
                VisionTrail.note("first-launch-engine-answered")
                let text = answer.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if !text.isEmpty, self.phase == .live {
                    self.beginLocalTurn(
                        input: Self.firstLaunchGreetingInstruction(observation: text),
                        transcript: nil)
                }
            case .failure(let error):
                VisionTrail.note("first-launch-\(error.trailLine)")
                if self.phase == .live {
                    self.appendPhotoEntry(
                        imageData: nil,
                        note: "Gus tried to look just now and couldn't — the hello stands, and Vision is on the call screen whenever you want it.")
                }
            }
            self.dispatchHeldWatchTurn()
        }
    }

    /// The held turn goes through the normal door the
    /// moment no look owns the slot — Shield gate first,
    /// exactly as if it had just been spoken. The brain
    /// the look dropped is reloaded first (answerLocally's
    /// own guard asks for a loaded brain; beginLocalTurn
    /// would reload it a breath later regardless).
    private func dispatchHeldWatchTurn() {
        guard let held = watchHeldTurn else { return }
        watchHeldTurn = nil
        guard phase == .live, transport == .local else { return }
        answerLocally(held)
    }

    /// Reload the conversation brain with retries
    /// (v0.86.0). Root cause of the field failure:
    /// a Watch look drops the brain and loads the
    /// vision pair; the first turn after the look
    /// reloads the brain while the vision engine's
    /// memory is still being released, and the load
    /// fails under memory pressure. Through v0.85.0
    /// that single failure asked the operator to
    /// repeat themselves. Now the heard turn is
    /// QUEUED: reload retries with a breath between
    /// attempts while memory settles, and the turn
    /// answers automatically. Only genuine repeated
    /// failure surfaces — with the heard words kept
    /// visible in the transcript, never lost.
    private func reloadLocalBrainWithRetry(
        heardText: String?, then: @escaping () -> Void
    ) {
        Task { [weak self] in
            for attempt in 0..<4 {
                guard let self, self.phase == .live else { return }
                if self.localBrain != nil { then(); return }
                if let loaded = LocalBrain.loadWithFallback(
                       personaID: LocalBrain.activeStarter?.id) {
                    self.localBrain = loaded.brain
                    if let receipt = loaded.receipt {
                        self.appendPhotoEntry(imageData: nil, note: receipt)
                    }
                    then()
                    return
                }
                if attempt < 3 {
                    try? await Task.sleep(
                        nanoseconds: UInt64(400_000_000 * (attempt + 1)))
                }
            }
            guard let self, self.phase == .live else { return }
            if let heardText, !heardText.isEmpty {
                self.appendPhotoEntry(
                    imageData: nil,
                    note: "GUS heard \u{201C}\(heardText)\u{201D} but its brain couldn't reload to answer it. Your words are kept here — say them once more when you're ready.")
            } else {
                self.appendPhotoEntry(
                    imageData: nil,
                    note: "GUS's brain couldn't reload just now — say that once more.")
            }
            self.corePhase = "listening"
        }
    }

    /// Both cameras, one look (v0.86.0): the front
    /// and back frames stitched side by side into a
    /// single image the vision engine reads in one
    /// call — left is front, right is back, and the
    /// observation prompt's task scoping is unchanged.
    private static func stitchSideBySide(_ frames: [CGImage]) -> CGImage? {
        guard frames.count == 2 else { return frames.first }
        let height = max(frames[0].height, frames[1].height)
        let width = frames[0].width + frames[1].width
        guard let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return frames[0] }
        ctx.draw(frames[0], in: CGRect(
            x: 0, y: 0, width: frames[0].width, height: height))
        ctx.draw(frames[1], in: CGRect(
            x: frames[0].width, y: 0,
            width: frames[1].width, height: height))
        return ctx.makeImage()
    }

    // MARK: - Vision-brain gate (v0.86.0)

    /// Accept the offer: borrow Vision for this
    /// session (or keep it, when keep is true — the
    /// persona's assignment becomes Vision for good),
    /// then start what was asked for. A missing pair
    /// downloads inline and Watching starts when it
    /// lands — no Settings trip either way.
    func acceptVisionBrainOffer(keep: Bool) {
        guard let offer = visionBrainOffer else { return }
        visionBrainOffer = nil
        if keep, let personaID = LocalBrain.activeStarter?.id {
            PersonaBrainAssignment.setBrainID(
                (ActiveBrain.bestVisionEntry() ?? GUSModelManifest.brainVision).id,
                forPersona: personaID)
        } else {
            ActiveBrain.temporaryVisionOverride = true
        }
        localBrain = nil
        if offer.needsDownload {
            appendPhotoEntry(
                imageData: nil,
                note: "Downloading the Everyday vision brain — Watching starts when it lands.")
            ModelLibrary.shared.download(GUSModelManifest.brainVision)
            visionDownloadWatchTask?.cancel()
            visionDownloadWatchTask = Task { [weak self] in
                for _ in 0..<1800 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, self.phase == .live else { return }
                    if ModelStore.isPresent(GUSModelManifest.brainVision) {
                        self.finishVisionOffer(photoData: offer.photoData)
                        return
                    }
                }
            }
            return
        }
        finishVisionOffer(photoData: offer.photoData)
    }

    private func finishVisionOffer(photoData: Data?) {
        if let photoData {
            describePhotoLocally(photoData)
        } else {
            startLocalWatch()
        }
    }

    /// Decline: Watching stays off, plain words, no
    /// error state — the operator chose their brain.
    func declineVisionBrainOffer() {
        guard visionBrainOffer != nil else { return }
        visionBrainOffer = nil
        let words = "Watching stayed off — this brain can't see, and that's fine. The camera is yours until you say otherwise."
        watchNotice = words
        appendPhotoEntry(imageData: nil, note: words)
    }

    /// The borrow ends with the call: resolution
    /// returns to the saved picks exactly as they
    /// stood, and the kept brain is dropped so the
    /// next call loads the restored one.
    private func restoreVisionBorrow() {
        visionDownloadWatchTask?.cancel()
        visionDownloadWatchTask = nil
        visionBrainOffer = nil
        if ActiveBrain.temporaryVisionOverride {
            ActiveBrain.temporaryVisionOverride = false
            localBrain = nil
        }
    }

    /// A photo looked at on-device (v0.86.0): the
    /// vision pair answers, spoken through the canned
    /// turn path, transcript carrying "[Photo]".
    private func describePhotoLocally(_ data: Data) {
        let entry = VisionRouting.activeVisionEntry() ?? GUSModelManifest.brainVision
        guard let projectorURL = ModelStore.projectorURL(for: entry) else {
            appendPhotoEntry(
                imageData: data,
                note: "The Everyday vision brain isn't ready yet — its download may still be landing.")
            return
        }
        appendPhotoEntry(imageData: data, note: "Photo looked at on this iPhone — it never left the phone.")
        localBrain = nil
        Task { [weak self] in
            var engine: VisionDescribing? = LlamaVisionEngine()
            let result = await engine!.describe(
                image: data,
                prompt: "Describe what you see in this photo, briefly and specifically.",
                modelURL: ModelStore.fileURL(for: entry),
                projectorURL: projectorURL)
            engine = nil
            guard let self, self.phase == .live else { return }
            switch result {
            case .success(let answer):
                let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                self.speakCannedLocalTurn(
                    transcript: "[Photo]",
                    canned: text.isEmpty ? "I looked, but couldn't make it out." : text)
            case .failure:
                self.speakCannedLocalTurn(
                    transcript: "[Photo]",
                    canned: "I tried to look at that photo and couldn't — try once more.")
            }
        }
    }

    // MARK: - Vision modes (v0.82.0)

    /// Pick a vision mode from the call screen's bar.
    /// The pick persists (VisionMode.current) and lands
    /// on the next look and the next turn — mid-call,
    /// no restart, the quality pick's own discipline.
    /// Core calls sync the steering into the core's
    /// persona context so the Mac brain stays on task.
    func setVisionMode(_ mode: VisionMode) {
        visionMode = mode
        VisionMode.current = mode
        if transport == .core {
            Task { await syncCorePersonaContext() }
        }
    }

    /// Pin a task — from the pin sheet, a long-pressed
    /// transcript line, or the operator's own voice.
    /// The read-back is REQUIRED (Glenn's mishear
    /// guard): on-device it is spoken as a canned turn;
    /// the transcript note records it either way.
    func pinVisionTask(_ rawTask: String, transcript: String?) {
        let task = rawTask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { return }
        pinnedTask = task
        // Incognito pins do not persist (v0.86.0):
        // the pin steers this call from memory and
        // dies with it, like everything incognito.
        if !IncognitoMode.shared.isOn {
            VisionMode.setPinnedTask(
                task, forPersona: LocalBrain.activeMemoryPersonaID)
        }
        setVisionMode(.pinned)
        watchSchedule.reset()
        if transport == .local, phase == .live {
            speakCannedLocalTurn(
                transcript: transcript,
                canned: VisionMode.readBackLine(task: task))
        } else {
            appendPhotoEntry(
                imageData: nil,
                note: VisionMode.readBackLine(task: task))
        }
    }

    /// Unpin: back to Listen, the task words kept in
    /// storage (re-pinning the same task is one tap in
    /// the sheet) but no longer steering anything.
    func unpinVisionTask(transcript: String?) {
        pinnedTask = ""
        if !IncognitoMode.shared.isOn {
            VisionMode.setPinnedTask(
                "", forPersona: LocalBrain.activeMemoryPersonaID)
        }
        setVisionMode(.listen)
        if transport == .local, phase == .live {
            speakCannedLocalTurn(
                transcript: transcript,
                canned: "Unpinned. I'm listening — ask me about what the camera sees any time.")
        } else {
            appendPhotoEntry(imageData: nil, note: "Pinned task cleared — Listen mode.")
        }
    }

    private func beginWatch(sessionId id: String) {
        Task {
            do {
                let result = try await client.voiceSessionWatch(
                    sessionId: id, on: true, cameras: watchMode.cameraNames)
                guard result.ok else {
                    watchNotice = result.detail
                    appendPhotoEntry(imageData: nil, note: result.detail)
                    return
                }
            } catch {
                let words = "Watching couldn't start — \(error.localizedDescription)"
                watchNotice = words
                appendPhotoEntry(imageData: nil, note: words)
                return
            }
            // The call may have ended while the core was
            // answering: then the watch is undone at once,
            // not left running into a dead session.
            guard phase == .live, sessionId == id else {
                _ = try? await client.voiceSessionWatch(
                    sessionId: id, on: false, cameras: [])
                return
            }
            watchOn = true
            watchNotice = nil
            watchBothSupported = WatchCaptureController.isMultiCamSupported
            watchCapture.onEffectiveModeChange = { [weak self] mode in
                Task { @MainActor in self?.watchFellBack(to: mode) }
            }
            watchCapture.onFailure = { [weak self] words in
                Task { @MainActor in
                    guard let self else { return }
                    self.watchNotice = words
                    self.appendPhotoEntry(imageData: nil, note: words)
                    self.stopWatch(announce: false)
                }
            }
            watchCapture.start(mode: watchMode)
            refreshWatchTorch()
            appendPhotoEntry(
                imageData: nil,
                note: "Watching on — GUS can see what the \(watchMode.label) sees. Frames aren't saved.")
            startWatchSampler()
            // The first frame as soon as the capture has one
            // to give (conversion takes a beat to land).
            Task {
                try? await Task.sleep(nanoseconds: 750_000_000)
                await self.uploadWatchFrames(turnRefresh: false)
            }
        }
    }

    /// Both cameras were asked for and this phone couldn't
    /// run them together on the day: the controller fell
    /// back to one camera — the call screen hears about it
    /// in the transcript, and the core's camera list is
    /// corrected to match what is actually streaming.
    private func watchFellBack(to mode: WatchCameraMode) {
        guard watchOn else { return }
        watchMode = mode
        if transport == .local { watchSchedule.reset() }
        refreshWatchTorch()
        appendPhotoEntry(
            imageData: nil,
            note: "This iPhone can't run both cameras at once right now — watching with the \(mode.label).")
        if let id = sessionId {
            Task {
                _ = try? await client.voiceSessionWatch(
                    sessionId: id, on: true, cameras: mode.cameraNames)
            }
        }
    }

    /// Watch off: capture stops, the sampler stops, the
    /// torch dies with the camera, and the core is told to
    /// drop the eyes it holds. Announced in the transcript
    /// only for the operator's own toggle — a call ending
    /// (endCall / fail) stops the watch silently, because
    /// the call's own ending is the announcement there.
    private func stopWatch(announce: Bool) {
        let wasOn = watchOn
        watchOn = false
        watchSamplerTask?.cancel()
        watchSamplerTask = nil
        // The on-device look loop stops with the watch. A
        // look already in flight is NOT cut: the engine
        // call is bounded by its own watchdog, its
        // completion clears the flag and dispatches any
        // held turn, and its observation is simply never
        // spoken into a watch that is off.
        watchLookTask?.cancel()
        watchLookTask = nil
        // The first-launch look's wait dies with any watch
        // stop too (v0.80.0): every call ending runs this,
        // so a pre-warmed camera and its pending look can
        // never outlive the call they belonged to.
        firstLaunchLookTask?.cancel()
        firstLaunchLookTask = nil
        watchSchedule.reset()
        watchCapture.stop()
        watchTorchOn = false
        watchSuspended = false
        if announce { watchNotice = nil }
        guard wasOn else { return }
        if let id = sessionId {
            Task {
                _ = try? await client.voiceSessionWatch(
                    sessionId: id, on: false, cameras: [])
            }
        }
        if announce {
            appendPhotoEntry(imageData: nil, note: "Watching off.")
        }
    }

    /// Flip / Both from the call screen: the capture
    /// rebuilds around the new mode, the core's camera list
    /// is re-posted to match, and the torch's usability is
    /// recomputed (the front camera has no torch to offer).
    func setWatchMode(_ newMode: WatchCameraMode) {
        guard newMode != watchMode else { return }
        watchMode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: "gus.watch.camera")
        if watchOn {
            appendPhotoEntry(
                imageData: nil,
                note: "Watching the \(newMode.label) now — snapshots come from there. Frames aren't saved.")
        }
        // A new camera is a new scene: the on-device
        // schedule owes it a first look, not a comparison
        // against the other lens's room.
        if transport == .local { watchSchedule.reset() }
        guard watchOn else { return }
        watchCapture.setMode(newMode)
        refreshWatchTorch()
        if let id = sessionId {
            Task {
                _ = try? await client.voiceSessionWatch(
                    sessionId: id, on: true, cameras: newMode.cameraNames)
            }
        }
        VoiceFailureLog.shared.recordInfo("Watch camera: \(newMode.rawValue).")
    }

    func setWatchTorch(_ on: Bool) {
        if watchCapture.setTorch(on) {
            watchTorchOn = on
        }
    }

    private func refreshWatchTorch() {
        let backActive = watchMode == .back || watchMode == .both
        watchTorchUsable = backActive && watchCapture.backTorchAvailable
        if !watchTorchUsable && watchTorchOn {
            _ = watchCapture.setTorch(false)
            watchTorchOn = false
        }
    }

    /// The baseline sampler: while watching, a fresh frame
    /// set every 12 s. Suspended (backgrounded) ticks are
    /// skipped — no capture runs while the app is away, so
    /// there is nothing new to send.
    private func startWatchSampler() {
        watchSamplerTask?.cancel()
        watchSamplerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: Self.watchSampleSeconds * 1_000_000_000)
                guard let self, self.watchOn, self.phase == .live,
                      !self.watchSuspended else { continue }
                await self.uploadWatchFrames(turnRefresh: false)
            }
        }
    }

    /// Send the capture's latest frame for each live camera
    /// to the core as the session's eyes. Fire-and-forget by
    /// design: a frame that fails to land is superseded by
    /// the next one seconds later, and the core refuses
    /// frames for a call that has ended — neither is worth
    /// words on the call screen. Frames are encoded here,
    /// in memory, from the capture's stored images: nothing
    /// is written to any file, in any mode, incognito
    /// included (an incognito Core call's frames travel to
    /// the Mac exactly like its audio — the v0.34.0
    /// boundary — and are kept nowhere).
    func uploadWatchFrames(turnRefresh: Bool) async {
        guard watchOn, transport == .core, let id = sessionId else { return }
        if VisionMode.captureFlashEnabled { captureFlashSeq += 1 }
        for slot in watchMode.slots {
            guard let image = watchCapture.latestFrame(for: slot),
                  let encoded = WatchFrameEncoder.encode(image)
            else { continue }
            _ = try? await client.voiceSessionWatchFrame(
                sessionId: id, camera: slot.rawValue,
                image: encoded.data, hash: encoded.hash,
                turnRefresh: turnRefresh)
        }
    }

    /// The app left the foreground mid-watch: the capture
    /// session stops — the camera is OFF while the app is
    /// away. The call itself keeps running on its
    /// background-audio mode, as it always has; only the
    /// eyes close. The core keeps the last frames it held
    /// (memory only, dropped at Watch-off or call end); on
    /// return, a fresh frame replaces them at once.
    private func handleWatchBackground() {
        guard watchOn, !watchSuspended else { return }
        watchSuspended = true
        watchCapture.suspend()
        VoiceFailureLog.shared.recordInfo(
            "Watch suspended — the app left the foreground; the camera is off and sampling paused.")
    }

    private func handleWatchForeground() {
        guard watchOn, watchSuspended else { return }
        watchSuspended = false
        guard phase == .live else { return }
        watchCapture.resume()
        Task { await self.uploadWatchFrames(turnRefresh: false) }
        VoiceFailureLog.shared.recordInfo(
            "Watch resumed — the app is back in the foreground.")
    }

    /// Endpoint mode: convert a mic buffer to 16 kHz mono
    /// PCM16 and post ~100 ms chunks to the core. Runs on the
    /// audio tap's thread; the converter and accumulator are
    /// only touched there and in stopHearing.
    private func accumulatePCM(_ buffer: AVAudioPCMBuffer) {
        guard let converter = pcmConverter, let target = Self.pcmTargetFormat else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, let channels = out.int16ChannelData else { return }
        pendingPCM.append(Data(bytes: channels[0], count: Int(out.frameLength) * 2))
        if pendingPCM.count >= 3200, let id = sessionId {
            let chunk = pendingPCM
            pendingPCM.removeAll()
            Task { _ = try? await client.voiceSessionAudio(sessionId: id, chunk: chunk) }
        }
    }

    private func handleTranscript(_ text: String, isFinal: Bool) {
        if isEcho(text) { return }
        // Auto vision's human-speech clock (v0.99.0):
        // stamped here, after the echo guard (GUS's own
        // voice is never the operator talking) and
        // before the push-to-talk split (held speech is
        // speech too). Only a CHANGED partial or a final
        // stamps — a recognizer repeating a stale
        // partial is a pause, not more talking.
        let heard = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if !heard.isEmpty, isFinal || text != lastPartialText {
            lastHumanSpeechAt = Date()
            lastHumanText = heard
        }
        // Push to talk (v0.41.0): the echo guard above has
        // already run — it is unchanged in this mode — but
        // from here the paths divide. In push-to-talk a
        // transcript never dispatches and never barges in:
        // the hold button is the only door a turn takes.
        if inputMode == .pushToTalk {
            handlePushToTalkTranscript(text, isFinal: isFinal)
            return
        }
        liveTranscript = text
        if !isFinal, text != lastPartialText {
            lastPartialText = text
            lastPartialChangeAt = Date()
        }
        // Barge-in: the operator talking over a reply cuts it —
        // locally at once, and on the core so unfetched
        // sentences are dropped unsaid. On-device, the same cut
        // also stops the local brain mid-generation. Since
        // v0.18.0 the cut is DEBOUNCED for partials: a final
        // cuts at once (it is a complete utterance), but a
        // partial must be sustained (bargeInConfirmed) — one
        // stray partial is how residual echo and recognizer
        // fragments used to cut GUS mid-sentence even with the
        // echo guard and, before it, Glenn muting after every
        // sentence he spoke (2026-11-26 field report).
        if gusSpeaking && !text.isEmpty {
            if isFinal || bargeInConfirmed(text) {
                bargeCandidateText = ""
                cutSpeech()
                if transport == .local { interruptLocalAnswer() }
                if let id = sessionId {
                    Task { _ = try? await client.voiceSessionInterrupt(sessionId: id) }
                }
            }
        } else if !gusSpeaking {
            bargeCandidateText = ""
        }
        if isFinal {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            liveTranscript = ""
            liveReplyText = ""
            lastPartialText = ""
            if !trimmed.isEmpty {
                dispatchSpokenFinal(trimmed)
            }
        }
    }

    /// One completed spoken utterance takes its turn —
    /// THE doors a spoken final walks through, shared
    /// verbatim by the recognizer's finals, the watchdog's
    /// synthesized finals, and (v0.41.0) a push-to-talk
    /// release: on-device, the Shield gate in answerLocally
    /// scans the words before the brain sees them; on the
    /// core, the persona context is brought current and
    /// the Watch frame refreshed before the transcript
    /// goes up, and the core Shield-scans server-side.
    private func dispatchSpokenFinal(_ text: String) {
        // Spoken hang-up (v0.91.5), Dog Companion guard: the
        // session runs unattended beside a crate, so only a
        // Gus-addressed farewell ends it. A bare "hang up"
        // is room sound — the television — logged and met
        // with silence, never dispatched to the core (whose
        // classifier would end the call on it). An addressed
        // farewell falls through: on-device answerLocally
        // says goodbye and ends; on the core the voice
        // channel does, and the poll's endCall() delivers
        // the dog report either way.
        if dogSessionActive, SpokenHangUp.isHangUp(text),
           !SpokenHangUp.isAddressedHangUp(text) {
            noteDogHeard(text)
            return
        }
        noteAvatarAction(in: text)
        if transport == .local {
            answerLocally(text)
        } else if sttMode == "local", let id = sessionId {
            Task {
                // Persona (v0.40.0): the core's
                // context is brought current first
                // (see sendTypedMessage).
                await self.syncCorePersonaContext()
                // Watch (v0.37.0): the fresh frame
                // goes FIRST, awaited — the core's
                // eyes are current before the turn
                // runs (see sendTypedMessage). A
                // no-op unless Watch is on.
                await self.uploadWatchFrames(turnRefresh: true)
                _ = try? await client.voiceSessionTranscript(sessionId: id, text: text)
            }
        }
    }

    // MARK: - Push to talk (v0.41.0)

    /// Push-to-talk's transcript handling: the recognizer
    /// runs exactly as in a hands-free call — same
    /// partials, same finals, same restarts — but its
    /// words go nowhere on their own. While the operator
    /// holds the button, finals append to the capture and
    /// partials extend it on the live strip; while they
    /// don't, words are display-only and a final simply
    /// clears the strip. Barge-in lives on the button's
    /// press, not here: stray noise over GUS's speech cuts
    /// nothing in this mode, which is the point of the
    /// mode. The release (endPushToTalk) is the one
    /// dispatch.
    private func handlePushToTalkTranscript(_ text: String, isFinal: Bool) {
        if isFinal {
            if pttHolding {
                let segment = pttEffectiveText(text)
                if !segment.isEmpty {
                    pttCapturedText = pttCapturedText.isEmpty
                        ? segment
                        : pttCapturedText + " " + segment
                }
            }
            // The run is over and the recognizer restarts
            // clean (the result handler does), so the next
            // run's words carry no baseline.
            pttBaselineText = ""
            pttPartialText = ""
            lastPartialText = ""
            liveTranscript = pttHolding ? pttCapturedText : ""
        } else {
            if text != lastPartialText {
                lastPartialText = text
                lastPartialChangeAt = Date()
            }
            if pttHolding {
                pttPartialText = pttEffectiveText(text)
                liveTranscript = [pttCapturedText, pttPartialText]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            } else {
                liveTranscript = text
            }
        }
    }

    /// A recognizer run's words, minus the baseline: the
    /// run's text as of the press is not the operator's
    /// held speech, so it is stripped by prefix. The
    /// recognizer occasionally revises a word it already
    /// reported, which can break the prefix — then the
    /// whole run text stands (a word or two of pre-press
    /// speech may ride along; the alternative, dropping
    /// held words, is worse).
    private func pttEffectiveText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pttBaselineText.isEmpty else { return trimmed }
        if trimmed == pttBaselineText { return "" }
        if trimmed.hasPrefix(pttBaselineText) {
            return String(trimmed.dropFirst(pttBaselineText.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    /// The hold begins: the call screen's push-to-talk
    /// button went down. While GUS is speaking, the press
    /// IS the barge-in — the same cut a voice barge-in
    /// makes (local playback stops, the local generation
    /// is interrupted, the core is told to drop its
    /// unfetched sentences), landed at once rather than
    /// after the debounce, because a thumb on a button is
    /// not a stray partial. The capture starts empty: the
    /// recognizer run's words so far become the baseline,
    /// and the turn is what is said from here.
    func beginPushToTalk() {
        guard phase == .live, inputMode == .pushToTalk, !pttHolding else { return }
        if gusSpeaking {
            cutSpeech()
            if transport == .local { interruptLocalAnswer() }
            if let id = sessionId {
                Task { _ = try? await client.voiceSessionInterrupt(sessionId: id) }
            }
        }
        pttHolding = true
        pttCapturedText = ""
        pttPartialText = ""
        pttBaselineText = lastPartialText
        bargeCandidateText = ""
        liveTranscript = ""
    }

    /// The hold ends: the button came up, and the captured
    /// words — the finalized segments plus the in-flight
    /// partial — dispatch as ONE turn through exactly the
    /// doors a spoken final takes (dispatchSpokenFinal).
    /// Nothing captured, nothing dispatched: a silent
    /// hold is not a turn. The capture clears either way.
    func endPushToTalk() {
        guard inputMode == .pushToTalk, pttHolding else { return }
        pttHolding = false
        let text = [pttCapturedText, pttPartialText]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        pttCapturedText = ""
        pttPartialText = ""
        pttBaselineText = ""
        liveTranscript = ""
        liveReplyText = ""
        lastPartialText = ""
        guard phase == .live, !text.isEmpty else { return }
        dispatchSpokenFinal(text)
    }

    /// A capture never survives its own hold — or its own
    /// call. Called at call start, end, and failure.
    private func resetPushToTalkCapture() {
        pttHolding = false
        pttCapturedText = ""
        pttPartialText = ""
        pttBaselineText = ""
    }

    /// Barge-in's confirmation (v0.18.0): is this partial a
    /// person sustaining speech over GUS, or a lone fragment?
    /// A cut is confirmed when a partial of at least two words
    /// is followed, at least 0.35 s after the first candidate,
    /// by another partial that grows the candidate or shares
    /// most of its words. A person talking over GUS keeps
    /// talking, so their partials sustain and the cut lands a
    /// beat later; a fragment — echo residue the word-overlap
    /// guard couldn't recognize, a recognizer stutter — stands
    /// alone and dies here. An unrelated new partial restarts
    /// the candidacy rather than confirming the old one.
    private func bargeInConfirmed(_ text: String) -> Bool {
        let words = Self.normalizedWords(text)
        guard words.count >= 2 else { return false }
        let now = Date()
        if !bargeCandidateText.isEmpty {
            let candidate = Self.normalizedWords(bargeCandidateText)
            if now.timeIntervalSince(bargeCandidateAt) >= 0.35,
               words.count > candidate.count
                || Self.wordOverlap(words, with: candidate) >= 0.5 {
                return true
            }
            if Self.wordOverlap(words, with: candidate) == 0 {
                bargeCandidateText = text
                bargeCandidateAt = now
            }
            return false
        }
        bargeCandidateText = text
        bargeCandidateAt = now
        return false
    }

    /// The end-of-speech watchdog (see the note at the
    /// recognizer properties): every quarter second, a live
    /// partial that has not changed for the endpoint
    /// patience while the call is listening — not thinking,
    /// not speaking, no local generation in flight — is
    /// dispatched as the utterance's final, and the
    /// recognizer restarts clean. The patience is the
    /// policy's (v0.99.0): 1.4 s ordinarily, 3.5 s when
    /// the fragment sounds like gathering thoughts, so a
    /// pause to think is not cut off as a finished turn.
    /// Barge-in is untouched: partials still cut speech the
    /// moment they land; this only supplies the final the
    /// system withholds.
    /// Hands-free only (v0.41.0): in push-to-talk a stale
    /// partial is a held thought, not an ended turn — the
    /// watchdog never synthesizes a final there; the
    /// button's release is the only dispatch.
    private func startWatchdog() {
        watchdogTask?.cancel()
        watchdogTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.phase == .live, self.sttMode == "local",
                      self.inputMode == .handsFree else { continue }
                let text = self.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty,
                      text == self.lastPartialText,
                      Date().timeIntervalSince(self.lastPartialChangeAt)
                        > AutoVisionPolicy.endpointSilenceSeconds(text),
                      self.corePhase == "listening",
                      !self.gusSpeaking,
                      self.transport == .core || self.localGenerationDone
                else { continue }
                self.lastPartialText = ""
                self.handleTranscript(text, isFinal: true)
                self.restartHearing()
            }
        }
    }

    /// The auto hang-up clock (v0.91.6) — the on-device
    /// mirror of the core session's idle rule. Started only
    /// for an on-device call under a timed pick; an Off
    /// pick and a Dog Companion session never start it, so
    /// those calls end only when the operator ends them.
    /// Silence means nothing is happening: GUS speaking or
    /// thinking, the operator's words arriving, a reply
    /// landing, Watch on (the watching is the activity —
    /// the core's rule), a held Shield prompt, or a
    /// push-to-talk hold all feed the clock. When the
    /// window runs out the call ends through endCall() —
    /// the End Call button's own path — with the reason
    /// left on the call screen in words. There is no
    /// session-length cap on-device and none is added: an
    /// on-device conversation that keeps talking may talk
    /// as long as it likes; only silence ends it, and only
    /// under a timed pick.
    private func startAutoHangUpClock() {
        autoHangUpTask?.cancel()
        autoHangUpTask = nil
        guard !dogSessionActive, let idleSeconds = autoHangUp.idleSeconds else { return }
        autoHangUpTask = Task { [weak self] in
            var lastActivityAt = Date()
            var lastTurnCount = self?.turns.count ?? 0
            var lastTranscript = self?.liveTranscript ?? ""
            var lastReply = self?.liveReplyText ?? ""
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, self.phase == .live, self.transport == .local,
                      !self.dogSessionActive else { return }
                let busy = self.gusSpeaking
                    || !self.localGenerationDone
                    || self.watchOn
                    || self.pendingShieldQuarantine != nil
                    || self.pttHolding
                    || self.turns.count != lastTurnCount
                    || self.liveTranscript != lastTranscript
                    || self.liveReplyText != lastReply
                lastTurnCount = self.turns.count
                lastTranscript = self.liveTranscript
                lastReply = self.liveReplyText
                if busy {
                    lastActivityAt = Date()
                } else if Date().timeIntervalSince(lastActivityAt) >= idleSeconds {
                    let minutes = Int(idleSeconds / 60)
                    self.speechNotice = "Call ended after \(minutes) minutes of silence — a live mic doesn't stay open on a quiet room. Auto hang-up in Settings can lengthen or turn off this ending."
                    self.endCall()
                    return
                }
            }
        }
    }

    // MARK: - On-device answers

    /// One on-device turn, through the Shield gate first
    /// (v0.15.7): the transcript is scanned BEFORE the brain
    /// sees it — a text scan at a turn boundary, never on the
    /// audio path. Block: the brain never sees the turn and a
    /// canned line is spoken instead. Quarantine (Standard
    /// posture): the turn is held for the operator's one-time
    /// override. Allow — and everything in Permissive, where
    /// the receipt keeps the would-be verdict: the turn
    /// proceeds exactly as before. Core-mode turns are not
    /// scanned here; the core runs its own Shield server-side.
    /// Shield OFF means no scan and no receipt at all.
    private func answerLocally(_ text: String) {
        // On-device Watch (v0.63.0): while a look owns the
        // engine slot, a spoken turn is HELD, never dropped
        // and never answered by a brain that isn't loaded —
        // it dispatches the moment the look completes
        // (dispatchHeldWatchTurn), through this same Shield
        // gate. The newest held words win, like the frames:
        // an earlier held fragment is a stale scene in
        // words.
        if watchLookInFlight {
            watchHeldTurn = text
            // v0.81.0: the hold ACKNOWLEDGES itself. A look
            // runs ~15 s; through v0.80.1 the screen kept
            // saying "Listening…" the whole hold, so a
            // question asked mid-look read as not heard at
            // all (Glenn's field report: "sometimes picks
            // up on what I'm saying and sometimes doesn't").
            // Thinking is the truth — the words landed and
            // the answer is queued behind the look.
            corePhase = "thinking"
            return
        }
        guard phase == .live else { return }
        // Spoken hang-up (v0.91.5): exact phrases only
        // (SpokenHangUp), answered with a brief goodbye
        // and the End Call button's own ending — no brain
        // turn, no kill switch. In a dog session only a
        // Gus-addressed farewell counts (dispatch already
        // filtered the bare forms; this is the same rule
        // for turns that arrive here held).
        if SpokenHangUp.isHangUp(text),
           !dogSessionActive || SpokenHangUp.isAddressedHangUp(text) {
            speakCannedLocalTurn(transcript: text, canned: "Goodbye.")
            endAfterGoodbyeTurnID = localTurnCounter
            return
        }
        // v0.81.0: the brain a look dropped is reloaded
        // HERE, never treated as a reason to drop the
        // turn. Through v0.80.1 this guarded on
        // localBrain != nil and returned silently — and
        // after every Watch observation the brain IS nil
        // (the look dropped it; speakWatchObservation
        // never reloads it), so the next thing the
        // operator said vanished without a transcript
        // row, a note, or an answer. That was the
        // intermittent hearing. beginLocalTurn reloads
        // too; doing it here keeps the Shield gate below
        // running against a live call either way.
        if localBrain == nil {
            // Queue, retry, answer (v0.86.0) — the
            // operator never repeats themselves on a
            // first reload failure. The re-entry runs
            // the Shield gate exactly once, after the
            // brain is back.
            corePhase = "thinking"
            reloadLocalBrainWithRetry(heardText: text) { [weak self] in
                self?.answerLocally(text)
            }
            return
        }
        guard pendingShieldQuarantine == nil else { return }
        if ShieldSettings.enabled {
            let scan = ShieldScanner.scan(text, posture: ShieldSettings.posture)
            recordShieldReceipt(scan, direction: .user)
            switch scan.verdict {
            case .block:
                speakShieldBlockedTurn(for: text)
                return
            case .quarantine:
                pendingShieldQuarantine = ShieldQuarantine(
                    text: text, ruleID: scan.primaryRuleID)
                corePhase = "listening"
                return
            case .allow:
                break
            }
        }
        // The session style hears the turn (v0.33.0) only
        // once Shield has let it through — a blocked turn
        // never reaches the brain, so it teaches the style
        // nothing either (an injection's "tell me more"
        // must not move the stance). Noted BEFORE the
        // answer composes, so a stance change or an offer
        // suppression lands in this turn's prompt.
        // Vision modes (v0.82.0): the operator's own
        // words can pin or unpin the watch task from
        // Listen — "Gus, pin a task: help me watch Wheel
        // of Fortune and solve it." Detected AFTER the
        // Shield gate (a blocked turn pins nothing) and
        // answered with the spoken read-back, never by
        // the brain: the pin is machinery, and its
        // confirmation must say exactly what was pinned.
        if let command = VisionMode.pinCommand(in: text) {
            switch command {
            case .pin(let task):
                pinVisionTask(task, transcript: text)
                return
            case .unpin where !pinnedTask.isEmpty:
                unpinVisionTask(transcript: text)
                return
            case .stayOnTask where !pinnedTask.isEmpty:
                speakCannedLocalTurn(
                    transcript: text,
                    canned: "Staying on it: \(pinnedTask).")
                return
            case .getBackToTask where !pinnedTask.isEmpty:
                PersonaSessionStyle.noteUserTurn(text)
                beginLocalTurn(
                    input: VisionMode.getBackInstruction(task: pinnedTask),
                    transcript: text)
                return
            default:
                break
            }
        }
        // Dog Companion (v0.89.0): sounds in the room —
        // the dog, the television, a door — are not a
        // conversation, and answering them is how the
        // field session ended up chatting about walks.
        // They are logged, soothed on cadence, and
        // otherwise met with silence. The owner breaks
        // through by addressing Gus by name or asking
        // for the report; pin commands above already
        // passed.
        if dogSessionActive {
            let lowered = text.lowercased()
            let ownerAddressing = lowered.contains("gus")
                || lowered.contains("report")
                || lowered.contains("how is")
                || lowered.contains("how's")
            if !ownerAddressing {
                noteDogHeard(text)
                return
            }
        }
        PersonaSessionStyle.noteUserTurn(text)
        beginLocalAnswer(text)
    }

    /// The operator's one-time override: the held turn goes to
    /// the brain as-is. The receipt from the original scan
    /// already records the quarantine — overriding does not
    /// rewrite it, and it buys this turn only: the same words
    /// in a new turn are scanned fresh.
    func overrideShieldQuarantine() {
        guard let held = pendingShieldQuarantine else { return }
        pendingShieldQuarantine = nil
        guard phase == .live else { return }
        // A look in flight holds the override too — it
        // dispatches with the held turns when the look
        // completes, still exactly once.
        if watchLookInFlight {
            watchHeldTurn = held.text
            return
        }
        // The operator's own override: the turn is theirs
        // again, and the session style hears it now (it was
        // not noted while held — see answerLocally).
        PersonaSessionStyle.noteUserTurn(held.text)
        beginLocalAnswer(held.text)
    }

    /// Drop the held turn: it never reaches the brain, and
    /// nothing is spoken — the prompt on screen already said
    /// why it was held.
    func dropShieldQuarantine() {
        pendingShieldQuarantine = nil
    }

    /// A blocked user turn still gets a spoken answer — the
    /// canned line, through the normal pump and the normal
    /// Kokoro path — and the turn is recorded with the canned
    /// reply attached, so the call screen shows what GUS
    /// stopped and what he said about it.
    private func speakShieldBlockedTurn(for text: String) {
        speakCannedLocalTurn(
            transcript: text,
            canned: "I stopped that — it matched a known injection pattern.")
    }

    /// Speak one locally-composed line as a complete turn:
    /// the transcript row, the phase, and the mouth, with
    /// nothing dispatched anywhere. Shared by the Shield
    /// block above and the camera turn's honest line below —
    /// both are cases where the app itself owes the operator
    /// an answer in words, out loud, on the record.
    /// v0.63.0: a Watch observation rides the same path
    /// with no transcript (nobody spoke) and the turn's
    /// watch marker set, so the call screen labels it
    /// GUS LOOKED, never a reply to words.
    private func speakCannedLocalTurn(transcript: String?, canned: String,
                                      watchObservation: Bool = false) {
        localTurnCounter += 1
        let turnID = localTurnCounter
        turns.append(VoiceSessionState.Turn(
            index: turns.count, kind: "voice", detail: "",
            transcript: transcript, replyText: nil, interrupted: false,
            photos: nil, watch: watchObservation ? true : nil))
        recordCallTurnsInChat()
        corePhase = "thinking"
        if localAnswerTask != nil {
            localBrain?.stop()
            localAnswerTask = nil
        }
        localSentenceQueue = [canned]
        preparedLineup = []
        localCompletedReply = canned
        localGenerationDone = true
        startLocalSpeechPump(turnID: turnID)
    }

    /// One on-device turn: the transcript is recorded at once,
    /// the brain streams its reply sentence by sentence into
    /// the pump, and the pump speaks them in order — thinking
    /// and speaking overlap, as they do on the core. A new
    /// turn supersedes an unfinished one: the old generation
    /// is stopped and awaited before the new one starts (the
    /// brain runs one generation at a time).
    private func beginLocalAnswer(_ text: String) {
        // Vision steering (v0.82.0): the pinned task and
        // (in Listen/Pinned) the latest silent
        // observation ride the brain's INPUT as a stage
        // direction; the transcript keeps the operator's
        // words exactly as spoken.
        var stageDirections: [String] = []
        // v0.100.16: a fresh board snapshot rides one
        // turn's input as a labeled stage direction; the
        // brain's history keeps it for the rest of the
        // call, and a Refresh hands it the new one.
        let boardStore = BoardCallContextStore.shared
        if let board = boardStore.snapshotText,
           boardStore.revision != boardContextSentRevision {
            boardContextSentRevision = boardStore.revision
            stageDirections.append(board)
        }
        if let steering = visionMode.steeringInstruction(
            task: pinnedTask,
            latestObservation: watchOn ? latestWatchObservation : nil) {
            stageDirections.append(steering)
        }
        if stageDirections.isEmpty {
            beginLocalTurn(input: text, transcript: text)
        } else {
            beginLocalTurn(
                input: stageDirections.joined(separator: "\n\n")
                    + "\n\nThey said: " + text,
                transcript: text)
        }
    }

    /// The turn engine, split from its transcript (v0.31.0):
    /// a normal answer is driven by — and recorded as — the
    /// operator's words; the connect-time GREETING is driven
    /// by a stage direction and records NO transcript (see
    /// greetLocally). Everything downstream — the pump, the
    /// reply-side Shield seam, barge-in — is shared verbatim.
    private func beginLocalTurn(input: String, transcript: String?) {
        // Session-style staleness (v0.33.0): the kept brain
        // was loaded with the prompt composed when it
        // loaded; a session-style change since (an offer
        // declined on the last turn, a length ask) makes it
        // stale in exactly the sense a persona pick does,
        // and it is dropped and reloaded here, between
        // turns — the connect path's own discipline, applied
        // mid-call. A reload that fails ends the turn
        // quietly rather than answering with the wrong
        // prompt; the next turn retries the load.
        if let kept = localBrain, !kept.isCurrent() {
            localBrain = nil
        }
        if localBrain == nil {
            // Same queue-and-retry (v0.86.0): a greeting
            // or get-back turn whose reload fails first
            // time retries instead of vanishing quietly.
            reloadLocalBrainWithRetry(heardText: transcript) { [weak self] in
                self?.beginLocalTurn(input: input, transcript: transcript)
            }
            return
        }
        guard let brain = localBrain, phase == .live else { return }
        localTurnCounter += 1
        let turnID = localTurnCounter
        turns.append(VoiceSessionState.Turn(
            index: turns.count, kind: "voice", detail: "",
            transcript: transcript, replyText: nil, interrupted: false))
        recordCallTurnsInChat()
        corePhase = "thinking"
        localSentenceQueue = []
        preparedLineup = []
        localCompletedReply = nil
        localGenerationDone = false
        startLocalSpeechPump(turnID: turnID)
        let previous = localAnswerTask
        if previous != nil { brain.stop() }
        localAnswerTask = Task { [weak self] in
            await previous?.value
            let reply = await brain.respond(to: input) { sentence in
                Task { @MainActor in
                    guard let self, self.localTurnCounter == turnID else { return }
                    self.localSentenceQueue.append(sentence)
                    // Fill the lineup the moment a sentence
                    // exists (v0.17.1; two deep since
                    // v0.17.4): when the pump is between
                    // sentences this starts the synthesis now
                    // instead of after the next pop; while a
                    // sentence plays, this tops the lineup up
                    // behind it, alongside the playback-start
                    // hook.
                    self.prepareNextLocalSentence()
                }
            }
            // Sentence hops were submitted before this one, and
            // the main actor runs them in order — by the time
            // this lands, the queue holds the whole reply.
            Task { @MainActor in
                guard let self, self.localTurnCounter == turnID else { return }
                // The session style hears the reply (v0.33.0):
                // a real turn's answer is scanned for the
                // depth offer, so the person's NEXT turn can
                // resolve it. The greeting (transcript nil)
                // answers nobody and is never noted.
                if transcript != nil {
                    PersonaSessionStyle.noteReply(reply)
                }
                self.localCompletedReply = reply
                self.localGenerationDone = true
            }
        }
    }

    /// The speech pump: drains the sentence queue through the
    /// resolved speech engine, then closes the turn out —
    /// reply text attached, phase back to listening.
    private func startLocalSpeechPump(turnID: Int) {
        localPumpTask?.cancel()
        localPumpTask = Task { [weak self] in
            guard let self else { return }
            var spokeFirstSentence = false
            var shieldCannedSpoken = false
            while !Task.isCancelled, self.localTurnCounter == turnID, self.phase == .live {
                if self.localSentenceQueue.isEmpty {
                    if self.localGenerationDone { break }
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    continue
                }
                let sentence = self.localSentenceQueue.removeFirst()
                // Shield on the way out (v0.15.7): the reply
                // sentence is scanned before the voice speaks
                // it. A blocked sentence is never spoken; one
                // canned line per turn says so, in its place.
                // The verdict normally comes from the
                // synthesize-ahead lineup (v0.17.1), which
                // scanned this sentence while the previous one
                // played; the pop consumes that verdict rather
                // than scanning twice — one scan, one receipt
                // per sentence either way. A sentence the
                // lineup never reached is scanned here, as
                // before.
                let sentenceBlocked: Bool
                if let head = self.preparedLineup.first, head.text == sentence {
                    sentenceBlocked = head.blocked
                    self.preparedLineup.removeFirst()
                } else {
                    sentenceBlocked = self.replySentenceBlocked(sentence)
                }
                if sentenceBlocked {
                    if !shieldCannedSpoken {
                        shieldCannedSpoken = true
                        self.corePhase = "speaking"
                        self.gusSpeaking = true
                        await self.speakText("I stopped part of that reply — it matched a known injection pattern.")
                        self.gusSpeaking = false
                    }
                    continue
                }
                self.corePhase = "speaking"
                self.gusSpeaking = true
                await self.speakText(sentence)
                self.gusSpeaking = false
                if !spokeFirstSentence {
                    spokeFirstSentence = true
                    // The voice plainly made it — retire the
                    // "getting your voice ready" note from
                    // call start.
                    if KokoroRuntime.shared.isReady { self.speechNotice = nil }
                }
            }
            guard self.localTurnCounter == turnID, self.phase == .live else { return }
            if let reply = self.localCompletedReply, let last = self.turns.indices.last {
                let t = self.turns[last]
                self.turns[last] = VoiceSessionState.Turn(
                    index: t.index, kind: t.kind, detail: t.detail,
                    transcript: t.transcript,
                    replyText: reply.isEmpty ? nil : reply,
                    interrupted: t.interrupted)
                self.localCompletedReply = nil
                // v0.84.0: the reply is settled — it joins
                // the text chat now, not at hang-up.
                self.recordCallTurnsInChat()
            }
            self.corePhase = "listening"
            // Spoken hang-up (v0.91.5): the goodbye has
            // been spoken — now the call ends, through
            // endCall() exactly as the button ends it
            // (finishDogSession's report included).
            if self.endAfterGoodbyeTurnID == turnID {
                self.endAfterGoodbyeTurnID = nil
                self.endCall()
            }
        }
    }

    /// Fill the synthesize-ahead lineup (v0.17.1; two deep
    /// since v0.17.4): scan the next unlined queue sentences
    /// — up to two waiting behind the one playing — and,
    /// for each allowed one, start its synthesis in the
    /// speech engine while the current sentence is still
    /// playing, so the next ones start speaking the moment
    /// their turn comes instead of after a full synthesis
    /// spent in silence. Called when a sentence starts
    /// playing and when a sentence lands in the queue. The
    /// lineup only ever extends the queue's unlined prefix,
    /// in order, so playback order is untouched; a blocked
    /// sentence is never synthesized — its recorded verdict
    /// waits in the lineup for the pump to act on at pop
    /// time, and the lineup fills in behind it, so one
    /// blocked sentence no longer drains the bench.
    /// A sentence started playing (v0.54.0): compute its
    /// viseme timeline and start its playback clock. One
    /// string scan per sentence, here on the main actor —
    /// pure arithmetic on text the engine already held, so
    /// the mouth's timing costs the audio path nothing.
    /// v0.70.0: when the synthesis carried its own
    /// phoneme timeline (Kokoro's result does — the real
    /// phonemes with the model's predicted durations),
    /// that timeline is laid first: it is the speech
    /// itself, not an estimate of it. The grapheme scan
    /// below remains for any sentence whose synthesis
    /// brought no timeline — and an empty phoneme layout
    /// (an alignment that did not reconcile) falls
    /// through to it as well, never to a frozen mouth.
    private func beginUtterance(text: String, duration: Double, timeline: KokoroSpeechTimeline?) {
        if let timeline {
            let timed = VisemeSync.segments(
                phonemes: timeline.phonemes,
                inputIds: timeline.inputIds,
                tokenFrames: timeline.tokenFrames,
                duration: duration)
            if !timed.isEmpty {
                utteranceVisemes = timed
                utteranceStartedAt = Date()
                return
            }
        }
        utteranceVisemes = VisemeSync.segments(for: text, duration: duration)
        utteranceStartedAt = Date()
    }

    private func prepareNextLocalSentence() {
        guard transport == .local, phase == .live else { return }
        while preparedLineup.count < preparedLineupDepth {
            let index = preparedLineup.count
            guard index < localSentenceQueue.count else { return }
            let next = localSentenceQueue[index]
            let blocked = replySentenceBlocked(next)
            preparedLineup.append((text: next, blocked: blocked))
            if !blocked {
                speaker.prepare(next)
            }
        }
    }

    /// Shield on the way out (v0.15.7): scan one reply
    /// sentence at the pump, before TTS — a turn-boundary text
    /// scan, milliseconds, never on the audio render path.
    /// Returns true only for a BLOCK verdict. A quarantined
    /// reply sentence is spoken anyway: for replies the
    /// receipt is the warning (fail-open-with-warning), and
    /// Strict posture has already mapped quarantine to block
    /// inside the scanner's posture mapping. Shield OFF: no
    /// scan, no receipt, never blocked.
    private func replySentenceBlocked(_ sentence: String) -> Bool {
        guard ShieldSettings.enabled else { return false }
        let scan = ShieldScanner.scan(sentence, posture: ShieldSettings.posture)
        recordShieldReceipt(scan, direction: .assistant)
        return scan.verdict == .block
    }

    /// The call's turns join the ONE conversation (v0.84.0).
    /// Through v0.83.0 they were memory-only in every mode —
    /// hang up and the text chat showed nothing of what was
    /// discussed (Glenn's field report). Now, on an
    /// ON-DEVICE call, each settled side of a turn is born
    /// into ChatHistoryStore as it lands: the operator's
    /// words when the turn opens, GUS's reply when the pump
    /// closes it — crash-safe per turn, never a call-end
    /// batch that a crash could take whole. A CORE call's
    /// turns are recorded core-side as they settle (the
    /// session service's recorder) and sync back as the
    /// same records; this method is local-only so no turn
    /// is ever born twice. Incognito closes the door
    /// exactly as it closes the receipt log: a turn settled
    /// while incognito is marked recorded and never written,
    /// even if incognito lifts later in the call. The
    /// greeting (no transcript, no look) stays out — on the
    /// core it is a segment, not a turn, and the two
    /// transports keep the same record. A Watch look's
    /// spoken comment joins as GUS's words; nobody's
    /// transcript is invented for it.
    private func recordCallTurnsInChat(includePartialReply: Bool = false) {
        guard transport == .local else { return }
        for turn in turns {
            if let transcript = turn.transcript, !transcript.isEmpty,
               !chatRecordedTranscripts.contains(turn.index) {
                chatRecordedTranscripts.insert(turn.index)
                if !IncognitoMode.shared.isOn {
                    _ = ChatHistoryStore.shared.appendLocal(
                        direction: "in", text: transcript,
                        // The on-device photo turn's "[Photo]"
                        // transcript carries no count on the
                        // turn itself; the count is one.
                        photos: turn.photos ?? (transcript == "[Photo]" ? 1 : 0))
                }
            }
            guard turn.transcript != nil || turn.watch == true else { continue }
            var reply = turn.replyText
            if (reply ?? "").isEmpty, includePartialReply,
               turn.index == turns.last?.index, !liveReplyText.isEmpty {
                // Hang-up / barge-in mid-reply: the sentences
                // already spoken are the record — the pump's
                // close-out will never run for this turn.
                reply = liveReplyText
            }
            if let reply, !reply.isEmpty,
               !chatRecordedReplies.contains(turn.index) {
                chatRecordedReplies.insert(turn.index)
                if !IncognitoMode.shared.isOn {
                    _ = ChatHistoryStore.shared.appendLocal(
                        direction: "out", text: reply)
                }
            }
        }
    }

    /// The call's one receipt seam (v0.34.0): in incognito
    /// the receipt is EPHEMERAL — the verdict is real and
    /// shown in the moment, but nothing is written to the
    /// persistent Shield log, so a call taken while
    /// incognito leaves no transcript-shaped trace behind.
    /// (v0.84.0: the call's turns DO join the chat
    /// transcript now — recordCallTurnsInChat above, and
    /// core-side for Core calls — under the same incognito
    /// gate this seam keeps.)
    private func recordShieldReceipt(_ scan: ShieldScanResult, direction: ShieldDirection) {
        if IncognitoMode.shared.isOn {
            ShieldReceiptLog.shared.recordEphemeral(scan, direction: direction)
        } else {
            ShieldReceiptLog.shared.record(scan, direction: direction)
        }
    }

    /// Barge-in's local half: stop the brain, drop every
    /// unsaid sentence, mark the turn interrupted. (cutSpeech
    /// has already silenced the engine itself.)
    private func interruptLocalAnswer() {
        // v0.84.0: flush first — the sentences already
        // spoken are the record, and the pump's close-out
        // below will never run for the cut turn.
        recordCallTurnsInChat(includePartialReply: true)
        localTurnCounter += 1
        localAnswerTask?.cancel()
        localAnswerTask = nil
        localPumpTask?.cancel()
        localPumpTask = nil
        localBrain?.stop()
        localSentenceQueue = []
        preparedLineup = []
        localGenerationDone = true
        if let last = turns.indices.last {
            let t = turns[last]
            turns[last] = VoiceSessionState.Turn(
                index: t.index, kind: t.kind, detail: t.detail,
                transcript: t.transcript, replyText: t.replyText,
                interrupted: true)
        }
        if phase == .live { corePhase = "listening" }
    }

    // MARK: - Speaking

    private func pollLoop() async {
        while !Task.isCancelled, phase == .live, let id = sessionId {
            // v0.40.0: a persona change made while the call
            // runs (another screen, the background) reaches
            // the core within a poll beat — see
            // syncCorePersonaContext. A no-op when nothing
            // changed, which is nearly every beat.
            await syncCorePersonaContext()
            if let state = try? await client.voiceSessionState(sessionId: id) {
                turns = state.turns
                corePhase = state.phase ?? corePhase
                if let notice = state.speechNotice { speechNotice = notice }
                if !state.active { endCall(); return }
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
    }

    private func playbackLoop() async {
        while !Task.isCancelled, phase == .live, let id = sessionId {
            guard let segment = try? await client.voiceSessionNextAudio(sessionId: id, afterSeq: lastSeq),
                  let seq = segment.seq else {
                try? await Task.sleep(nanoseconds: 300_000_000)
                continue
            }
            lastSeq = seq
            gusSpeaking = true
            await playSegment(segment)
            gusSpeaking = false
        }
    }

    /// Caretaker check-in line (v0.100.38): speak one
    /// question/prompt in the persona voice through
    /// the same door as replies, so captions, echo
    /// guard, and voice choice all stay one truth.
    func speakCaretakerLine(_ text: String) {
        liveReplyText = ""
        Task { await speakText(text) }
    }

    /// Speak one text segment through the resolved engine and
    /// wait for it to finish (or be cut) — shared by the core
    /// playback loop and the on-device sentence pump.
    private func speakText(_ rawText: String) async {
        // v0.85.0: the last door before the synthesizer and
        // the live transcript row — a stage direction
        // ("(avatar winks)") is neither spoken nor shown,
        // whichever transport produced the segment. A
        // segment that was ONLY an aside says nothing.
        let text = SpokenForm.collapseRepeats(SpokenForm.stripStageDirections(rawText))
        guard !text.isEmpty else { return }
        speakingText = text
        // The live transcript's GUS row (v0.23.0): this
        // sentence is starting to play — put its words on
        // screen now, in order, so the reply reads as it is
        // spoken. Both transports pass through here (the
        // local sentence pump and the core's text segments);
        // audio segments carry no text and add nothing.
        liveReplyText = liveReplyText.isEmpty ? text : liveReplyText + " " + text
        // A new sentence starts with a clean barge-in slate
        // (v0.18.0): a candidate left over from the previous
        // sentence can never confirm against this one's first
        // partials.
        bargeCandidateText = ""
        let failuresBefore = VoiceFailureLog.shared.failureCount
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            segmentContinuation = c
            speaker.speak(text) { [weak self] in
                Task { @MainActor in self?.resumeSegment() }
            }
        }
        // Playback-failure surfacing (v0.22.0): if the voice
        // path recorded failures while this sentence was being
        // spoken, count them; at two in one call, the call
        // screen says so in plain words — with the actual
        // error — instead of pretending the sentences played.
        // One failure stays a log line (a single cut sentence
        // can have innocent causes); two is a broken path.
        let newFailures = VoiceFailureLog.shared.failureCount - failuresBefore
        if newFailures > 0 {
            playbackFailuresThisCall += newFailures
            if playbackFailuresThisCall >= 2 {
                speechNotice = "Voice playback failed: \(VoiceFailureLog.shared.latestFailure ?? "unknown error") The details are in Settings → About."
            }
        }
        lastSpokenText = text
        lastSpokenAt = Date()
        speakingText = ""
    }

    /// Is this transcript just the microphone hearing GUS?
    /// Word-overlap against the sentence being spoken (or, in
    /// the two seconds after, the sentence just spoken): real
    /// barge-in talks about something else and sails through;
    /// an echo is the same words coming back.
    private func isEcho(_ text: String) -> Bool {
        let heard = Self.normalizedWords(text)
        guard !heard.isEmpty else { return false }
        if !speakingText.isEmpty,
           Self.wordOverlap(heard, with: Self.normalizedWords(speakingText)) >= 0.8 {
            return true
        }
        if Date().timeIntervalSince(lastSpokenAt) < 2.0,
           !lastSpokenText.isEmpty, heard.count >= 2,
           Self.wordOverlap(heard, with: Self.normalizedWords(lastSpokenText)) >= 0.8 {
            return true
        }
        return false
    }

    private static func normalizedWords(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Share of `words` that appear in `reference` — order-free,
    /// because a recognizer's echo rarely preserves phrasing.
    private static func wordOverlap(_ words: [String], with reference: [String]) -> Double {
        guard !words.isEmpty, !reference.isEmpty else { return 0 }
        let ref = Set(reference)
        let hits = words.filter { ref.contains($0) }.count
        return Double(hits) / Double(words.count)
    }

    private func playSegment(_ segment: VoiceAudioSegment) async {
        if let text = segment.text {
            await speakText(text)
            return
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            segmentContinuation = c
            if let base64 = segment.audioBase64,
               let data = Data(base64Encoded: base64),
               let player = try? AVAudioPlayer(data: data) {
                audioPlayer = player
                player.delegate = self
                player.play()
            } else {
                resumeSegment()
            }
        }
    }

    private func resumeSegment() {
        let continuation = segmentContinuation
        segmentContinuation = nil
        continuation?.resume()
    }

    /// Cut whatever is speaking right now — the local half of
    /// barge-in, and what End Call does to the voice.
    private func cutSpeech() {
        speaker.stopSpeaking()
        audioPlayer?.stop()
        audioPlayer = nil
        resumeSegment()
    }
}

// MARK: - AVAudioPlayerDelegate

extension CallSession: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.resumeSegment() }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.resumeSegment() }
    }
}
