import SwiftUI
import AVKit
import AVFoundation
import PhotosUI
import ReplayKit
import UIKit

/// The front door: a live call with GUS. Tap Call and talk —
/// full-duplex, with barge-in; there is deliberately no
/// push-to-talk anywhere in this app (Glenn's ruling,
/// 2026-11-19: dead air while holding a button is where a
/// demo dies). While the call runs, the screen shows what GUS
/// is doing — listening, thinking, speaking — and the running
/// transcript of the conversation.
///
/// v0.23.0 (Glenn's demo feedback, 2026-11-26): the
/// transcript is a real panel now — labeled, auto-scrolling,
/// your words landing as you speak and GUS's as he speaks
/// them — with a composer under it for typing mid-call, and
/// a cleaned-up control row whose states read at a glance:
/// a filled circle means the thing is ON.
///
/// v0.29.0: no longer a tab — Chat presents this screen as
/// a full-screen cover from its header phone button. The
/// screen itself is the same; only the way out changed:
/// Done (shown whenever no call is live) leaves without
/// calling, and End hangs up AND dismisses back to Chat.
///
/// v0.50.0 (Glenn's direction, 2026-11-28): the six-circle
/// control row is gone. The call-state controls live at
/// the TOP of the screen and never move — Speaker (the one
/// audio control: a tap toggles speaker ↔ earpiece, a
/// long-press opens its menu of routes), Mute, and End —
/// in every view, Live Vision included. The bottom dock
/// holds exactly two big targets: Analyze Photo and Live
/// Vision (the features formerly labeled Camera and
/// Watch — the labels now say what the thing does).
///
/// v0.50.1 (field failure, 2026-11-28): on the start-in-call
/// cold-launch path the v0.50.0 top row rendered UNDER the
/// status bar — Speaker over the clock, End over the
/// battery, the inline "Call" nav title colliding with the
/// Mute label — and End, the one control that must never be
/// hunted for, was untappable in a call that had started
/// itself. The fix is structural, not a padding tweak: the
/// navigation bar is GONE from this screen (hidden, no
/// title to collide with), and the three controls live in
/// ONE floating capsule pinned to the top of the content
/// (the Muse call-UI shape Glenn pointed at), with the
/// pre-call Done affordance as a small floating pill in the
/// same capsule language, top-left.
///
/// v0.52.1 (field failure, 2026-11-28, Glenn's screenshot):
/// the v0.50.1 capsule STILL rendered centered on the
/// status bar on the start-in-call cover — Speaker's icon
/// cut off at the top edge, Mute behind the Dynamic
/// Island, End under the battery, End untappable, the call
/// un-endable on every launch. v0.50.1's placement rested
/// on the container applying its safe-area inset to this
/// content; on this presentation path that inset is never
/// actually applied, so "inside the safe area by
/// construction" was an assumption, not a guarantee. The
/// row now OWNS its top inset: body reads the top
/// safe-area inset explicitly (GeometryReader,
/// proxy.safeAreaInsets.top), the content ignores the
/// container's top safe area so a negotiated inset is
/// neither double-counted nor silently absent, and the
/// first element's top spacing is max(reportedInset, 59)
/// + 8 — the 59pt floor is the Dynamic Island phones'
/// inset, so even a path that reports 0 still clears the
/// bar by construction.
///
/// v0.30.0: the cover STARTS the call — Chat's phone button
/// is the only door in, and tapping it means "call", so
/// autoStart connects on appear (Muse's one-tap shape;
/// Glenn, 2026-11-27) instead of landing on an idle screen
/// that asks for a second tap. The in-screen Call button
/// stays for one job: re-calling after a call has ended
/// while the cover is still up. The avatar is a button now
/// too — tapping the face opens the persona picker.
struct CallView: View {
    /// Set by the presenting door: true means connect the
    /// moment this screen appears. Only Chat's cover passes
    /// true today; the default keeps the screen's old
    /// idle-first behavior for any future host.
    let autoStart: Bool
    /// The first-launch wake-up's door (v0.80.0): RootView
    /// passes true exactly once per install — while
    /// FirstLaunch.isPending — and this screen runs the
    /// wake-up steps instead of the bare autoStart: the
    /// stage forced on with Seed-san up, the friendly
    /// camera pre-prompt, the permissions, and the Vision
    /// look at Balanced, ending on this same call screen
    /// already in conversation (see FirstLaunch.swift).
    let firstLaunch: Bool
    /// Caretaker lock (v0.100.30, admin control
    /// v0.100.30, Glenn): Talk opened from Caretaker
    /// Mode at Locked or Permissive level — persona,
    /// voice, brain and settings cannot be fiddled
    /// with; basic controls only (Camera on/off,
    /// Front/back flip, Mute, End), Permissive adding
    /// the vision modes. Full control passes false:
    /// normal GUS controls, caretaker persona start.
    let caretakerLocked: Bool
    let caretakerPermissive: Bool
    /// Daily check-in context (v0.100.33, Glenn):
    /// true only when Caretaker's Daily check-in
    /// button (or the admin ask-in-Talk toggle)
    /// opened this call — intake questions then
    /// pop up one at a time over the avatar.
    /// Plain Talk passes false: no interruption.
    let caretakerCheckIn: Bool
    /// Opened from Caretaker Mode at any control
    /// level (v0.100.38): carries the Start daily
    /// check-in button inside Talk, Locked bare too.
    let caretakerTalk: Bool
    /// Personal Trainer locked mode (v0.100.53):
    /// Talk/workout opened from Trainer home. Lock
    /// levels ride the caretakerLocked/permissive
    /// pair (same bare-Talk discipline); these carry
    /// the workout card and exercise Moves.
    let trainerTalk: Bool
    let trainerWorkoutTitle: String
    let trainerWorkoutIDs: [String]
    /// Recovery Companion Talk (v0.100.54, Glenn):
    /// home buttons follow into the call as pills —
    /// Check-in, I need staff, I feel unsafe (always).
    let recoveryTalk: Bool
    /// Locked level = bare minimum (v0.100.33):
    /// full avatar, Camera on/off, Front/back,
    /// Mute, End. Nothing else to fiddle with.
    private var caretakerBare: Bool {
        caretakerLocked && !caretakerPermissive
    }
    @State private var checkInStep: Int? = nil
    @State private var checkInAnswers: [String: String] = [:]
    @State private var checkInNote = ""
    @State private var checkInFollowUps: [String] = []
    @State private var checkInFollowUpIndex = 0
    @State private var checkInNotes: [String] = []
    @State private var checkInWhyDraft = ""
    @State private var workoutStep = 0
    @State private var workoutNote = ""
    @State private var workoutResting = false
    @State private var workoutEncouragement = 0
    /// In-call guided flows (v0.100.54, Glenn): the
    /// locked-persona home buttons follow into Talk
    /// as pills; tapping one starts the intake /
    /// check-in over the avatar, persona speaking
    /// each question while the person taps answers.
    /// No need to exit the chat. Kinds:
    /// trainerIntake / trainerCheckIn / recoveryCheckIn.
    @State private var guidedKind = ""
    @State private var guidedStep: Int? = nil
    @State private var guidedAnswers: [String: String] = [:]
    @State private var guidedNote = ""
    @State private var showUnsafeOverlay = false
    @State private var activeWorkoutTitle = ""
    @State private var activeWorkoutIDs: [String] = []
    @State private var workoutRepCount = 0
    /// The wake-up's current step (v0.80.0): drives the
    /// overlay card at the bottom of this screen. Born at
    /// .wakeUp; meaningless (and unread) on an ordinary
    /// presentation.
    @State private var firstLaunchStep: FirstLaunchStep = .wakeUp
    /// The camera was declined or skipped at the pre-prompt
    /// (v0.80.0): the call still starts — the hello happens
    /// by voice — and the session records that Vision
    /// stayed off, once the call is live to record it in.
    @State private var firstLaunchVisionDenied = false
    /// The bootstrap's silent download is still landing
    /// (v0.80.0): the first call waits for a brain rather
    /// than failing in words (see beginFirstLaunchCall).
    @State private var firstLaunchWaitingForBrain = false
    /// The model library, observed for that wait (v0.80.0):
    /// the same one door RootView's bootstrap knocked on.
    @ObservedObject private var library = ModelLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    /// v0.100.16: the shared session — minimizing to the
    /// board dismisses this cover while the call keeps
    /// going under the mini bar; Expand re-presents this
    /// screen on the same live session.
    @ObservedObject private var call = CallSession.shared
    @ObservedObject private var kokoro = KokoroRuntime.shared
    @ObservedObject private var boardContext =
        BoardCallContextStore.shared
    @State private var showPhoneControls = false
    /// The persona pick, observed (v0.32.0): the name under
    /// the face and the face itself derive from LocalBrain
    /// at render time; this is what makes a mid-visit
    /// carousel pick land on this screen the moment the
    /// sheet closes — through v0.31.0 the pick only showed
    /// once the call's own state happened to redraw things,
    /// and no name was shown here at all (Glenn, 2026-11-27).
    @ObservedObject private var personaSelection = PersonaSelection.shared
    /// The 3D-avatar switch (v0.76.0): Settings → Voice
    /// writes it (gus.avatar.vrm3d); the face button reads
    /// it, and the stock pick (gus.avatar.stock) settles
    /// the no-persona face — since v0.78.0 the stage
    /// stands in for every persona, with the model picked
    /// by the persona's gender (see vrmModelFile).
    @AppStorage(TrainerSettings.coachingStyleKey) private var trainerCoachingStyle = "pat"
    @AppStorage("gus.avatar.vrm3d") private var vrmAvatar = false
    @AppStorage("gus.avatar.stock") private var stockAvatarPick = "boy"
    /// The imported-avatar override (v0.87.0): observed
    /// so an import or remove in Settings lands on the
    /// next stage render, no relaunch needed.
    @ObservedObject private var customAvatar = CustomAvatarStore.shared
    /// No-avatar mode (v0.83.0, Glenn's field direction
    /// from the Grok vision screen): hide the avatar —
    /// portrait and 3D alike — and the camera takes the
    /// stage full-width with its controls floating over
    /// it. One persisted switch (gus.avatar.hidden),
    /// written by Settings → Voice, by the control
    /// bar's toggle, and by the stage tap cycle's last
    /// step (head → full body → thumbnail → hidden);
    /// the "Show avatar" pill brings him back. The
    /// first-launch wake-up ignores it — the waking
    /// face IS that moment.
    @AppStorage("gus.avatar.hidden") private var avatarHidden = false
    private var stageHidden: Bool { avatarHidden && !firstLaunch }
    /// Hide transcript (v0.84.0, Glenn's field direction):
    /// the transcript panel steps off the call screen and
    /// the stage/camera takes the room — the words still
    /// land in the text chat, this is only the call
    /// screen's furniture. One persisted switch
    /// (gus.transcript.hidden), written by Settings →
    /// Voice, the control bar's toggle, and the panel's
    /// own minimize button; a slim row brings it back.
    /// Default shown.
    @AppStorage("gus.transcript.hidden") private var transcriptHidden = false
    /// Avatar full screen (v0.93.6, Glenn; renamed
    /// from "Avatar only" in v0.99.1 — same mode, the
    /// words now say what it does): double-tap the
    /// stage (single tap still cycles framing) or the
    /// Avatar full screen button hides ALL chrome — only the
    /// avatar, like the watch name tag. Single tap
    /// restores. Closed captions ride over it when
    /// the persisted CC toggle is on.
    @State private var avatarOnly = false
    /// Avatar-only controls overlay (v0.94.9, Glenn):
    /// the watch pattern on iPhone — in avatar-only,
    /// one tap shows the controls (top bar, framing,
    /// Analyze Photo / Vision dock), another tap
    /// hides them again. Double-tap still enters
    /// avatar-only from the call screen; leaving is
    /// the overlay's "Show call screen" button, so a
    /// single tap never strands or ejects anyone.
    @State private var avatarOnlyControls = false
    /// Full-screen controls, expanded (v0.94.20,
    /// Glenn): the popup menu opens to ALL the
    /// options — glasses/pupil adjust, camera
    /// controls, Vision quality, auto-start Vision —
    /// in a scrollable panel, so nothing needs a
    /// trip back to the normal call screen.
    @State private var avatarOnlyControlsExpanded = false
    @AppStorage("gus.avatarOnly.captions") private var avatarOnlyCaptions = true
    @AppStorage("gus.avatarOnly.hintSeen") private var avatarOnlyHintSeen = false
    /// Edge-to-edge camera (v0.84.0): no avatar + Watching
    /// + live call = the picture is the screen, Grok's
    /// shape — every control floats over it. Through
    /// v0.83.0 the camera maximized to a 440pt stage with
    /// the rest of the screen stacked under it; Glenn
    /// authorized the full bleed for the wow factor.
    private var fullBleedCamera: Bool {
        !caretakerBare && stageHidden && call.watchOn && inCall
    }
    /// The VRM stage's framing (v0.77.0): false = the
    /// headshot, true = the full body. A tap on the stage
    /// flips it; the state lives here because the tap and
    /// the face are both this screen's.
    /// Avatar framing (v0.92.0, Glenn's field ask):
    /// "face" big head-and-shoulders filling the stage,
    /// "upper" the headshot the stage has always opened
    /// with, "full" the whole body nearly filling the
    /// stage height. Persisted; the segmented row under
    /// the stage and the stage tap both write it.
    @AppStorage("gus.avatar.framing") private var avatarFraming = "upper"
    /// Framing to restore when eye reflection turns off
    /// (enabling it switches to Face, where pupils read).
    @State private var framingBeforeEye: String? = nil
    /// The stage's size (v0.81.0, Glenn's call-screen
    /// redesign): false = Gus is the screen, head-and-
    /// shoulders big (tap steps him back to full body,
    /// still big); true = the face thumbnail, for when
    /// the transcript needs the room. The tap cycles
    /// head → full body → thumbnail → head, the Nova
    /// live-avatar shape Glenn pointed at: small in
    /// regular mode, tap to take the screen — except
    /// here big is the DEFAULT, because through v0.80.1
    /// the layout was backwards (the operator's face
    /// big, Gus a 104pt tile beside it, and full body a
    /// tiny figure next to a giant face).
    @State private var stageThumb = false
    /// The camera picture-in-picture (v0.81.0): where the
    /// operator dragged it, and whether it is popped
    /// open large. The camera is the PiP now — movable,
    /// resizable by tap — and never the dominant tile
    /// while Watching.
    @State private var pipOffset: CGSize = .zero
    @State private var pipLarge = false
    /// Eye reflection (v0.90.5): the camera window moves
    /// into the avatar's pupils — two small circular
    /// reflections over his eyes, like seeing yourself
    /// reflected in a real person's eyes. An OPTION,
    /// off by default; off is the PiP exactly as before.
    /// The pair drags together to sit on the actual eyes
    /// (framing varies: VRM full body, head-and-shoulders,
    /// portrait) and taps larger/smaller, the PiP's own
    /// gestures; like the PiP's, the offset is session
    /// state, not persisted. The toggle itself persists.
    @AppStorage("gus.camera.eyeReflection") private var eyeReflection = false
    /// v0.94.15 (Glenn): glasses/pupil overlay options are back
    /// for created/imported/library avatars too, but default
    /// OFF there (auto-align seated it on cheeks, dumbbell
    /// shot) — the operator opts in and adjusts manually.
    @AppStorage("gus.camera.eyeReflectionCustom") private var eyeReflectionCustom = false
    private var customOrLibraryAvatar: Bool {
        (customAvatar.isActive
            && (LocalBrain.activeStarter == nil
                || LocalBrain.activeStarter?.id == "gus"))
            || AvatarLibraryStore.shared.avatarID(forPersona: LocalBrain.activeStarter?.id) != nil
    }
    private var eyeReflectionOn: Bool {
        customOrLibraryAvatar ? eyeReflectionCustom : eyeReflection
    }
    /// Pupil alignment per framing (v0.92.0; keys
    /// versioned to gus.eye2 in v0.92.7 so alignments
    /// saved against the old cropped Face framing reset
    /// once to the new eye-line defaults): offset,
    /// eye spacing, and circle diameter persist per
    /// framing — Face and Full body eye positions differ
    /// wildly, and Glenn's field shots showed the old
    /// one-size default landing on hips and cheeks.
    @AppStorage("gus.eye2.face.dx") private var eyeFaceDX = 0.0
    @AppStorage("gus.eye2.face.dy") private var eyeFaceDY = -48.0
    @AppStorage("gus.eye2.face.spacing") private var eyeFaceSpacing = 56.0
    @AppStorage("gus.eye2.face.diameter") private var eyeFaceDiameter = 30.0
    @AppStorage("gus.eye2.upper.dx") private var eyeUpperDX = 0.0
    @AppStorage("gus.eye2.upper.dy") private var eyeUpperDY = -52.0
    @AppStorage("gus.eye2.upper.spacing") private var eyeUpperSpacing = 44.0
    @AppStorage("gus.eye2.upper.diameter") private var eyeUpperDiameter = 26.0
    @AppStorage("gus.eye2.full.dx") private var eyeFullDX = 0.0
    @AppStorage("gus.eye2.full.dy") private var eyeFullDY = -148.0
    @AppStorage("gus.eye2.full.spacing") private var eyeFullSpacing = 10.0
    @AppStorage("gus.eye2.full.diameter") private var eyeFullDiameter = 12.0
    /// Drag accumulation base: the pair must stay where
    /// the last drag left it (the old gesture reset to
    /// the default on every new drag).
    @State private var eyeDragBase: CGSize? = nil
    @State private var eyePinchBase: Double? = nil
    /// Eye style (v0.92.8, Glenn's mirrored-glasses idea):
    /// "eyeballs" the pupil circles, "glasses" mirrored
    /// lenses with frame + bridge. Persisted.
    @AppStorage("gus.camera.eyeStyle") private var eyeStyle = "eyeballs"
    /// Auto-align (v0.92.8): the stage projects its eye
    /// bones and the pair seats itself, NVIDIA-eye-contact
    /// style. Manual drag/steppers override until Reset
    /// or Auto is re-enabled. Persisted preference.
    @AppStorage("gus.camera.eyeAutoAlign") private var eyeAutoAlign = true
    @State private var eyeManualOverride = false
    @State private var autoEyeDX: Double? = nil
    @State private var autoEyeDY: Double? = nil
    @State private var autoEyeSpacing: Double? = nil
    @State private var autoEyeDiameter: Double? = nil
    /// Raw eye-bone fractions from the stage (v0.99.1):
    /// the call-screen auto values above are converted
    /// through the small stage's size, so avatar full
    /// screen re-derives its placement from these
    /// against the full-screen stage instead of scaling
    /// the small-stage numbers up.
    @State private var autoEyeFractions:
        (lx: Double, ly: Double,
         rx: Double, ry: Double)? = nil
    /// Transcript expanded (v0.92.8): stage yields height
    /// so eyes + Vision dock stay on screen.
    @State private var transcriptExpanded = false
    @ObservedObject private var personaShelf = PersonaShelf.shared

    private var eyeAutoActive: Bool {
        eyeAutoAlign && !eyeManualOverride && autoEyeDX != nil
    }
    private var eyeDX: Double {
        if eyeAutoActive, let autoEyeDX { return autoEyeDX }
        return avatarFraming == "face" ? eyeFaceDX : avatarFraming == "full" ? eyeFullDX : eyeUpperDX
    }
    private var eyeDY: Double {
        if eyeAutoActive, let autoEyeDY { return autoEyeDY }
        return avatarFraming == "face" ? eyeFaceDY : avatarFraming == "full" ? eyeFullDY : eyeUpperDY
    }
    private var eyeSpacing: Double {
        if eyeAutoActive, let autoEyeSpacing { return autoEyeSpacing }
        return avatarFraming == "face" ? eyeFaceSpacing : avatarFraming == "full" ? eyeFullSpacing : eyeUpperSpacing
    }
    private var eyeDiameter: Double {
        if eyeAutoActive, let autoEyeDiameter { return autoEyeDiameter }
        return avatarFraming == "face" ? eyeFaceDiameter : avatarFraming == "full" ? eyeFullDiameter : eyeUpperDiameter
    }
    /// Stage eye fractions -> pair alignment (v0.92.8).
    /// Fractions are of the VRM web view; convert through
    /// its on-stage size, centered in the stage section.
    private func noteEyePositions(_ lx: Double, _ ly: Double,
                                  _ rx: Double, _ ry: Double) {
        let side = Double(stageSide)
        let vrmH = avatarFraming == "full" ? min(side * 1.86, 360) : side
        let vrmW = avatarFraming == "full" ? vrmH * 0.54 : side
        let midX = (lx + rx) / 2, midY = (ly + ry) / 2
        let centerDist = abs(rx - lx) * vrmW
        guard midX > 0.05, midX < 0.95, midY > 0.02, midY < 0.98,
              centerDist > 6 else { return }
        let diameter = min(max(centerDist * 0.55, 10), 64)
        autoEyeFractions = (lx: lx, ly: ly, rx: rx, ry: ry)
        autoEyeDX = (midX - 0.5) * vrmW
        autoEyeDY = (midY - 0.5) * vrmH
            + (Double(stageHeight) - vrmH) / 2
        autoEyeDiameter = diameter
        autoEyeSpacing = max(4, centerDist - diameter)
    }
    /// Full-screen eye placement (v0.99.1): the same
    /// eye-bone fractions, converted through the
    /// full-bleed stage's real size (VRMFaceView
    /// fullBleed: side = 0.96 x screen height; full
    /// framing H = min(side x 1.86, 980), W = H x 0.54;
    /// otherwise H = side, W = side x 1.15) — replacing
    /// the fixed 2.2x scale + fixed upward offset that
    /// ignored where the eyes actually are. Glasses
    /// lenses cover wider than pupils, so their
    /// diameter factor is larger.
    private func fullScreenEyePlacement(
        fractions: (lx: Double, ly: Double,
                    rx: Double, ry: Double),
        screenHeight: CGFloat)
        -> (diameter: CGFloat, spacing: CGFloat,
            offset: CGSize) {
        let side = Double(screenHeight) * 0.96
        let stageH = avatarFraming == "full"
            ? min(side * 1.86, 980) : side
        let stageW = avatarFraming == "full"
            ? stageH * 0.54 : side * 1.15
        let centerDist = abs(fractions.rx - fractions.lx)
            * stageW
        let factor = eyeStyle == "glasses" ? 0.7 : 0.55
        let diameter = min(max(centerDist * factor, 10), 90)
        let spacing = max(4, centerDist - diameter)
        let midX = (fractions.lx + fractions.rx) / 2
        let midY = (fractions.ly + fractions.ry) / 2
        return (diameter: CGFloat(diameter),
                spacing: CGFloat(spacing),
                offset: CGSize(
                    width: (midX - 0.5) * stageW,
                    height: (midY - 0.5) * stageH))
    }
    private func setEyeAlignment(dx: Double? = nil, dy: Double? = nil,
                                 spacing: Double? = nil, diameter: Double? = nil) {
        // Any manual touch overrides auto-align until
        // Reset / Auto re-enable (v0.92.8). Seed the stored
        // alignment from the effective one first so the
        // pair does not jump when auto lets go.
        if eyeAutoActive {
            let seedDX = eyeDX, seedDY = eyeDY
            let seedSpacing = eyeSpacing, seedDiameter = eyeDiameter
            eyeManualOverride = true
            setEyeAlignment(dx: seedDX, dy: seedDY,
                            spacing: seedSpacing, diameter: seedDiameter)
        } else {
            eyeManualOverride = true
        }
        switch avatarFraming {
        case "face":
            if let dx { eyeFaceDX = dx }; if let dy { eyeFaceDY = dy }
            if let spacing { eyeFaceSpacing = spacing }
            if let diameter { eyeFaceDiameter = diameter }
        case "full":
            if let dx { eyeFullDX = dx }; if let dy { eyeFullDY = dy }
            if let spacing { eyeFullSpacing = spacing }
            if let diameter { eyeFullDiameter = diameter }
        default:
            if let dx { eyeUpperDX = dx }; if let dy { eyeUpperDY = dy }
            if let spacing { eyeUpperSpacing = spacing }
            if let diameter { eyeUpperDiameter = diameter }
        }
    }
    private func resetEyeAlignment() {
        eyeManualOverride = false
        switch avatarFraming {
        case "face": setEyeAlignment(dx: 0, dy: -48, spacing: 56, diameter: 30)
        case "full": setEyeAlignment(dx: 0, dy: -148, spacing: 10, diameter: 12)
        default: setEyeAlignment(dx: 0, dy: -52, spacing: 44, diameter: 26)
        }
    }
    /// Eye toggle (v0.92.0): enabling switches to Face
    /// framing — pupils only read on a big face — and
    /// disabling restores the framing from before.
    /// v0.100.15 (Glenn: glasses off left the menu
    /// unrecoverable without a force quit): the toggle
    /// ALWAYS (re)opens the menu that carries the
    /// glasses switch and the Show avatar toggle —
    /// the expanded full-screen popup in avatar-only,
    /// the control bar otherwise — and turning glasses
    /// on unhides a hidden avatar first, so no glasses
    /// state can strand the operator outside the menu.
    private func toggleEyeReflection() {
        if eyeReflectionOn {
            if customOrLibraryAvatar { eyeReflectionCustom = false } else { eyeReflection = false }
            if let prior = framingBeforeEye { avatarFraming = prior }
            framingBeforeEye = nil
        } else {
            framingBeforeEye = avatarFraming
            avatarFraming = "face"
            stageThumb = false
            avatarHidden = false
            if customOrLibraryAvatar { eyeReflectionCustom = true } else { eyeReflection = true }
        }
        openGlassesMenu()
    }

    /// The one door back into the glasses/avatar menu
    /// (v0.100.15): whichever surface is up, this puts
    /// the popup/bar on screen with the glasses switch
    /// and Show avatar toggle inside it. The floating
    /// glasses button outside the popup and the eye
    /// button in the camera row both call it, so the
    /// menu is reachable from outside itself in every
    /// state — glasses on or off, avatar shown or
    /// hidden, full screen or not.
    private func openGlassesMenu() {
        if avatarOnly {
            avatarOnlyControls = true
            avatarOnlyControlsExpanded = true
        } else {
            controlBarExpanded = true
        }
    }
    /// Reflection only makes sense with eyes on stage:
    /// Watching on, avatar shown. No-avatar mode falls
    /// back to the full-stage camera untouched — the
    /// operator is never left without a self-view.
    private var eyeReflectionActive: Bool {
        // v0.94.15: options restored for every avatar; custom/library default off via eyeReflectionCustom opt-in.
        eyeReflectionOn && call.watchOn && !stageHidden
    }
    /// The collapsible control bar (v0.81.0): the mode
    /// line, the Watching pill and its controls, the
    /// quality pick, and Share screen collapse into one
    /// thin bar above the composer; a tap expands it.
    /// Default collapsed — Gus stays the focus — except
    /// the bar itself always carries the Watching words
    /// while the camera runs (see controlBar).
    @State private var controlBarExpanded = false
    /// The pin-a-task sheet (v0.82.0): examples plus a
    /// custom task field. Voice pinning needs no sheet
    /// — saying "pin a task: …" in Listen does it, with
    /// the spoken read-back.
    @State private var showPinSheet = false
    @State private var pinDraft = ""
    /// The pin sheet's field focus (v0.85.0): the keyboard
    /// toolbar's Done resigns it, so the examples and the
    /// hint below are readable without the keyboard.
    @FocusState private var pinFocused: Bool
    /// Capture flash (v0.86.0): the border pulse when
    /// a Watching snapshot is grabbed. Reduce Motion
    /// stills it to a brief steady ring.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var captureFlashOn = false
    @State private var didAutoStart = false
    @State private var showPersonaPicker = false
    /// Moves cheat sheet (v0.94.15, Glenn): manual
    /// buttons for every avatar skill, with the voice
    /// phrase under each. Button visibility is a
    /// persisted checkbox, toggled in the sheet itself.
    @AppStorage("gus.avatar.showMovesButton") private var showMovesButton = true
    @State private var showMovesSheet = false
    /// v0.36.0: the system camera sheet for the in-call
    /// camera button — presented only after the permission
    /// gate in openCamera() says the way is clear.
    @State private var showCamera = false
    /// v0.62.0: Analyze Photo asks where the photo comes
    /// from first — the camera (the v0.36.0 flow, behind
    /// openCamera's gate) or the library (the picker
    /// below). Through v0.61.0 the button was camera-only:
    /// a photo already on the phone had no way into a
    /// call.
    @State private var showPhotoSourceChoice = false
    @State private var showLibraryPicker = false
    @State private var libraryPhotoItem: PhotosPickerItem?
    /// v0.50.0: the audio-devices sheet behind the Speaker
    /// control's menu — the system route picker, hosted on
    /// its own sheet now that the Devices circle is gone.
    @State private var showRouteDevices = false
    /// The mid-call voice switcher sheet (v0.91.3): the
    /// top capsule's Voice button opens the catalog over
    /// the live call; picking a voice switches it in
    /// place (CallSession.switchVoice) and closes the
    /// sheet — the call underneath never pauses.
    @State private var showVoiceSwitcher = false

    init(autoStart: Bool = false, firstLaunch: Bool = false,
         caretakerLocked: Bool = false,
         caretakerPermissive: Bool = false,
         caretakerCheckIn: Bool = false,
         caretakerTalk: Bool = false,
         trainerTalk: Bool = false,
         trainerWorkoutTitle: String = "",
         trainerWorkoutIDs: [String] = [],
         recoveryTalk: Bool = false) {
        self.autoStart = autoStart
        self.firstLaunch = firstLaunch
        self.caretakerLocked = caretakerLocked
        self.caretakerPermissive = caretakerPermissive
        self.caretakerCheckIn = caretakerCheckIn
        self.caretakerTalk = caretakerTalk
        self.trainerTalk = trainerTalk
        self.trainerWorkoutTitle = trainerWorkoutTitle
        self.trainerWorkoutIDs = trainerWorkoutIDs
        self.recoveryTalk = recoveryTalk
        _activeWorkoutTitle = State(initialValue: trainerWorkoutTitle)
        _activeWorkoutIDs = State(initialValue: trainerWorkoutIDs)
    }
    /// The mid-call composer's draft (v0.23.0). Local view
    /// state only — a sent message goes through
    /// CallSession.sendTypedMessage, the spoken final's own
    /// doors; nothing typed is stored anywhere else.
    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    private var inCall: Bool { call.phase == .live || call.phase == .connecting }

    private var statusText: String {
        switch call.phase {
        case .idle: return "Tap Call to talk to GUS."
        case .connecting: return "Connecting…"
        case .ended: return "Call ended."
        case .live:
            switch call.corePhase {
            case "listening": return "Listening…"
            case "thinking":
                // v0.100.19: never indefinite Thinking
                // while the voice loads — say what's
                // happening and that app voice carries.
                if kokoro.state == .warming {
                    return "Voice loading — app voice meanwhile…"
                }
                if case .failed = kokoro.state {
                    return "Kokoro didn't start — app voice carries this call."
                }
                return "Thinking…"
            case "speaking": return "GUS is speaking — just talk over him to interrupt."
            default: return "On call."
            }
        }
    }

    // v0.100.4 archive fix: body split into distinct
    // sub-expressions (stage / lifecycle / presentation
    // helpers below) after the v0.100.1 captions
    // observers pushed the monolithic NavigationStack
    // expression past the Swift type-checker's limit
    // (CallView.swift:522 "unable to type-check this
    // expression in reasonable time"). Code motion
    // only: same view tree, same modifier order.
    var body: some View {
        NavigationStack {
            callScreen
        }
    }

    private var callScreen: AnyView {
        var v: AnyView = callStage
        v = withAutoStart(v)
        v = withWatchCaptionsPhase(v)
        v = withWatchCaptionsText(v)
        v = withFirstLaunchHandover(v)
        v = withFirstLaunchOverlay(v)
        v = withVisionBrainAlert(v)
        v = withPersonaSheet(v)
        v = withMovesSheet(v)
        v = withPinSheet(v)
        v = withRouteSheet(v)
        v = withVoiceSheet(v)
        v = withCameraCover(v)
        v = withPhotoSourceDialog(v)
        v = withLibraryPicker(v)
        v = withLibraryPickHandler(v)
        v = withShieldAlert(v)
        v = withPhoneControlsSheet(v)
        v = withCheckInVoice(v)
        return v
    }

    private var callStage: AnyView {
        return AnyView(Group {
            // The top inset, owned (v0.52.1): the first
            // element's clearance is computed HERE from the
            // explicitly read safe-area inset — never left
            // to the container's negotiation, which the
            // start-in-call cover never applied (see the
            // header note). The presentation modifiers
            // below hang off the GeometryReader; they shape
            // the screen either way.
            GeometryReader { proxy in
                // Edge-to-edge (v0.84.0): in no-avatar +
                // Watching the camera preview is the
                // screen itself, behind everything; the
                // same callContent floats over it (its
                // panels wear translucent dark surfaces
                // in that state — see transcriptPanel and
                // controlBar). PiP mode never reaches
                // this branch: the picture-in-picture is
                // unchanged.
                ZStack {
                    if fullBleedCamera {
                        WatchPreviewHost(view: call.watchPreviewView)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.black)
                            .ignoresSafeArea()
                            .overlay { captureFlashRing(cornerRadius: 0) }
                            .accessibilityLabel("Your camera, full screen — avatar hidden")
                    }
                    if avatarOnly && !caretakerBare {
                        avatarOnlyStage
                    } else {
                    callContent(topClearance: max(proxy.safeAreaInsets.top, 59) + 8)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        // Over the camera picture every
                        // floating surface reads dark
                        // (v0.84.0): primary/secondary text,
                        // segmented picks, and materials take
                        // their dark variants whatever the
                        // phone's appearance, so nothing
                        // renders black-on-picture in light
                        // mode. Off the camera, the operator's
                        // own scheme stands.
                        .environment(\.colorScheme,
                                     fullBleedCamera ? .dark : colorScheme)
                    }
                    if caretakerBare {
                        caretakerCaptionOverlay
                    }
                    if checkInStep != nil || !checkInNote.isEmpty
                        || checkInFollowUpIndex < checkInFollowUps.count {
                        caretakerCheckInOverlay
                    } else if guidedStep != nil || !guidedNote.isEmpty {
                        guidedFlowOverlay
                    } else if showUnsafeOverlay {
                        recoveryUnsafeOverlay
                    } else if trainerTalk && !activeWorkoutIDs.isEmpty {
                        trainerWorkoutOverlay
                    } else if trainerTalk {
                        trainerInCallPills
                    } else if recoveryTalk {
                        recoveryInCallPills
                    } else if caretakerTalk {
                        caretakerStartCheckInButton
                    }
                }
                // The container's negotiated top safe
                // area must not ALSO apply: on a healthy
                // path it would double-count on top of
                // the owned clearance, and on the broken
                // one it applies nothing at all. The
                // bottom and side insets keep theirs.
                .ignoresSafeArea(edges: .top)
            }
            // No navigation bar on this screen (v0.50.1):
            // the bar's inline "Call" title is what the
            // in-call top row collided with when the
            // start-in-call cover rendered the row under
            // the status bar (see the header note). With
            // the bar hidden there is no title to hit and
            // nothing competing for the top edge — the
            // floating capsule in callContent owns it. The
            // way out (v0.29.0) is unchanged in substance:
            // this screen is a full-screen cover, not a
            // tab; while no call is live the Done pill in
            // callContent dismisses back to Chat, and
            // during a call the End control is the way out
            // and dismisses itself.
            .toolbar(.hidden, for: .navigationBar)
            })
    }

    // v0.100.5 archive fix: the v0.100.2 generic
    // helpers (generic helpers)
    // still failed Glenn's archive at line 613 —
    // nesting huge opaque types through generics
    // blows the type-checker. Every seam is now
    // type-erased to AnyView and every modifier
    // lives in its own function, so each expression
    // type-checks alone. Same tree, same order.
    private func withAutoStart(_ c: AnyView) -> AnyView {
        AnyView(c.onAppear {
            // v0.100.16: board snapshot into the call
            // context from the start, so "what's waiting
            // on me?" works in the first minute.
            boardContext.refresh()
            if firstLaunch && !didAutoStart {
                didAutoStart = true
                runFirstLaunchWakeUp()
            } else if autoStart && !didAutoStart {
                didAutoStart = true
                if caretakerCheckIn { startCaretakerCheckIn() }
                call.startCall()
            }
        })
    }
    /// Phone-controls sheet (v0.100.16): presented from
    /// the stable call-screen chain, never from the
    /// conditional expanded control bar that holds its
    /// button.
    private func withPhoneControlsSheet(_ c: AnyView) -> AnyView {
        AnyView(c.sheet(isPresented: $showPhoneControls) {
            PhoneControlsView()
        })
    }
    private func withWatchCaptionsPhase(_ c: AnyView) -> AnyView {
        AnyView(c.onChange(of: call.phase) { _, phase in
            WatchBridge.shared.publishPhoneCall(
                active: phase == .live || phase == .connecting,
                caption: call.liveReplyText)
        })
    }
    private func withWatchCaptionsText(_ c: AnyView) -> AnyView {
        AnyView(c.onChange(of: call.liveReplyText) { _, caption in
            if inCall {
                WatchBridge.shared.publishPhoneCall(
                    active: true, caption: caption)
            }
        })
    }
    private func withFirstLaunchHandover(_ c: AnyView) -> AnyView {
        AnyView(c.onChange(of: call.phase) { _, phase in
            guard firstLaunch, phase == .live else { return }
            FirstLaunch.markCompleted()
            if firstLaunchVisionDenied {
                call.noteFirstLaunchVisionOff()
            } else {
                call.runFirstLaunchLook()
            }
            firstLaunchStep = .greeting
            Task {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if firstLaunchStep == .greeting {
                    firstLaunchStep = .callScreen
                }
            }
        })
    }
    private func withFirstLaunchOverlay(_ c: AnyView) -> AnyView {
        AnyView(c.overlay {
            if firstLaunch && firstLaunchStep != .callScreen {
                firstLaunchOverlay
            }
        })
    }
    private func withVisionBrainAlert(_ c: AnyView) -> AnyView {
        AnyView(c.alert(
            "This brain can't see",
            isPresented: Binding(
                get: { call.visionBrainOffer != nil },
                set: { if !$0 { call.declineVisionBrainOffer() } }
            ),
            presenting: call.visionBrainOffer
        ) { offer in
            if offer.needsDownload {
                Button("Download Everyday vision brain and start") {
                    call.acceptVisionBrainOffer(keep: false)
                }
            } else {
                Button("Switch to Vision for this call") {
                    call.acceptVisionBrainOffer(keep: false)
                }
            }
            Button("Keep Vision for this persona") {
                call.acceptVisionBrainOffer(keep: true)
            }
            Button("Not now", role: .cancel) {
                call.declineVisionBrainOffer()
            }
        } message: { offer in
            Text(offer.needsDownload
                ? "Watching needs the Everyday vision brain, which isn't on this iPhone yet. Download it once and Watching starts when it lands — no trip to Settings."
                : "Switch to the Everyday vision brain and start Watching? Your current brain comes back when the call ends, unless you keep Everyday vision for this persona.")
        })
    }
    private func withPersonaSheet(_ c: AnyView) -> AnyView {
        AnyView(c.sheet(isPresented: $showPersonaPicker) {
            PersonaPickerSheet()
        })
    }
    private func withMovesSheet(_ c: AnyView) -> AnyView {
        AnyView(c.sheet(isPresented: $showMovesSheet) {
            MovesCheatSheet(showMovesButton: $showMovesButton,
                            trainerExercises: trainerTalk
                                || LocalBrain.activeStarter?.id
                                    == "personal-trainer") { action in
                call.playAvatarAction(action)
            }
        })
    }
    private func withPinSheet(_ c: AnyView) -> AnyView {
        AnyView(c.sheet(isPresented: $showPinSheet) { pinSheet })
    }
    private func withRouteSheet(_ c: AnyView) -> AnyView {
        AnyView(c.sheet(isPresented: $showRouteDevices) { routeDevicesSheet })
    }
    private func withVoiceSheet(_ c: AnyView) -> AnyView {
        AnyView(c.sheet(isPresented: $showVoiceSwitcher) { voiceSwitcherSheet })
    }
    private func withCameraCover(_ c: AnyView) -> AnyView {
        AnyView(c.fullScreenCover(isPresented: $showCamera) {
            CallCameraPicker { image in
                showCamera = false
                if let image,
                   let raw = image.jpegData(compressionQuality: 0.9) {
                    call.sendPhotoTurn(rawImageData: raw)
                }
            }
            .ignoresSafeArea()
        })
    }
    private func withPhotoSourceDialog(_ c: AnyView) -> AnyView {
        AnyView(c.confirmationDialog("Analyze a photo", isPresented: $showPhotoSourceChoice) {
            Button("Take photo") { openCamera() }
            Button("Choose from library") { showLibraryPicker = true }
            Button("Cancel", role: .cancel) {}
        })
    }
    private func withLibraryPicker(_ c: AnyView) -> AnyView {
        AnyView(c.photosPicker(isPresented: $showLibraryPicker, selection: $libraryPhotoItem, matching: .images))
    }
    private func withLibraryPickHandler(_ c: AnyView) -> AnyView {
        AnyView(c.onChange(of: libraryPhotoItem) { _, newItem in
            guard let newItem else { return }
            libraryPhotoItem = nil
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    call.sendPhotoTurn(rawImageData: data)
                } else {
                    call.notePhotoProblem("That photo couldn't be read from the library.")
                }
            }
        })
    }
    private func withShieldAlert(_ c: AnyView) -> AnyView {
        AnyView(c.alert("Shield held that", isPresented: Binding(
            get: { call.pendingShieldQuarantine != nil },
            set: { if !$0 { call.dropShieldQuarantine() } }
        ), presenting: call.pendingShieldQuarantine) { _ in
            Button("Send anyway") { call.overrideShieldQuarantine() }
            Button("Drop it", role: .cancel) { call.dropShieldQuarantine() }
        } message: { held in
            Text("What you said matched \(held.ruleID) — Shield quarantined it before GUS heard it. The scan is recorded in Settings → Security → Shield log.")
        })
    }

    // MARK: - Body sections (v0.40.1)

    /// Why these exist: through v0.39.0, `body` above was
    /// one monolithic expression — a NavigationStack over
    /// a VStack holding the face/Watch section, the name
    /// and status lines, the transcript, the controls,
    /// and the composer — and the 0.39.0 archive failed
    /// at CallView.swift:85 with "the compiler is unable
    /// to type-check this expression in reasonable time".
    /// The sections below are that same view tree,
    /// factored at its natural seams so each expression
    /// type-checks on its own. Code motion only: no view,
    /// modifier, binding, or conditional changed.
    private func callContent(topClearance: CGFloat) -> AnyView {
        return AnyView(Group {
        // v0.84.0: the stack tightens when the control bar
        // is expanded or the camera is full-bleed — the
        // expanded bar's whole point is controls IN VIEW,
        // and through v0.83.0 its height plus everything
        // else's overflowed the screen, leaving
        // Quick/Balanced/Detailed half cut at the bottom
        // edge (Glenn's field shot, twice). The room comes
        // from spacing, the stage stepping down, the status
        // block compacting, and the transcript's floor —
        // never from the controls themselves.
        VStack(spacing: inCall ? 8 : 16) {
            // The call-state controls (v0.50.0; floating
            // capsule since v0.50.1): while a call is live
            // they sit at the very top of the screen, above
            // the face — and because they live here, outside
            // headerSection, the Live Vision layout swapping
            // the header beneath them can never move them
            // (Glenn's consistency rule: Mute and End are
            // always in the same place, in every view). The
            // capsule is the FIRST element of this stack,
            // and its top spacing is the topClearance body
            // computed — the explicitly read top safe-area
            // inset with a 59pt floor (v0.52.1) — NOT the
            // container's negotiated safe area, which the
            // start-in-call cover never applied to this
            // content (see the header note). While no call
            // is live, the same slot holds the Done pill —
            // the pre-call way out, in the same floating
            // language now that the navigation bar is gone,
            // under the same clearance.
            if inCall {
                topControlsRow(topClearance: topClearance)
                if !caretakerBare {
                // v0.100.16 (Glenn): see the board during
                // the call — one slim pill, always in
                // view while live. It dismisses this
                // cover onto the board tab; the call
                // keeps going under the movable mini bar.
                seeBoardPill
                }
            } else {
                donePillRow(topClearance: topClearance)
            }

            headerSection

            // Full-bleed (v0.84.0): the picture owns the
            // middle of the screen; status, transcript,
            // and controls cluster at the bottom over it,
            // Grok's shape. The spacer is what puts them
            // there — without it the stack would hug the
            // top and the wow would be a letterbox.
            if fullBleedCamera {
                Spacer(minLength: 0)
            }

            if !caretakerBare || !inCall {
            statusBlock
            }

            if caretakerBare {
                Spacer(minLength: 0)
            } else if transcriptHidden && inCall {
                transcriptHiddenRow
            } else {
                transcriptPanel
            }

            inCallSection
        }
            })
    }

    /// The transcript minimized (v0.84.0): one slim row
    /// where the panel was — the words still land in the
    /// text chat; this only folds the call screen's copy.
    /// The row is the way back, always on screen while
    /// hidden, so folding it can never strand the
    /// operator without the record.
    private var transcriptHiddenRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "text.bubble")
                .font(.caption)
                .foregroundColor(fullBleedCamera ? .white.opacity(0.8) : .secondary)
            Text("Transcript hidden — it still lands in your text chat")
                .font(.caption)
                .foregroundColor(fullBleedCamera ? .white.opacity(0.85) : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button("Show") { transcriptHidden = false }
                .font(.caption)
                .fontWeight(.semibold)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(fullBleedCamera
            ? Color.black.opacity(0.55)
            : Color.secondary.opacity(0.08))
        .cornerRadius(12)
        .accessibilityLabel("Transcript hidden — tap Show to bring it back")
    }


    /// Avatar-only stage (v0.93.6, Glenn): the avatar
    /// is the whole screen — no controls, no transcript
    /// panel, no chrome. Captions (persisted toggle)
    /// show the live words over the bottom; a faint
    /// hint rides the first times; single tap anywhere
    /// restores the full call screen, so controls are
    /// never stranded.
    /// Avatar-fullscreen framing scale (v0.100.19,
    /// Glenn's shot): Upper body selected but the face
    /// filled/crop­ped the screen — the stage passed
    /// height*0.96 for EVERY framing. Face is the
    /// closeup; Upper steps back so head+torso fit;
    /// Full steps back further (its stage is tall).
    private var avatarOnlyFramingScale: CGFloat {
        switch avatarFraming {
        case "face": return 0.72
        case "full": return 0.50
        default: return 0.58
        }
    }

    private var avatarOnlyStage: AnyView {
        return AnyView(Group {
        GeometryReader { proxy in
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            // v0.94.12: ~6 inches tall on Pro Max — avatar fills whole screen, centered.
            personaFaceButton(side: proxy.size.height * avatarOnlyFramingScale, fullBleed: true)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
            // v0.94.20 (Glenn): with the glasses/eyeball
            // reflection on, the lenses already carry
            // the camera — the pop-up window on top of
            // that is a second copy of the same picture,
            // so it steps aside (the normal call's rule).
            // Glasses off, the PiP is the self-view.
            if eyeReflectionActive {
                // v0.99.1: auto-align seats the pair from
                // the eye-bone fractions at full-screen
                // size; manual alignment keeps the legacy
                // scaled placement it was tuned under.
                if eyeAutoActive, let fractions = autoEyeFractions {
                    let placement = fullScreenEyePlacement(
                        fractions: fractions,
                        screenHeight: proxy.size.height)
                    eyeReflectionPair(
                        explicitDiameter: placement.diameter,
                        explicitSpacing: placement.spacing,
                        explicitOffset: placement.offset)
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                } else {
                    eyeReflectionPair(scale: 2.2)
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity)
                        .offset(y: -proxy.size.height * 0.22)
                }
            }
            if call.watchOn && !eyeReflectionActive {
                VStack {
                    HStack {
                        Spacer()
                        cameraPiP
                    }
                    Spacer()
                }
                .padding(.top, 56)
                .padding(.trailing, 14)
                .offset(pipOffset)
            }
            VStack(spacing: 8) {
                if avatarOnlyControls {
                    avatarOnlyControlsOverlay
                }
                if avatarOnlyCaptions && !avatarOnlyControls {
                    let caption = !call.liveReplyText.isEmpty
                        ? call.liveReplyText
                        : (call.turns.last?.replyText ?? "")
                    if !caption.isEmpty {
                        Text(caption)
                            .font(.title3).fontWeight(.medium)
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(4)
                            .padding(.horizontal, 20).padding(.vertical, 12)
                            .background(Color.black.opacity(0.65))
                            .cornerRadius(16)
                            .padding(.horizontal, 16)
                            .accessibilityLabel("Captions: \(caption)")
                            .allowsHitTesting(false)
                    }
                }
                if !avatarOnlyHintSeen && !avatarOnlyControls {
                    Text("Avatar full screen — tap once for controls, tap again to hide them")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.black.opacity(0.5))
                        .cornerRadius(999)
                        .allowsHitTesting(false)
                }
            }
            .padding(.bottom, 36)
        }
        .overlay(alignment: .topTrailing) {
            // Outside-the-popup door (v0.100.15): this
            // glasses button floats over the full screen
            // whether the controls popup is up or not,
            // and always reopens it expanded — glasses
            // off can never strand the menu again. A
            // hidden avatar also gets its Show pill here,
            // outside the popup it might be hiding in.
            VStack(alignment: .trailing, spacing: 8) {
                avatarOnlyGlassesButton
                if stageHidden {
                    showAvatarPill
                }
            }
            .padding(.top, 56)
            .padding(.trailing, 14)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            avatarOnlyControls.toggle()
            avatarOnlyHintSeen = true
        }
        .accessibilityLabel("Avatar full screen — tap once to show controls, tap again to hide them")
        }
            })
    }

    /// The floating glasses button over avatar full
    /// screen (v0.100.15): always visible, popup up or
    /// down; one tap reopens the controls expanded to
    /// the glasses switch + Show avatar toggle. It
    /// never toggles glasses itself — opening the menu
    /// is its whole job, so it cannot strand anyone.
    private var avatarOnlyGlassesButton: some View {
        Button {
            openGlassesMenu()
            avatarOnlyHintSeen = true
        } label: {
            Image(systemName: "eyeglasses")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(eyeReflectionOn
                    ? Color.accentColor.opacity(0.85)
                    : Color.black.opacity(0.55)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(eyeReflectionOn
            ? "Glasses on — tap to open the glasses and avatar menu"
            : "Glasses menu — tap to open glasses and avatar controls")
    }

    /// Show avatar toggle for the glasses popup
    /// (v0.100.15, Glenn): after glasses are invoked
    /// the avatar switch lives IN the popup beside the
    /// glasses switch, not only in Settings or the
    /// control bar. Showing him also un-thumbnails the
    /// stage so he actually comes back big.
    private var showAvatarToggle: some View {
        Toggle("Show avatar", isOn: Binding(
            get: { !avatarHidden },
            set: { show in
                avatarHidden = !show
                if show { stageThumb = false }
            }))
            .font(.caption)
            .foregroundColor(.white)
            .lineLimit(1)
            .accessibilityLabel("Show avatar — off hides him and the camera takes the stage; the Show avatar pill and the glasses button bring this menu back")
    }

    /// The avatar-only controls overlay (v0.94.9):
    /// everything the full screen carries that a call
    /// might need — Speaker/Mute/Voice/Persona/Brain/
    /// End up top (the same row, so muscle memory
    /// holds), framing, captions, Analyze Photo and
    /// Vision, and the way back to the full screen.
    /// One tap on the avatar shows it, another hides
    /// it (the watch pattern Glenn asked for); taps
    /// ON the controls themselves never toggle it
    /// away, because buttons consume their own taps.
    private var avatarOnlyControlsOverlay: some View {
        VStack(spacing: 10) {
            if inCall {
                topControlsRow(topClearance: 0)
            }
            framingPicker
            // v0.94.16: two rows — one row hyphenated
            // "Cap-tions" and wrapped "Show call screen"
            // over three lines on Glenn's phone.
            HStack(spacing: 20) {
                Toggle("Captions", isOn: $avatarOnlyCaptions)
                    .font(.caption)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize()
                if showMovesButton {
                    Button { showMovesSheet = true } label: {
                        Label("Moves", systemImage: "figure.dance")
                            .font(.caption).fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    .accessibilityLabel("Moves — buttons for everything the avatar can do")
                }
                Button {
                    avatarOnlyControlsExpanded.toggle()
                } label: {
                    Label(avatarOnlyControlsExpanded
                            ? "Fewer" : "All",
                          systemImage: avatarOnlyControlsExpanded
                            ? "chevron.down" : "chevron.up")
                        .font(.caption).fontWeight(.semibold)
                        .lineLimit(1)
                }
                .accessibilityLabel(avatarOnlyControlsExpanded
                    ? "Show fewer controls"
                    : "Show all controls — glasses, camera, and Vision options")
            }
            if avatarOnlyControlsExpanded {
                avatarOnlyExpandedControls
            }
            Button {
                avatarOnly = false
                avatarOnlyControls = false
            } label: {
                Label("Show call screen",
                      systemImage: "rectangle.expand.vertical")
                    .font(.caption).fontWeight(.semibold)
                    .lineLimit(1)
            }
            if inCall {
                callDockRow
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background { FloatingCapsuleBackground() }
            }
            Text("Tap the avatar again to hide controls")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.55))
        .cornerRadius(20)
        .padding(.horizontal, 12)
    }

    /// The expanded full-screen controls (v0.94.20,
    /// Glenn): everything the normal call screen
    /// carries for the avatar and the camera —
    /// glasses/eyeball reflection on/off and its
    /// adjust row, flip/both/torch, Vision quality,
    /// and the auto-start Vision toggle — scrollable
    /// so it fits over the avatar at any framing.
    private var avatarOnlyExpandedControls: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Toggle("Glasses",
                           isOn: Binding(
                            get: { eyeReflectionOn },
                            set: { _ in toggleEyeReflection() }))
                        .font(.caption)
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if call.watchOn {
                        watchControlsRow
                    }
                }
                // v0.100.15: the avatar switch rides the
                // popup itself, shown whether glasses are
                // on or off and whether Vision is running
                // — turning glasses off keeps this menu
                // open (toggleEyeReflection reopens it),
                // so Show avatar is never stranded inside
                // a menu that cannot come back.
                showAvatarToggle
                // Unified call-controls menu (v0.100.19,
                // Glenn): the SAME Look/Listen/Auto/Pin +
                // Quick/Balanced/Detailed menu the normal
                // call screen's control bar carries, same
                // order and labels — through v0.100.18
                // this avatar menu had quality but no
                // vision modes, and the call bar could
                // hide quality. One menu, both views.
                unifiedCallControlsMenu
                    .environment(\.colorScheme, .dark)
                if eyeReflectionActive {
                    eyeAdjustRow
                        .environment(\.colorScheme, .dark)
                }
                // Auto-start Vision lives in ONE home now
                // (v0.100.1, Glenn): Settings, next to
                // Start in a voice call. No second toggle
                // here to hunt between.
                Text("Auto-start call + Watching: Settings → Start in a voice call / Start Vision automatically on calls.")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
        }
        .frame(maxHeight: 300)
    }

    private var headerSection: AnyView {
        return AnyView(Group {
        // No avatar (v0.83.0): the camera maximizes to
        // the whole stage, Grok-shaped — flip/torch
        // circles float bottom-left over the picture,
        // the Watching promise rides top-left, and the
        // Show avatar pill top-right is the way back.
        // With no camera running there is nothing to
        // maximize, so the stage collapses to that
        // pill alone and the transcript takes the room.
        if caretakerBare {
            stageSection
        } else if fullBleedCamera {
            // The camera is the screen (v0.84.0, behind
            // this stack — see body): what floats here is
            // the Watching promise top-left, the Show
            // avatar pill top-right, and flip/torch
            // circles under them, Grok's arrangement.
            // The words never leave the screen while the
            // camera runs, full-bleed included.
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    onAirPill
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.55))
                        .cornerRadius(999)
                    Spacer(minLength: 8)
                    showAvatarPill
                }
                watchControlsRow
            }
            .padding(.top, 12)
        } else if stageHidden {
            if call.watchOn {
                cameraFullStage
            } else {
                VStack(spacing: 8) {
                    showAvatarPill
                    if call.screenSharing {
                        screenTile
                            .frame(height: 150)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            }
        } else {
            stageSection
        }
            })
    }

    /// The full-stage camera (v0.83.0): the Watch
    /// preview at the stage's whole width and a tall
    /// frame, controls floating over it — the shape
    /// Glenn pointed at on Grok's vision screen,
    /// adapted: GUS keeps Speaker/Mute/End up top and
    /// the transcript below; only the picture grows.
    private var cameraFullStage: some View {
        WatchPreviewHost(view: call.watchPreviewView)
            .frame(maxWidth: .infinity)
            .frame(height: 440)
            .background(Color.black)
            .cornerRadius(16)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                watchControlsRow
                    .padding(12)
            }
            .overlay(alignment: .topLeading) {
                onAirPill
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.55))
                    .cornerRadius(999)
                    .padding(10)
            }
            .overlay(alignment: .topTrailing) {
                showAvatarPill
                    .padding(10)
            }
            .overlay { captureFlashRing(cornerRadius: 16) }
            .padding(.top, 12)
            .accessibilityLabel("Your camera, full stage — avatar hidden")
    }

    /// The way back from no-avatar (v0.83.0): one
    /// floating pill, always on screen while the
    /// avatar is hidden, so hiding him can never
    /// strand the operator without a face to tap.
    private var showAvatarPill: some View {
        Button {
            avatarHidden = false
            stageThumb = false
            avatarFraming = "upper"
        } label: {
            Label("Show avatar", systemImage: "person.crop.circle")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.55))
                .cornerRadius(999)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show avatar")
    }

    @ViewBuilder
    private var stageSection: AnyView {
        return AnyView(Group {
        // The stage (v0.81.0, Glenn's redesign): Gus is
        // the screen. Head-and-shoulders big by default,
        // a tap steps him back to full body (still big),
        // another tap shrinks him to the face thumbnail,
        // another brings him back — the persona picker
        // rides the long press, as it has since the stage
        // arrived. The camera, while Watching, is the
        // picture-in-picture in the corner: draggable,
        // tap to pop it larger, never dominant. The
        // shared screen takes the same PiP shape under
        // it. Through v0.80.1 this section inverted all
        // of it while Watching — persona tile 104 beside
        // a wide camera tile — which is the layout
        // Glenn's field shot indicted.
        ZStack(alignment: .topTrailing) {
            personaFaceButton(side: stageSide)
                .frame(maxWidth: .infinity)
            if eyeReflectionActive && !caretakerBare {
                eyeReflectionPair()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // Camera controls pinned INSIDE the stage's
            // bottom-left in every framing (v0.92.7):
            // flip/both/eye/torch were half-covered by
            // the stage edge in Face and unreachable in
            // Full body. Mid-call controls never hide.
            if call.watchOn && !caretakerBare {
                VStack {
                    Spacer()
                    HStack {
                        watchControlsRow
                            .padding(6)
                            .background(Color.black.opacity(0.45))
                            .cornerRadius(999)
                        Spacer()
                    }
                    .padding(.leading, 10)
                    .padding(.bottom, 10)
                }
            }
            if call.watchOn || call.screenSharing {
                VStack(alignment: .trailing, spacing: 8) {
                    if call.watchOn && !eyeReflectionActive {
                        cameraPiP
                    }
                    if call.screenSharing {
                        screenTile
                            .frame(width: pipLarge ? 220 : 148,
                                   height: pipLarge ? 150 : 96)
                    }
                }
                .offset(pipOffset)
            }
        }
        .frame(height: stageHeight)
        .padding(.top, inCall ? 4 : 12)
        // Framing + pupil alignment (v0.92.0): always
        // reachable under the stage, never buried in
        // the collapsible bar (standing friction).
        if !caretakerBare && !stageThumb && !controlBarExpanded {
            framingPicker
            HStack(spacing: 16) {
                Button {
                    avatarOnly = true
                    avatarOnlyControls = false
                } label: {
                    Label("Avatar full screen", systemImage: "person.crop.rectangle")
                        .font(.caption).fontWeight(.semibold)
                }
                .accessibilityLabel("Avatar full screen — hide everything except the avatar; tap to restore")
                Toggle("Captions", isOn: $avatarOnlyCaptions)
                    .font(.caption)
                    .accessibilityLabel("Closed captions over avatar full screen")
                if showMovesButton {
                    Button { showMovesSheet = true } label: {
                        Label("Moves", systemImage: "figure.dance")
                            .font(.caption).fontWeight(.semibold)
                    }
                    .accessibilityLabel("Moves — buttons for everything the avatar can do")
                }
            }
            .padding(.horizontal, 24)
            if eyeReflectionActive {
                eyeAdjustRow
            }
        }
            })
    }

    private var stageHeight: CGFloat {
        if caretakerBare { return 430 }
        if stageThumb || controlBarExpanded { return 116 }
        // v0.92.8: transcript expanded — stage yields so
        // avatar eyes and the Vision dock stay on screen.
        if transcriptExpanded && inCall { return 190 }
        // v0.92.7 cap: the old Full/Face heights pushed the
        // composer and the Vision dock off the bottom
        // (Glenn could not start video from Full body).
        // The stage yields; mid-call controls never do.
        // v0.94.9 (Glenn): the stage yields so the
        // whole call fits one screen — Vision dock
        // included — with no scrolling.
        switch avatarFraming {
        case "face": return inCall ? 248 : 300
        case "full": return inCall ? 272 : 340
        default: return inCall ? 216 : 240
        }
    }

    private var framingPicker: some View {
        Picker("Avatar framing", selection: $avatarFraming) {
            Text("Face").tag("face")
            Text("Upper body").tag("upper")
            Text("Full body").tag("full")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 24)
        .accessibilityLabel("Avatar framing — Face, Upper body, or Full body")
    }

    /// Pupil alignment controls (v0.92.0): spacing is
    /// the alignment killer (cheeks vs pupils), so it
    /// gets its own steppers beside size and reset.
    /// Dragging the pair itself moves it; pinch resizes.
    private var eyeAdjustRow: some View {
        // Two rows (v0.92.8): one row squeezed "Size"
        // into a vertical wrap (Glenn's shot). Labels
        // fixed-size, never wrap.
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Text(eyeStyle == "glasses" ? "Glasses" : "Pupils")
                    .font(.caption).fontWeight(.semibold)
                    .fixedSize()
                Picker("Eye style", selection: $eyeStyle) {
                    Text("Eyeballs").tag("eyeballs")
                    Text("Glasses").tag("glasses")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 170)
                Button(eyeAutoActive ? "Auto ✓" : "Auto") {
                    eyeAutoAlign = true
                    eyeManualOverride = false
                }
                .font(.caption).fontWeight(.semibold)
                .fixedSize()
                .accessibilityLabel("Auto — the pupils or glasses stay seated in his eyes on their own. Tap to re-enable after a manual drag.")
                Button("Reset") { resetEyeAlignment() }
                    .font(.caption).fontWeight(.semibold)
                    .fixedSize()
            }
            HStack(spacing: 16) {
                eyeStepper(label: "Spacing", minus: "arrow.left.and.right") {
                    setEyeAlignment(spacing: max(4, eyeSpacing - 4))
                } plus: {
                    setEyeAlignment(spacing: min(180, eyeSpacing + 4))
                }
                eyeStepper(label: "Size", minus: "circle") {
                    setEyeAlignment(diameter: max(8, eyeDiameter - 3))
                } plus: {
                    setEyeAlignment(diameter: min(72, eyeDiameter + 3))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.10))
        .cornerRadius(12)
    }

    private func eyeStepper(label: String, minus: String,
                            minusAction: @escaping () -> Void,
                            plus: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).foregroundColor(.secondary)
                .lineLimit(1).fixedSize()
            Button { minusAction() } label: {
                Image(systemName: "minus.circle.fill")
            }
            .accessibilityLabel("Pupil \(label.lowercased()) smaller")
            Button { plus() } label: {
                Image(systemName: "plus.circle.fill")
            }
            .accessibilityLabel("Pupil \(label.lowercased()) larger")
        }
        .buttonStyle(.plain)
    }

    /// The stage face's side: thumbnail, in-call big, or
    /// the pre-call 232 the screen has always opened
    /// with (nothing competes pre-call; in call, big is
    /// the point and the transcript flexes around it —
    /// its 120 floor still holds). v0.84.0: an expanded
    /// control bar steps the stage down to thumbnail
    /// size for as long as it is open — the controls the
    /// operator just asked for outrank the portrait, and
    /// collapsing the bar gives Gus his size back.
    private var stageSide: CGFloat {
        if caretakerBare { return 380 }
        if stageThumb || controlBarExpanded { return 104 }
        if transcriptExpanded && inCall { return 176 }
        switch avatarFraming {
        case "face": return inCall ? 240 : 288
        case "full": return inCall ? 150 : 183
        default: return inCall ? 208 : 228
        }
    }

    /// One tap on the stage: head → full body →
    /// thumbnail → hidden → (Show avatar pill) head.
    /// The framing flip is the VRM stage's own
    /// (vrmFullBody); the portrait face has no full
    /// body, so its cycle is big → thumbnail → hidden.
    /// The hidden step (v0.83.0) is Glenn's minimizing
    /// door to no-avatar: keep tapping smaller and
    /// the avatar steps off entirely, leaving the
    /// camera the whole stage.
    private func cycleStage() {
        // v0.94.19: in avatar-only the avatar tap
        // toggles controls (the stage's own tap) — it
        // must not also cycle framing underneath.
        guard !avatarOnly, !caretakerBare else { return }
        if stageThumb {
            stageThumb = false
            avatarFraming = "upper"
            avatarHidden = true
        } else if avatarFraming == "face" {
            avatarFraming = "upper"
        } else if avatarFraming == "upper" {
            avatarFraming = "full"
        } else {
            stageThumb = true
            avatarFraming = "upper"
        }
    }

    /// The camera picture-in-picture (v0.81.0): the
    /// Watch preview in a corner tile the operator can
    /// drag around the stage and tap to pop larger (and
    /// back). Drag is clamped to the stage's rough
    /// bounds so the tile can't be lost off-screen; the
    /// preview surface itself is the session's one
    /// WatchPreviewHost, unchanged.
    /// The capture-flash ring (v0.86.0): a thin accent
    /// border that pulses once per snapshot — the
    /// camera-shutter blink, never a white flash.
    private func captureFlashRing(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(Color.accentColor,
                    lineWidth: captureFlashOn ? 3 : 0)
            .opacity(captureFlashOn ? 1 : 0)
            .allowsHitTesting(false)
            .onChange(of: call.captureFlashSeq) { _, _ in
                if reduceMotion {
                    captureFlashOn = true
                    Task {
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        captureFlashOn = false
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.12)) {
                        captureFlashOn = true
                    }
                    Task {
                        try? await Task.sleep(nanoseconds: 220_000_000)
                        withAnimation(.easeIn(duration: 0.35)) {
                            captureFlashOn = false
                        }
                    }
                }
            }
    }

    private var cameraPiP: some View {
        WatchPreviewHost(view: call.watchPreviewView)
            .frame(width: pipLarge ? 232 : 148,
                   height: pipLarge ? 164 : 104)
            .background(Color.black)
            .cornerRadius(12)
            .clipped()
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
            }
            .overlay { captureFlashRing(cornerRadius: 12) }
            // Flip/Both/Eye/Torch pin to the stage's
            // bottom-left (stageSection, v0.92.7), not
            // the PiP — one row, every framing.
            .contentShape(Rectangle())
            // v0.94.19 (Glenn): ONE high-priority gesture
            // owns the PiP — a tap resizes the PiP only
            // and never falls through to the avatar-only
            // stage tap that toggles controls (two plain
            // onTapGestures, parent + child, both fired);
            // a drag still moves it. Tap = release with
            // barely any travel.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard abs(value.translation.width) > 6
                            || abs(value.translation.height) > 6
                        else { return }
                        pipOffset = CGSize(
                            width: min(max(value.translation.width, -220), 24),
                            height: min(max(value.translation.height, -8), 260))
                    }
                    .onEnded { value in
                        if abs(value.translation.width) <= 6
                            && abs(value.translation.height) <= 6 {
                            pipLarge.toggle()
                        }
                    }
            )
            .accessibilityLabel("Your camera — drag to move, tap to resize")
    }

    /// The pupil reflections (v0.90.5): two circles of
    /// the front camera (back only when that is all that
    /// is running) riding where the avatar's eyes sit in
    /// the head-and-shoulders framing — upper center,
    /// symmetric — with a light ring and a gloss so they
    /// read as a reflection in an eye, not two small TVs.
    /// Drag moves the pair together, spacing preserved;
    /// tap pops them larger and back, the PiP's gestures.
    /// The frames are the capture's latest stills,
    /// refreshed a few times a second — a reflection
    /// shimmers, it does not need to be live video, and
    /// the one preview surface stays the PiP's.
    /// Explicit diameter/spacing/offset (v0.99.1) are
    /// the full-screen auto placement, already in
    /// points at that size; nil keeps the scaled
    /// call-screen alignment exactly as before.
    private func eyeReflectionPair(
        scale: CGFloat = 1,
        explicitDiameter: CGFloat? = nil,
        explicitSpacing: CGFloat? = nil,
        explicitOffset: CGSize? = nil) -> some View {
        let diameter = explicitDiameter
            ?? CGFloat(eyeDiameter) * scale
        let spacing = explicitSpacing
            ?? CGFloat(eyeSpacing) * scale
        let pairOffset = explicitOffset ?? CGSize(
            width: CGFloat(eyeDX) * scale,
            height: CGFloat(eyeDY) * scale)
        let glasses = eyeStyle == "glasses"
        return ZStack {
            if glasses {
                // Frame bridge + temples (v0.92.8): one bar
                // through both lenses, mirrored-glasses read.
                Capsule()
                    .fill(Color.black.opacity(0.85))
                    .frame(width: spacing + diameter * 2.6,
                           height: max(3, diameter * 0.10))
            }
            HStack(spacing: spacing) {
                // Dual lenses (v0.92.16): Both mode puts
                // front in the left lens, rear in the
                // right; otherwise both lenses mirror
                // the one running camera.
                eyeReflectionCircle(diameter: diameter, front: true)
                eyeReflectionCircle(
                    diameter: diameter,
                    front: !call.eyeReflectionBoth)
            }
        }
        // Generous hit area (v0.92.0): the pair is the
        // drag target, padded well past the circles so
        // the stage tap underneath can't steal it.
        .frame(width: spacing + diameter * 2 + 44,
               height: diameter + 44)
        .contentShape(Rectangle())
        .offset(pairOffset)
        .highPriorityGesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    if eyeDragBase == nil {
                        eyeDragBase = CGSize(width: eyeDX, height: eyeDY)
                    }
                    let base = eyeDragBase ?? .zero
                    // Clamp inside the stage (v0.92.7):
                    // the pair can never be dragged or
                    // left off-screen where it is lost.
                    let maxDX = max(0, 160 - (eyeSpacing + eyeDiameter) / 2)
                    let maxDY = max(0, Double(stageHeight) / 2 - 24)
                    setEyeAlignment(
                        dx: min(max(base.width + value.translation.width, -maxDX), maxDX),
                        dy: min(max(base.height + value.translation.height, -maxDY), maxDY))
                }
                .onEnded { _ in eyeDragBase = nil }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    if eyePinchBase == nil { eyePinchBase = eyeDiameter }
                    let base = eyePinchBase ?? eyeDiameter
                    setEyeAlignment(diameter: min(max(base * Double(value), 8), 72))
                }
                .onEnded { _ in eyePinchBase = nil }
        )
        .accessibilityLabel("Your reflection in the avatar's eyes — drag to align with his eyes, pinch to resize, spacing and size steppers below the stage")
    }

    private func eyeReflectionCircle(diameter: CGFloat, front: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { _ in
            Group {
                if let image = call.eyeReflectionBoth
                    ? call.eyeReflectionImage(front: front)
                    : call.eyeReflectionImage() {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        // A reflection flips: the front
                        // feed mirrors, as the preview
                        // layer mirrors it. The rear lens
                        // does not flip.
                        .scaleEffect(
                            x: (call.eyeReflectionBoth ? front
                                : call.eyeReflectionIsFront) ? -1 : 1,
                            y: 1)
                } else {
                    Color.black.opacity(0.85)
                }
            }
            .frame(width: eyeStyle == "glasses" ? diameter * 1.5 : diameter,
                   height: eyeStyle == "glasses" ? diameter * 1.12 : diameter)
            .clipShape(RoundedRectangle(
                cornerRadius: eyeStyle == "glasses" ? diameter * 0.32 : diameter / 2))
            .opacity(0.94)
            .overlay {
                RoundedRectangle(
                    cornerRadius: eyeStyle == "glasses" ? diameter * 0.32 : diameter / 2)
                    .stroke(eyeStyle == "glasses"
                        ? Color.black.opacity(0.9)
                        : Color.white.opacity(0.55),
                        lineWidth: eyeStyle == "glasses" ? 3 : 1.5)
            }
            .overlay {
                // The gloss: a soft light fall from the
                // top — pupil reflection, or mirrored-lens
                // sheen in Glasses mode (v0.92.8).
                RoundedRectangle(
                    cornerRadius: eyeStyle == "glasses" ? diameter * 0.32 : diameter / 2)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(
                                        eyeStyle == "glasses" ? 0.42 : 0.28),
                                     Color.white.opacity(0.0)],
                            startPoint: .topLeading,
                            endPoint: .center))
                    .allowsHitTesting(false)
            }
            .overlay { captureFlashRing(cornerRadius: diameter / 2) }
        }
    }

    /// The mode line under the persona's name — and, since
    /// v0.74.0, the NAME of the brain doing the talking.
    /// Glenn's field call: the model was visible before a
    /// call (Chat's header) and invisible during one,
    /// which made comparing brains mid-test guesswork.
    /// On-device names the resolved brain the call loaded
    /// (the persona's own assignment, the same resolution
    /// Chat shows); Core names the core's brain.
    private var modeLineText: String {
        switch call.callMode {
        case .onDevice:
            return "On-device · \(ActiveBrain.runningNowLine)"
        case .core:
            return "Core — Muse Spark on your Mac · this iPhone is the face and voice."
        }
    }

    /// The mode switch (v0.50.0; moved into the
    /// collapsible control bar in v0.81.0 — the line
    /// still NAMES the running call's mode, and tapping
    /// it picks the mode the NEXT call starts in; see
    /// controlBar).
    private var modeMenu: some View {
        // The mode line is a switch now (v0.50.0, Glenn:
        // the On-device ↔ Core choice was too hard to
        // find, buried in Settings). The line still NAMES
        // the running call's mode — that stays the truth
        // about THIS call — and tapping it picks the mode
        // the NEXT call starts in: it writes the same
        // CallMode.preferred the Settings picker writes,
        // and CallSession reads that preference once, in
        // startCall, so a call never hot-swaps under the
        // operator's thumb (the input mode's standing
        // rule). Chat's header carries the same switch as
        // a segmented control; both doors write the one
        // preference.
        Menu {
            ForEach(CallMode.allCases) { mode in
                Button {
                    CallMode.preferred = mode
                } label: {
                    if mode == CallMode.preferred {
                        Label(mode.displayName, systemImage: "checkmark")
                    } else {
                        Text(mode.displayName)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(modeLineText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Call mode — tap to choose where the next call's brain lives")
    }

    private var statusBlock: AnyView {
        return AnyView(Group {
        // Who you're talking to (v0.32.0): the active
        // persona's name under the face, always on this
        // screen — a call is the one place the operator
        // couldn't tell whose voice they were hearing
        // (Glenn, 2026-11-27). The name is
        // LocalBrain.activeDisplayName, the one derivation
        // every surface shares, and it moves with the pick
        // (see personaSelection above).
        //
        // v0.84.0: one VStack of its own so the block can
        // compact as a unit — expanded control bar or
        // full-bleed camera, the name and status share
        // tighter spacing and one line each, and over the
        // camera the whole block floats on a translucent
        // dark capsule with white words (the picture
        // behind it is whatever the room is; the words
        // must read against all of it).
        VStack(spacing: controlBarExpanded || fullBleedCamera ? 2 : 6) {
            Text(LocalBrain.activeDisplayName)
                .font(inCall ? .headline : .title3)
                .fontWeight(.semibold)
                .foregroundColor(fullBleedCamera ? .white : .primary)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)

            // Layout discipline (v0.17.0): every text on
            // this screen is width-flexible — it wraps or
            // shrinks inside the screen's margins, never
            // hard-clips at the edges.
            Text(statusText)
                .font(inCall ? .subheadline : .headline)
                .foregroundColor(fullBleedCamera ? .white : .primary)
                .multilineTextAlignment(.center)
                .lineLimit(inCall ? 1 : 3)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)

            // The four notices (speech / watch / screen /
            // error) are transient status, not reading
            // material: while a call is live each is capped
            // at 2 lines (v0.47.2) so a stack of them can't
            // crowd the transcript off the screen; pre-call
            // they keep 3, when nothing competes. v0.84.0:
            // an expanded bar caps them at 1 — the controls
            // the operator opened outrank a notice's second
            // line, and the full words return on collapse.
            if let notice = call.speechNotice {
                statusNotice(notice)
            }
            // The voice-switch confirmation in words
            // (v0.91.3), beside the other notices: the
            // spoken "How's this one?" only sounds when
            // the call is idle, so the words always land
            // here — and in the transcript and chat.
            if let note = call.voiceSwitchNote {
                statusNotice(note)
            }
            if let notice = call.watchNotice {
                statusNotice(notice)
            }
            if let notice = call.screenNotice {
                statusNotice(notice)
            }
            if let error = call.errorText {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(controlBarExpanded ? 1 : (inCall ? 2 : 3))
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                if call.brainLoadFailed {
                    Button {
                        CallMode.preferred = .core
                        call.startCall()
                    } label: {
                        Label("Switch to Core and call",
                              systemImage: "phone.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, fullBleedCamera ? 14 : 0)
        .padding(.vertical, fullBleedCamera ? 8 : 0)
        .background(fullBleedCamera ? Color.black.opacity(0.45) : Color.clear)
        .cornerRadius(16)
            })
    }

    private func statusNotice(_ notice: String) -> some View {
        Text(notice)
            .font(.caption)
            .foregroundColor(fullBleedCamera ? .white.opacity(0.85) : .secondary)
            .multilineTextAlignment(.center)
            .lineLimit(controlBarExpanded ? 1 : (inCall ? 2 : 3))
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The collapsible control bar (v0.81.0, Glenn's
    /// redesign): everything that used to stack around
    /// the face — the On-device/Core mode line, the
    /// Watching pill with Flip/Both/Torch, the
    /// Quick/Balanced/Detailed pick, Share screen —
    /// collapses into one thin bar above the composer.
    /// Collapsed, the bar is one line: while the camera
    /// runs it carries the red dot and the promise
    /// ("Watching — frames aren't saved") itself, so
    /// there is still no state in which the camera runs
    /// without those words on screen; otherwise it
    /// names the call's mode. A tap expands the full
    /// controls; another tap tucks them away.
    private var controlBar: AnyView {
        return AnyView(Group {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if !caretakerLocked || caretakerPermissive {
                    withAnimation(.easeOut(duration: 0.2)) {
                        controlBarExpanded.toggle()
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if call.watchOn {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                        (Text("Watching").fontWeight(.semibold)
                         + Text(" — frames aren't saved").foregroundColor(.secondary))
                            .font(.caption)
                            .lineLimit(1)
                    } else if call.visionMode == .pinned, !call.pinnedTask.isEmpty {
                        (Text("Pinned: ").fontWeight(.semibold)
                         + Text(call.pinnedTask).foregroundColor(.secondary))
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text(modeLineText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: controlBarExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controlBarExpanded
                ? "Call controls — tap to collapse"
                : "Call controls — tap to expand")

            if controlBarExpanded && caretakerLocked && caretakerPermissive {
                // Permissive (v0.100.30): vision modes +
                // quality only — still no persona, voice,
                // brain, mode, or settings doors.
                unifiedCallControlsMenu
            }
            if controlBarExpanded && !caretakerLocked {
                // Order is the fix (v0.83.0): through
                // v0.82.0 the expanded bar stacked mode,
                // vision modes, the Watching pill, Flip/
                // Torch, THEN Quick/Balanced/Detailed —
                // and its own height pushed the quality
                // pick below the screen (Glenn's field
                // shot: bar open, no Q/B/D in view).
                // Flip/Torch now float on the camera,
                // the Watching promise already rides
                // this bar's header line, and the
                // quality pick sits directly under the
                // vision modes it siblings — expanded,
                // both segmented rows are in view
                // without scrolling.
                modeMenu
                // Unified call-controls menu (v0.100.19,
                // Glenn): Look/Listen/Auto/Pin AND
                // Quick/Balanced/Detailed together, always
                // — through v0.100.18 quality hid unless
                // Watching on-device, so the vision menu
                // showed modes with no quality pick. The
                // avatar-fullscreen menu carries this
                // exact component, same order/labels.
                unifiedCallControlsMenu
                if call.dogSessionActive
                    || LocalBrain.activeStarter?.id == DogCompanion.personaID {
                    dogCadenceRow
                }
                // No-avatar (v0.83.0): the same switch
                // Settings → Voice carries, here where
                // the stage is — hiding him hands the
                // camera the whole stage.
                Toggle("Hide avatar — camera takes the stage", isOn: $avatarHidden)
                    .font(.caption)
                // Hide transcript (v0.84.0): the same switch
                // Settings → Voice carries and the panel's
                // minimize button writes — folding the
                // panel hands its room to the stage/camera.
                Toggle("Hide transcript — stage takes the room", isOn: $transcriptHidden)
                    .font(.caption)
                if call.screenSharing {
                    screenSharingPill
                }
                // Screen viewing (v0.45.0): the Share
                // screen row lives here now (v0.81.0) —
                // inside the bar with the call's other
                // machinery, not a permanent row under
                // the dock.
                boardAndPhoneRows
                screenShareSection
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Over the full-bleed camera (v0.84.0) the bar is
        // a translucent dark panel floating on the
        // picture, Grok's shape; on the plain screen it
        // keeps its quiet secondary wash.
        .background(fullBleedCamera
            ? Color.black.opacity(0.55)
            : Color.secondary.opacity(0.08))
        .cornerRadius(12)
            })
    }

    /// THE unified call-controls menu (v0.100.19,
    /// Glenn's uniformity call): Look/Listen/Auto/Pin
    /// a task, then Quick/Balanced/Detailed, in that
    /// order with those labels, in BOTH the normal
    /// call screen's expanded control bar and the
    /// avatar-fullscreen (Show avatar) expanded menu.
    /// One component, one state (call.visionMode +
    /// WatchQuality.current), so a pick in either view
    /// is the pick in both. Compact by design — two
    /// segmented rows, one-line captions — so the
    /// expanded menu fits the phone without burying
    /// Flip/Torch (which float on the camera, outside
    /// this menu, and never move). Quality shows even
    /// before Watching starts or in Core mode: it is
    /// the standing pick for the next on-device look,
    /// and hiding it is what split the menus.
    private var unifiedCallControlsMenu: some View {
        VStack(alignment: .leading, spacing: 8) {
            visionModeRow
            watchQualityRow
        }
    }

    /// Vision modes (v0.82.0): Look / Listen / Auto /
    /// Pin a task — buttons in the quality pick's own
    /// segmented shape, because they answer the sibling
    /// question (what the looking is FOR). Look narrates
    /// what it sees; Listen keeps looks silent and
    /// grounds answers; Auto (v0.99.0) lets GUS pick
    /// moment by moment, quiet while the operator talks
    /// or gathers a thought; Pin opens the sheet (or
    /// re-pins the standing task) and steers everything
    /// until unpinned. The pinned task's words sit
    /// under the control while they steer.
    private var visionModeRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Vision mode", selection: Binding(
                get: { call.visionMode },
                set: { mode in
                    if mode == .pinned {
                        pinDraft = call.pinnedTask
                        showPinSheet = true
                    } else {
                        call.setVisionMode(mode)
                    }
                }
            )) {
                ForEach(VisionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            if call.visionMode == .pinned, !call.pinnedTask.isEmpty {
                HStack(spacing: 8) {
                    Text("Pinned: \(call.pinnedTask)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Unpin") { call.unpinVisionTask(transcript: nil) }
                        .font(.caption2)
                }
            } else {
                // One line (v0.100.19): the unified menu
                // must fit expanded on the phone; the
                // long blurb pushed quality below fold.
                Text("Look narrates · Listen answers · Auto picks · Pin stays on a task.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// Dog cadence modes (v0.90.4): Demo / Medium /
    /// Rest-Night — how much company the Dog Companion
    /// gives, in the vision modes' own segmented shape,
    /// shown only while that persona is on. The pick
    /// persists and lands mid-session: Demo is for
    /// showing and testing while the dog is awake,
    /// Rest for the overnight crate. Sleep is silence
    /// in all three.
    private var dogCadenceRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Dog companion cadence", selection: Binding(
                get: { call.dogCadenceMode },
                set: { call.setDogCadenceMode($0) }
            )) {
                ForEach(DogCompanion.CadenceMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(call.dogCadenceMode.blurb)
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The pin-a-task sheet (v0.82.0; redesigned v0.85.0
    /// after Glenn's field shot: the intro overlapped the
    /// header, the examples truncated, and the custom-task
    /// field was squeezed to an invisible line under the
    /// keyboard). Now: a large detent and a ScrollView so
    /// everything is reachable, the custom task field
    /// FIRST and full height with the Pin button right
    /// under it, the examples below in full wrapping text,
    /// and the voice door named last — saying "pin a
    /// task: …" during the call pins it too, and either
    /// way GUS reads the task back out loud so a mishear
    /// is caught at once.
    private var pinSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("GUS stays on the task until you unpin — and reads it back, so a mishear is caught.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your own task")
                            .font(.headline)
                        TextField("Type your own task…", text: $pinDraft, axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.roundedBorder)
                            .focused($pinFocused)
                            .toolbar {
                                ToolbarItemGroup(placement: .keyboard) {
                                    Spacer()
                                    Button("Done") { pinFocused = false }
                                }
                            }
                        Button {
                            pinFocused = false
                            call.pinVisionTask(pinDraft, transcript: nil)
                            showPinSheet = false
                        } label: {
                            Text("Pin this task")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(pinDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Divider()
                    Text("Or pick one of these")
                        .font(.headline)
                    ForEach(VisionMode.pinExamples(forPersonaID: LocalBrain.activeMemoryPersonaID), id: \.self) { example in
                        Button {
                            pinFocused = false
                            call.pinVisionTask(example, transcript: nil)
                            showPinSheet = false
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
                    Text("Or just say it during the call: \u{201C}Gus, pin a task: help me watch Wheel of Fortune and solve it.\u{201D}")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Pin a task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showPinSheet = false }
                }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var inCallSection: AnyView {
        return AnyView(Group {
        if inCall && caretakerBare {
            callDockRow
        } else if inCall {
            // The collapsible control bar (v0.81.0) sits
            // above the composer: one thin bar holding
            // the mode line, the Watching controls, the
            // quality pick, and Share screen — expanded
            // on tap, collapsed by default so the stage
            // and transcript own the screen.
            controlBar

            composer

            // Push to talk (v0.41.0): the hold button
            // exists ONLY when this call runs in
            // push-to-talk mode — a hands-free call's
            // layout is exactly what it has always been.
            if call.inputMode == .pushToTalk {
                pushToTalkButton
            }

            callDockRow
                // Over the full-bleed camera the dock floats
                // on a translucent capsule (v0.84.0), like
                // the top controls — labels never sit bare
                // on the picture.
                .padding(.horizontal, fullBleedCamera ? 10 : 0)
                .padding(.vertical, fullBleedCamera ? 6 : 0)
                .background {
                    if fullBleedCamera {
                        FloatingCapsuleBackground()
                    }
                }
        } else {
            // Stuck-call recovery (v0.50.1): the core
            // refused this call's start because a call is
            // still live there — most likely this phone's
            // own previous call, whose end never landed.
            // The refusal named that session (CallSession
            // .stuckSessionId), so the way out is one tap:
            // end THAT call on the core and start this one.
            // The words above the button are CallSession's
            // (the fail() line in statusBlock); this is
            // just the hand that acts on them.
            if call.stuckSessionId != nil {
                Button {
                    call.endStuckCallAndStart()
                } label: {
                    Label("End that call and start mine", systemImage: "phone.down.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(minWidth: 220)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            startCallButton
        }
            })
    }

    /// The hold-to-talk button (v0.41.0): a press-and-hold,
    /// not a tap — the press barges in and starts the
    /// capture, the release sends it (CallSession
    /// .begin/endPushToTalk). It wears its state: while
    /// held it fills with the accent and its words change,
    /// so the operator can feel the mode from the button
    /// alone, mid-conversation, without reading anything
    /// small. The long-press gesture's pressing callback
    /// reports both edges — and a cancelled press (a
    /// system gesture stealing the touch) reports the
    /// release edge too, so a hold can never stick on.
    private var pushToTalkButton: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(call.pttHolding ? Color.accentColor : Color.secondary.opacity(0.25))
            Label(call.pttHolding ? "Listening — release to send" : "Hold to talk",
                  systemImage: "mic.fill")
                .font(.headline)
                .foregroundColor(call.pttHolding ? .white : .primary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .onLongPressGesture(minimumDuration: 0, maximumDistance: .infinity, pressing: { pressing in
            if pressing {
                call.beginPushToTalk()
            } else {
                call.endPushToTalk()
            }
        }, perform: {})
        .accessibilityLabel("Hold to talk")
    }

    // MARK: - Top controls + dock (v0.50.0)

    /// The call-state controls at the TOP of the screen
    /// (v0.50.0, Glenn's direction; floating capsule since
    /// v0.50.1): Speaker, Mute, Voice (v0.91.3), End —
    /// the controls that say what state the CALL is in,
    /// in the same
    /// places in every view (the capsule lives in
    /// callContent, above headerSection, so the Live Vision
    /// header layout can't move it). Through v0.49.0 these
    /// shared one six-circle row at the bottom with the
    /// camera controls; six equal circles were hard to read
    /// and harder to hit mid-demo, and End — the one
    /// control that must never be hunted for — sat in the
    /// crowd. The circles keep the v0.23.0 language: a
    /// filled accent circle means Speaker is on (the ACTUAL
    /// route, CallSession.outputRouteIsSpeaker, not the
    /// toggle's intent), a filled orange circle means you
    /// are muted, and End is always the red one.
    ///
    /// The capsule (v0.50.1) is one translucent capsule
    /// holding the controls, rendered as
    /// callContent's first element. Its top spacing is
    /// NOT the container's safe area (v0.52.1 — see the
    /// header note: v0.50.1 trusted that negotiation and
    /// the start-in-call cover rendered the capsule
    /// centered on the status bar anyway). The spacing
    /// arrives from body as topClearance — max(the
    /// explicitly read top safe-area inset, 59) + 8 —
    /// and because the capsule is callContent's first
    /// element in EVERY layout (Live Vision swaps only
    /// the header beneath it), the clearance holds there
    /// too: Mute and End stay reachable in Live Vision
    /// exactly where they are here.
    private func topControlsRow(topClearance: CGFloat) -> AnyView {
        return AnyView(Group {
        HStack(spacing: 4) {
            if !caretakerBare {
                speakerControl
            }

            CallControlButton(
                title: call.isMuted ? "Muted" : "Mute",
                systemImage: call.isMuted ? "mic.slash.fill" : "mic.fill",
                filled: call.isMuted,
                fillColor: .orange
            ) { call.setMuted(!call.isMuted) }

            // Voice (v0.91.3): switch the speaking voice
            // without ending the call. It lives in this
            // capsule — always in view, never inside the
            // collapsible bar — because a mid-call control
            // that hides is a control that isn't there
            // when the conversation wants it. The sheet
            // names the current voice; the button's
            // accessibility label carries it too.
            if !caretakerLocked {
            CallControlButton(
                title: "Voice",
                systemImage: "waveform",
                filled: false,
                fillColor: .accentColor
            ) { showVoiceSwitcher = true }
            .accessibilityLabel("Voice — now \(KokoroVoice.selected.displayName). Tap to switch voice mid-call; the call keeps going.")
            }

            if !caretakerLocked {
            // Persona pull-down (v0.92.8, Glenn): switch
            // persona mid-call beside Voice — voice and
            // brain follow the persona, call continues.
            Menu {
                ForEach(personaShelf.visibleShelf, id: \.id) { starter in
                    Button {
                        switchPersonaMidCall(starter)
                    } label: {
                        if LocalBrain.activeStarter?.id == starter.id {
                            Label(starter.name, systemImage: "checkmark")
                        } else {
                            Text(starter.name)
                        }
                    }
                }
            } label: {
                VStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .fill(Color.secondary.opacity(0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: "person.2.fill")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    Text("Persona")
                        .font(.caption2)
                        .frame(maxWidth: .infinity)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
            }
            .accessibilityLabel("Persona — switch persona mid-call; voice and brain follow, the call keeps going")

            // Brain pull-down (v0.92.16, Glenn): switch
            // brains mid-call beside Persona/Voice;
            // downloaded only, loads next turn.
            BrainPullDown()
            }

            CallControlButton(
                title: "End",
                systemImage: "phone.down.fill",
                filled: true,
                fillColor: .red
            ) { call.endCall(); dismiss() }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            FloatingCapsuleBackground()
        }
        .padding(.top, topClearance)
            })
    }

    /// Mid-call persona switch (v0.92.8): same write the
    /// picker makes — prompt + assigned voice — without
    /// ending the call; brain resolves per persona on the
    /// next turn.
    private func switchPersonaMidCall(_ starter: PersonaStarter) {
        LocalBrain.customPrompt = starter.effectivePrompt
        if let voice = KokoroVoice.all.first(
            where: { $0.id == starter.assignedVoiceID }) {
            KokoroVoice.selected = voice
        }
        eyeManualOverride = false
    }

    /// The pre-call way out (v0.50.1): through v0.50.0 Done
    /// was a navigation-bar toolbar item; with the bar
    /// hidden it becomes a small floating pill at the
    /// top-left, in the capsule's language, occupying the
    /// same first slot of callContent the in-call capsule
    /// takes — so the top of this screen has exactly one
    /// floating element in either state, under the same
    /// owned topClearance (v0.52.1). The action is the
    /// v0.29.0 one, unchanged: dismiss back to Chat without
    /// calling. (While a Core session is somehow live,
    /// dismissing still ends it core-side — CallSession's
    /// teardown safety net fires the same end POST End
    /// sends; see CallSession.deinit.)
    private func donePillRow(topClearance: CGFloat) -> some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.headline)
                    .foregroundColor(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background {
                        FloatingCapsuleBackground()
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done")

            Spacer()
        }
        .padding(.top, topClearance)
    }

    /// Speaker, the ONE audio control (v0.50.0): a tap
    /// toggles speaker ↔ earpiece (the menu's primary
    /// action — CallSession.setSpeaker, whose route is now
    /// verified after the tap; see verifySelectedRoute),
    /// and a long-press opens the menu: Speaker and
    /// Earpiece as explicit picks, and the door to every
    /// other route the phone can see (Bluetooth, the car,
    /// AirPlay) on the devices sheet. Through v0.49.0 a
    /// separate Devices circle carried the system route
    /// picker; Glenn's ruling folds it in here — one
    /// button owns all audio routing, and the picker
    /// itself (CallRouteButton) survives on the sheet.
    /// The face is CallControlButton's shape, drawn here
    /// because a Menu's label is not a Button.
    private var speakerControl: some View {
        Menu {
            Button {
                call.setSpeaker(true)
            } label: {
                Label("Speaker", systemImage: "speaker.wave.2.fill")
            }
            Button {
                call.setSpeaker(false)
            } label: {
                Label("Earpiece", systemImage: "ear.fill")
            }
            Divider()
            Button {
                showRouteDevices = true
            } label: {
                Label("All audio devices…", systemImage: "airplayaudio")
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(call.outputRouteIsSpeaker ? Color.accentColor : Color.secondary.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: call.outputRouteIsSpeaker ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.title3)
                        .foregroundColor(call.outputRouteIsSpeaker ? .white : .secondary)
                }
                Text("Speaker")
                    .font(.caption2)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        } primaryAction: {
            call.setSpeaker(!call.outputRouteIsSpeaker)
        }
        .accessibilityLabel("Speaker — tap to toggle speaker and earpiece, long-press for audio devices")
    }

    /// The devices sheet (v0.50.0): the system route
    /// picker, big and centered — the same CallRouteButton
    /// that sat in the old control row, behind the Speaker
    /// menu now. Tapping it opens the system's own route
    /// sheet (Bluetooth headsets, the car, AirPlay — every
    /// output the phone can see); picking one routes the
    /// call like any route change, and an external route
    /// outranks the Speaker toggle until the device goes
    /// away (CallSession's standing rule).
    private var routeDevicesSheet: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Pick where this call's sound goes — the system's list, with every output this iPhone can see. The Speaker button on the call screen still toggles between the speaker and the earpiece.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                CallRouteButton()
                Spacer()
            }
            .padding(24)
            .navigationTitle("Audio devices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showRouteDevices = false }
                }
            }
        }
    }

    /// The mid-call voice switcher (v0.91.3): the whole
    /// catalog over the live call, grouped under its one
    /// source — every voice here is on-device Kokoro on
    /// this iPhone (v0.91.2's labeling; there is no
    /// system or external voice in this list) — with the
    /// current voice checkmarked and badged (your pick,
    /// the shipped voice, or the default). Tapping a
    /// voice switches it in place through
    /// CallSession.switchVoice and closes the sheet:
    /// the call keeps going, the pick is saved as this
    /// persona's voice, and the next sentence speaks in
    /// it. There is no Hear button here — previews never
    /// talk over a call (VoiceChoiceRow's own rule), and
    /// switching IS the audition: talk back and hear it.
    /// Tapping the current voice just closes the sheet.
    private var voiceSwitcherSheet: some View {
        let persona = LocalBrain.activeStarter
        let current = KokoroVoice.selected
        return NavigationStack {
            List {
                Section {
                    ForEach(KokoroVoice.all) { voice in
                        VoiceChoiceRow(
                            voice: voice,
                            selected: current.id == voice.id,
                            previewLine: persona?.previewLine
                                ?? "Hi, I'm Gus. How's this voice?",
                            badge: current.id == voice.id
                                ? voiceSwitcherBadge(persona)
                                : nil
                        ) {
                            if voice.id != current.id {
                                call.switchVoice(to: voice)
                            }
                            showVoiceSwitcher = false
                        }
                    }
                } header: {
                    Text("On-device Kokoro · this iPhone")
                } footer: {
                    Text(persona.map {
                        "Picking a voice switches \($0.name) to it right now, mid-call, and saves it as \($0.name)'s own voice. The call, the persona, and the camera keep going exactly as they are — just talk back to hear it."
                    } ?? "Picking a voice switches GUS to it right now, mid-call, and saves it as the default voice. The call and the camera keep going exactly as they are — just talk back to hear it.")
                }
            }
            .navigationTitle(persona.map { "Voice for \($0.name)" } ?? "Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showVoiceSwitcher = false }
                }
            }
        }
    }

    /// Whose pick the current voice is, for the
    /// switcher row's badge (v0.91.3): the persona
    /// card's own words (v0.91.2), or the default when
    /// no persona is on.
    private func voiceSwitcherBadge(
        _ persona: PersonaStarter?
    ) -> String {
        guard let persona else { return "default voice" }
        return PersonaVoiceAssignment.voiceID(
            forPersona: persona.id) != nil
            ? "your pick" : "shipped voice"
    }

    /// The bottom dock (v0.50.0): exactly two targets,
    /// each half the screen wide — the two things a call
    /// can DO, as opposed to the call-state controls up
    /// top. The labels say what happens (Glenn: "Watch"
    /// vs "Vision" confused even him): Analyze Photo sends
    /// one photo as the next turn — taken on the spot
    /// (v0.36.0's camera, renamed) or chosen from the
    /// library (v0.62.0; the button asks which first);
    /// Vision is the call's camera as the persona's
    /// eyes (v0.37.0's Watch; renamed Live Vision in
    /// v0.50.0 and plain Vision in v0.80.0 — one word,
    /// the word the person would use), an explicit
    /// per-call toggle that never starts itself — the
    /// first-launch wake-up's one look is the single
    /// exception, and it asks first.
    private var callDockRow: AnyView {
        if caretakerLocked {
            // Caretaker Talk basics (v0.100.30): Camera
            // on/off + Front/back flip in the dock;
            // Mute/End stay in the top capsule. The
            // vision toggle lives here, inside Talk —
            // not on the caretaker home surface.
            return AnyView(HStack(spacing: 8) {
                CallControlButton(
                    title: CaretakerLock.visionEnabled
                        ? "Camera on" : "Camera off — I can't see you",
                    systemImage: CaretakerLock.visionEnabled
                        ? "video.fill" : "video.slash.fill",
                    filled: call.watchOn,
                    fillColor: .accentColor
                ) {
                    let on = !CaretakerLock.visionEnabled
                    CaretakerLock.visionEnabled = on
                    call.setWatch(on: on)
                }
                CallControlButton(
                    title: call.watchMode == .back
                        ? "Back camera" : "Front camera",
                    systemImage: "arrow.triangle.2.circlepath.camera",
                    filled: false,
                    fillColor: .accentColor
                ) {
                    call.setWatchMode(
                        call.watchMode == .front ? .back : .front)
                }
                .disabled(call.watchMode == .both || !call.watchOn)
                .opacity(call.watchMode == .both || !call.watchOn ? 0.4 : 1)
            })
        }
        return AnyView(HStack(spacing: 8) {
            CallControlButton(
                title: "Analyze Photo",
                systemImage: "camera.fill",
                filled: false,
                fillColor: .accentColor
            ) { showPhotoSourceChoice = true }

            CallControlButton(
                title: call.watchOn ? "Watching" : "Vision",
                systemImage: "video.fill",
                filled: call.watchOn,
                fillColor: .accentColor
            ) { call.setWatch(on: !call.watchOn) }
        })
    }

    // MARK: - Caretaker bare Talk + check-in popup (v0.100.33)

    /// Plain caption overlay (accessibility): the
    /// caretaker's spoken words as text, no toggle,
    /// no transcript box in Locked Talk.
    @ViewBuilder
    private var caretakerCaptionOverlay: some View {
        let caption = !call.liveReplyText.isEmpty
            ? call.liveReplyText
            : (call.turns.last?.replyText ?? "")
        if !caption.isEmpty && checkInStep == nil
            && checkInFollowUpIndex >= checkInFollowUps.count {
            VStack {
                Spacer()
                Text(caption)
                    .font(.title3).fontWeight(.medium)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(Color.black.opacity(0.7))
                    .cornerRadius(16)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 120)
                    .accessibilityLabel("Caretaker says: \(caption)")
                    .allowsHitTesting(false)
            }
        }
    }

    /// Start daily check-in inside Talk (v0.100.38,
    /// Glenn): small but clear, any time, again if
    /// they want — Locked bare included. Hidden
    /// while a check-in or its end card is up.
    @ViewBuilder
    private var caretakerStartCheckInButton: some View {
        // v0.100.53 (Glenn pic): bottom-anchored above
        // the call controls — the top pill overlapped
        // the top bar and hid End. Mid-call controls
        // must never hide.
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    startCaretakerCheckIn()
                } label: {
                    Label("Start daily check-in",
                          systemImage: "list.bullet.clipboard")
                        .font(.system(size: 19, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .shadow(radius: 8)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 168)
    }

    private var caretakerFamilyLabel: String {
        let name = (UserDefaults.standard.string(
            forKey: CaretakerSettings.familyNameKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "family" : name
    }

    private func startCaretakerCheckIn() {
        checkInAnswers = [:]
        checkInFollowUps = []
        checkInFollowUpIndex = 0
        checkInNotes = []
        checkInWhyDraft = ""
        checkInNote = ""
        checkInStep = 0
        speakCheckInQuestion()
    }

    /// Read the question aloud (v0.100.38): persona
    /// voice, admin toggle default on; replay button
    /// calls this directly and always speaks.
    private func speakCheckInQuestion(replay: Bool = false) {
        guard replay || CaretakerSettings.readQuestionsAloud else { return }
        let line: String
        if let step = checkInStep,
           step < CaretakerSettings.questions.count {
            line = CaretakerSettings.questions[step].text
        } else if checkInFollowUpIndex < checkInFollowUps.count {
            switch checkInFollowUps[checkInFollowUpIndex] {
            case "why":
                line = "I'm sorry you're not feeling great. Would you like to say why?"
            case "family":
                line = "Would you like me to try contacting \(caretakerFamilyLabel)?"
            default:
                line = "A gentle reminder about your medicines, when you're ready."
            }
        } else { return }
        // Let the call settle on first open so the
        // greeting and question do not talk over
        // each other; replays speak right away.
        let delay: UInt64 = replay ? 0 : 1_200_000_000
        Task {
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            call.speakCaretakerLine(line)
        }
    }

    /// Intake questions over the avatar, one at a
    /// time (Glenn): big full-width answer buttons
    /// (min 64pt, huge type), or just say yes / no /
    /// not yet out loud. Card scrolls inside itself
    /// so landscape iPhone never pushes answers off
    /// screen. Skip or stop any time; answers save
    /// + post exactly like the home check-in, end
    /// card says posted vs saved-only. No diagnosis.
    @ViewBuilder
    private var caretakerCheckInOverlay: some View {
        GeometryReader { geo in
            VStack {
                Spacer()
                ScrollView {
                    VStack(spacing: 14) {
                        if let step = checkInStep,
                           step < CaretakerSettings.questions.count {
                            let question = CaretakerSettings.questions[step]
                            Text("Check-in \(step + 1) of \(CaretakerSettings.questions.count)")
                                .font(.headline).foregroundColor(.secondary)
                            Text(question.text)
                                .font(.system(size: 30, weight: .bold))
                                .multilineTextAlignment(.center)
                                .lineLimit(3).minimumScaleFactor(0.7)
                            Text("Tap an answer, or just say it out loud.")
                                .font(.subheadline).foregroundColor(.secondary)
                            ForEach(question.options, id: \.self) { option in
                                checkInBigButton(option) {
                                    answerCheckIn(option)
                                }
                            }
                            checkInReplayAndStop
                        } else if checkInFollowUpIndex < checkInFollowUps.count {
                            checkInFollowUpContent
                            checkInReplayAndStop
                        } else if !checkInNote.isEmpty {
                            Text(checkInNote)
                                .font(.system(size: 24, weight: .semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(5).minimumScaleFactor(0.7)
                            checkInBigButton("Done") { checkInNote = "" }
                        }
                    }
                    .padding(20)
                }
                .frame(maxWidth: 560,
                       maxHeight: max(240, geo.size.height * 0.72))
                .background(Color(.systemBackground).opacity(0.97))
                .cornerRadius(20)
                .shadow(radius: 12)
                .padding(.horizontal, 16)
                .padding(.bottom, geo.size.height < 500 ? 84 : 118)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func checkInBigButton(_ title: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 27, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 64)
        }
        .buttonStyle(.borderedProminent)
    }

    @ViewBuilder
    private var checkInReplayAndStop: some View {
        HStack(spacing: 20) {
            Button("Hear it again") {
                speakCheckInQuestion(replay: true)
            }
            if checkInStep != nil {
                Button("Skip this one") { advanceCheckIn() }
            }
            Button("Stop check-in") { stopCaretakerCheckIn() }
        }
        .font(.system(size: 19, weight: .semibold))
        .frame(minHeight: 48)
    }

    /// Follow-ups (v0.100.38): why / family contact
    /// offer / gentle meds reminder. Notes save +
    /// board-post with the check-in.
    @ViewBuilder
    private var checkInFollowUpContent: some View {
        let kind = checkInFollowUps[checkInFollowUpIndex]
        if kind == "why" {
            Text("I'm sorry you're not feeling great. Would you like to say why?")
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(4).minimumScaleFactor(0.7)
            Text("Say it out loud, or type it here.")
                .font(.subheadline).foregroundColor(.secondary)
            TextField("Type here, if you like", text: $checkInWhyDraft)
                .font(.system(size: 24))
                .padding(14)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(14)
            checkInBigButton("Save note") {
                let note = checkInWhyDraft
                    .trimmingCharacters(in: .whitespaces)
                if !note.isEmpty {
                    checkInNotes.append("Not feeling great because: \(note)")
                }
                advanceCheckInFollowUp()
            }
            Button("Skip") { advanceCheckInFollowUp() }
                .font(.system(size: 20, weight: .semibold))
                .frame(minHeight: 48)
        } else if kind == "family" {
            Text("Would you like me to try contacting \(caretakerFamilyLabel)?")
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(4).minimumScaleFactor(0.7)
            checkInBigButton("Call \(caretakerFamilyLabel)") {
                checkInNotes.append(
                    "Asked to call \(caretakerFamilyLabel) from check-in.")
                openCaretakerFamilyCall()
                advanceCheckInFollowUp()
            }
            checkInBigButton("Text \(caretakerFamilyLabel)") {
                checkInNotes.append(
                    "Asked to text \(caretakerFamilyLabel) from check-in.")
                openCaretakerFamilyText()
                advanceCheckInFollowUp()
            }
            Button("Not now") { advanceCheckInFollowUp() }
                .font(.system(size: 20, weight: .semibold))
                .frame(minHeight: 48)
        } else {
            Text("A gentle reminder about your medicines, when you're ready.")
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(4).minimumScaleFactor(0.7)
            checkInBigButton("OK, thank you") {
                checkInNotes.append(
                    "Medicines not taken yet; gentle reminder shown.")
                advanceCheckInFollowUp()
            }
        }
    }

    private func openCaretakerFamilyCall() {
        let ft = (UserDefaults.standard.string(
            forKey: CaretakerSettings.familyFaceTimeKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        let ph = (UserDefaults.standard.string(
            forKey: CaretakerSettings.familyPhoneKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        let target = !ft.isEmpty ? "facetime://\(ft)"
            : "tel:\(ph.filter { $0.isNumber || $0 == "+" })"
        if let url = URL(string: target) {
            UIApplication.shared.open(url) { _ in }
        }
    }

    private func openCaretakerFamilyText() {
        let ph = (UserDefaults.standard.string(
            forKey: CaretakerSettings.familyPhoneKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard !ph.isEmpty else { return }
        let body = "Hi, this is me on my Caretaker iPad. Could you say hi today?"
        let encoded = body.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) ?? body
        if let url = URL(string:
            "sms:\(ph.filter { $0.isNumber || $0 == "+" })&body=\(encoded)") {
            UIApplication.shared.open(url) { _ in }
        }
    }

    private func stopCaretakerCheckIn() {
        checkInStep = nil
        checkInFollowUps = []
        checkInFollowUpIndex = 0
    }

    private func answerCheckIn(_ option: String) {
        guard let step = checkInStep,
              step < CaretakerSettings.questions.count else { return }
        checkInAnswers[CaretakerSettings.questions[step].id] = option
        advanceCheckIn()
    }

    private func advanceCheckIn() {
        guard let step = checkInStep else { return }
        if step + 1 < CaretakerSettings.questions.count {
            checkInStep = step + 1
            speakCheckInQuestion()
        } else {
            checkInStep = nil
            checkInFollowUps = CaretakerFollowUps.kinds(
                answers: checkInAnswers)
            checkInFollowUpIndex = 0
            if checkInFollowUps.isEmpty {
                finishCaretakerCheckIn()
            } else {
                speakCheckInQuestion()
            }
        }
    }

    private func advanceCheckInFollowUp() {
        checkInWhyDraft = ""
        checkInFollowUpIndex += 1
        if checkInFollowUpIndex >= checkInFollowUps.count {
            finishCaretakerCheckIn()
        } else {
            speakCheckInQuestion()
        }
    }

    /// Save locally, family-cloud post when signed in
    /// with Google, board-post when a row is set up;
    /// end card carries the combined plain status —
    /// saved here, cloud posted or saved-only, board
    /// row posted or not. Never faked, never blocking.
    private func finishCaretakerCheckIn() {
        let answers = checkInAnswers
        let notes = checkInNotes
        let contact = answers["contact"] == "Yes please"
        checkInFollowUps = []
        checkInFollowUpIndex = 0
        Task {
            checkInNote = await CaretakerStore.record(
                answers: answers, contact: contact,
                label: "Check-in", notes: notes)
        }
    }

    /// Voice answers: a finished spoken turn whose
    /// words clearly match an option answers the
    /// popup too — anything unclear changes nothing.
    private func withCheckInVoice(_ c: AnyView) -> AnyView {
        AnyView(c.onChange(of: call.turns.count) { _, _ in
            if let gStep = guidedStep,
               gStep < guidedQuestions.count,
               let spoken = call.turns.last?.transcript?.lowercased() {
                let options = guidedQuestions[gStep].options
                let match = options.first {
                    spoken.contains($0.lowercased())
                } ?? (spoken.contains("yes")
                        ? options.first { $0.hasPrefix("Yes") } : nil)
                    ?? (spoken.contains("not yet")
                        ? options.first { $0 == "Not yet" } : nil)
                    ?? ((spoken.contains("no") || spoken.contains("nope"))
                        ? options.first { $0.hasPrefix("No") } : nil)
                if let match { answerGuided(match); return }
            }
            // Why follow-up: a finished spoken turn is
            // the note, saved as said (v0.100.38).
            if checkInStep == nil,
               checkInFollowUpIndex < checkInFollowUps.count,
               checkInFollowUps[checkInFollowUpIndex] == "why",
               let spoken = call.turns.last?.transcript?
                   .trimmingCharacters(in: .whitespacesAndNewlines),
               !spoken.isEmpty {
                checkInNotes.append("Not feeling great because: \(spoken)")
                advanceCheckInFollowUp()
                return
            }
            guard let step = checkInStep,
                  step < CaretakerSettings.questions.count,
                  let spoken = call.turns.last?.transcript?
                    .lowercased() else { return }
            let options = CaretakerSettings.questions[step].options
            let match = options.first {
                spoken.contains($0.lowercased())
            } ?? (spoken.contains("yes")
                    ? options.first { $0.hasPrefix("Yes") } : nil)
                ?? (spoken.contains("not yet")
                    ? options.first { $0 == "Not yet" } : nil)
                ?? ((spoken.contains("no") || spoken.contains("nope"))
                    ? options.first { $0.hasPrefix("No") } : nil)
            if let match { answerCheckIn(match) }
        })
    }



    // MARK: - Locked-persona in-call pills (v0.100.54)

    /// Home buttons follow into Talk (Glenn): pills
    /// bottom-anchored above the controls, never
    /// hiding End. Admin toggles respected; safety
    /// pills (staff / unsafe) always show.
    private func inCallPill(_ title: String, symbol: String,
                            urgent: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
        }
        .buttonStyle(.borderedProminent)
        .tint(urgent ? Color.red : Color.accentColor)
        .shadow(radius: 8)
    }

    @ViewBuilder
    private var trainerInCallPills: some View {
        VStack {
            Spacer()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if TrainerSettings.buttonEnabled("intake") {
                        inCallPill("Intake", symbol: "list.bullet.clipboard") {
                            startGuidedFlow("trainerIntake")
                        }
                    }
                    if TrainerSettings.buttonEnabled("checkin") {
                        inCallPill("Check-in", symbol: "checkmark.circle") {
                            startGuidedFlow("trainerCheckIn")
                        }
                    }
                    if TrainerSettings.buttonEnabled("workout") {
                        inCallPill("Workout", symbol: "figure.run") {
                            startInCallWorkout()
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 168)
    }

    @ViewBuilder
    private var recoveryInCallPills: some View {
        VStack {
            Spacer()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if RecoverySettings.buttonEnabled("checkin") {
                        inCallPill("Check in", symbol: "list.bullet.clipboard") {
                            startGuidedFlow("recoveryCheckIn")
                        }
                    }
                    // Safety pills: never toggleable off.
                    inCallPill("I need staff", symbol: "phone.fill") {
                        openRecoveryStaff()
                    }
                    inCallPill("I feel unsafe",
                               symbol: "exclamationmark.triangle.fill",
                               urgent: true) {
                        showUnsafeOverlay = true
                        recordRecoveryConcern(
                            "Patient tapped I feel unsafe during Talk.")
                        call.speakCaretakerLine(
                            "Please get staff right now. Tap Call nurse, or press your call button, or call out for staff. If no staff can come, call 911.")
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 168)
    }

    private var guidedQuestions:
        [(id: String, text: String, options: [String])] {
        switch guidedKind {
        case "trainerIntake": return TrainerSettings.intakeQuestions
        case "trainerCheckIn": return TrainerSettings.visibleQuestions
        default: return RecoverySettings.questions
        }
    }
    private var guidedTitle: String {
        switch guidedKind {
        case "trainerIntake": return "Trainer intake"
        case "trainerCheckIn": return "Daily check-in"
        default: return "Check-in"
        }
    }

    private func startGuidedFlow(_ kind: String) {
        guidedKind = kind
        guidedAnswers = [:]
        guidedNote = ""
        guidedStep = 0
        speakGuidedQuestion()
    }

    private func speakGuidedQuestion(replay: Bool = false) {
        guard let step = guidedStep,
              step < guidedQuestions.count else { return }
        let line = guidedQuestions[step].text
        let delay: UInt64 = replay ? 0 : 600_000_000
        Task {
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            call.speakCaretakerLine(line)
        }
    }

    @ViewBuilder
    private var guidedFlowOverlay: some View {
        GeometryReader { geo in
            VStack {
                Spacer()
                ScrollView {
                    VStack(spacing: 14) {
                        if let step = guidedStep,
                           step < guidedQuestions.count {
                            let question = guidedQuestions[step]
                            Text("\(guidedTitle) \(step + 1) of \(guidedQuestions.count)")
                                .font(.headline).foregroundColor(.secondary)
                            Text(question.text)
                                .font(.system(size: 30, weight: .bold))
                                .multilineTextAlignment(.center)
                                .lineLimit(4).minimumScaleFactor(0.7)
                            Text("Tap an answer, or just say it out loud — I'll walk you through it.")
                                .font(.subheadline).foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            ForEach(question.options, id: \.self) { option in
                                checkInBigButton(option) {
                                    answerGuided(option)
                                }
                            }
                            HStack(spacing: 20) {
                                Button("Hear it again") {
                                    speakGuidedQuestion(replay: true)
                                }
                                Button("Stop") {
                                    guidedStep = nil
                                    guidedNote = ""
                                }
                            }
                            .font(.system(size: 19, weight: .semibold))
                            .frame(minHeight: 48)
                        } else if !guidedNote.isEmpty {
                            Text(guidedNote)
                                .font(.system(size: 24, weight: .semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(8).minimumScaleFactor(0.7)
                            checkInBigButton("Done") { guidedNote = "" }
                        }
                    }
                    .padding(20)
                }
                .frame(maxWidth: 560,
                       maxHeight: max(240, geo.size.height * 0.72))
                .background(Color(.systemBackground).opacity(0.97))
                .cornerRadius(20).shadow(radius: 12)
                .padding(.horizontal, 16)
                .padding(.bottom, geo.size.height < 500 ? 84 : 118)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func answerGuided(_ option: String) {
        guard let step = guidedStep,
              step < guidedQuestions.count else { return }
        guidedAnswers[guidedQuestions[step].id] = option
        if step + 1 < guidedQuestions.count {
            guidedStep = step + 1
            speakGuidedQuestion()
        } else {
            guidedStep = nil
            finishGuidedFlow()
        }
    }

    private func finishGuidedFlow() {
        let saved = guidedAnswers
        if guidedKind == "trainerIntake" {
            let defaults = UserDefaults.standard
            for (id, value) in saved {
                defaults.set(value,
                             forKey: TrainerSettings.intakeFieldKey(id))
            }
            defaults.set(true, forKey: TrainerSettings.intakeDoneKey)
            TrainerSettings.applyIntakeStyle(saved["coachingStyle"])
            TrainerSettings.seedPlan(from: saved)
            let parts = TrainerSettings.intakeQuestions.compactMap {
                q -> String? in
                guard let a = saved[q.id] else { return nil }
                return "\(q.text) \(a)."
            }
            var summary = "Trainer intake (in Talk): "
                + parts.joined(separator: " ")
            if saved["redFlags"] == "Yes" {
                summary += " RED FLAG reported — rest seeded, see doctor before training, no diagnosis."
            }
            Task {
                guidedNote = await TrainerStore.record(
                    key: TrainerSettings.intakeKey,
                    summary: summary, label: "Intake")
                if saved["redFlags"] == "Yes" {
                    guidedNote += " Please see your doctor before training — I won't push workouts until a clinician clears you."
                }
            }
        } else if guidedKind == "trainerCheckIn" {
            var answers = saved
            if TrainerSettings.gusWorkoutToday {
                answers["workedOut"] = "Yes, done (with GUS)"
            }
            let parts = TrainerSettings.questions.compactMap {
                q -> String? in
                guard let a = answers[q.id] else { return nil }
                return "\(q.text) \(a)."
            }
            var summary = "Trainer check-in (in Talk): "
                + parts.joined(separator: " ")
            summary += " Coaching style: \(TrainerSettings.coachingStyleLabel)."
            if answers["pain"] == "Yes, it hurts" {
                summary += " Pain reported — rest and seek medical guidance."
            }
            Task {
                guidedNote = await TrainerStore.record(
                    key: TrainerSettings.checkInsKey,
                    summary: summary, label: "Check-in")
            }
        } else {
            let parts = RecoverySettings.questions.compactMap {
                q -> String? in
                guard let a = saved[q.id] else { return nil }
                return "\(q.text) \(a)."
            }
            var summary = "Recovery check-in (in Talk): "
                + parts.joined(separator: " ")
            let urgent = RecoverySettings.needsStaffNow(saved)
            if urgent {
                summary += " CONCERN — staff now. AI gave get-staff-now / 911 words, no medical advice."
            } else if RecoverySettings.isConcern(saved) {
                summary += " CONCERN flag for staff review."
            }
            Task {
                guidedNote = await RecoveryStore.record(
                    key: RecoverySettings.checkInsKey,
                    summary: summary, label: "Check-in")
                if urgent {
                    showUnsafeOverlay = true
                    guidedNote = ""
                }
            }
        }
    }

    private func startInCallWorkout() {
        let planned = TrainerSettings.exercises(
            forPlan: TrainerSettings.todayPlan)
        let exercises = planned.isEmpty
            ? TrainerSettings.exercises(forPlan: "Total body")
            : planned
        activeWorkoutTitle = planned.isEmpty
            ? "Ad-hoc total body" : TrainerSettings.todayPlan
        activeWorkoutIDs = exercises.map { $0.id }
        workoutStep = 0
        workoutNote = ""
        workoutResting = false
        workoutRepCount = 0
    }

    private func openRecoveryStaff() {
        let ft = (UserDefaults.standard.string(
            forKey: RecoverySettings.staffFaceTimeKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        let ph = (UserDefaults.standard.string(
            forKey: RecoverySettings.staffPhoneKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        if !ft.isEmpty, let url = URL(string: "facetime://\(ft)") {
            UIApplication.shared.open(url) { _ in }
        } else if !ph.isEmpty,
                  let url = URL(string:
                    "tel:\(ph.filter { $0.isNumber || $0 == "+" })") {
            UIApplication.shared.open(url) { _ in }
        } else {
            showUnsafeOverlay = true
            call.speakCaretakerLine(
                "No staff phone is set up here. Please press your call button or call out for staff now. If you feel very unwell or unsafe and no staff can come, call 911.")
        }
    }

    private func recordRecoveryConcern(_ note: String) {
        Task {
            _ = await RecoveryStore.record(
                key: RecoverySettings.concernsKey,
                summary: "Recovery CONCERN — staff now: \(note) AI showed get-staff-now / 911 words, no medical advice.",
                label: "Concern note")
        }
    }

    @ViewBuilder
    private var recoveryUnsafeOverlay: some View {
        GeometryReader { geo in
            VStack {
                Spacer()
                ScrollView {
                    VStack(spacing: 14) {
                        Text(RecoverySettings.emergencyWords)
                            .font(.system(size: 24, weight: .semibold))
                            .multilineTextAlignment(.center)
                        checkInBigButton("Call nurse now") {
                            openRecoveryStaff()
                        }
                        checkInBigButton("Call 911") {
                            if let url = URL(string: "tel:911") {
                                UIApplication.shared.open(url) { _ in }
                            }
                        }
                        Text("While staff come: sit down if you can, breathe slowly, and stay where staff can find you. You did the right thing telling someone.")
                            .font(.system(size: 19))
                            .multilineTextAlignment(.center)
                        Button("Back to Talk") {
                            showUnsafeOverlay = false
                        }
                        .font(.system(size: 20, weight: .semibold))
                        .frame(minHeight: 48)
                    }
                    .padding(20)
                }
                .frame(maxWidth: 560,
                       maxHeight: max(240, geo.size.height * 0.72))
                .background(Color(.systemBackground).opacity(0.97))
                .cornerRadius(20).shadow(radius: 12)
                .padding(.horizontal, 16)
                .padding(.bottom, geo.size.height < 500 ? 84 : 118)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - Trainer workout card (v0.100.53)

    /// Guided session over the full avatar: demo,
    /// reps, form cue, motivating coaching, rest,
    /// snapshot form check, honest log at the end.
    @ViewBuilder
    private var trainerWorkoutOverlay: some View {
        let exercises = activeWorkoutIDs.compactMap {
            TrainerExercise.byID($0)
        }
        GeometryReader { geo in
            VStack {
                Spacer()
                ScrollView {
                    VStack(spacing: 12) {
                        if workoutStep < exercises.count {
                            let exercise = exercises[workoutStep]
                            Text("\(activeWorkoutTitle) — \(workoutStep + 1) of \(exercises.count)")
                                .font(.headline).foregroundColor(.secondary)
                            Text(exercise.name)
                                .font(.system(size: 32, weight: .bold))
                                .multilineTextAlignment(.center)
                            Text("\(exercise.reps). \(exercise.formCue)")
                                .font(.system(size: 19))
                                .multilineTextAlignment(.center)
                            Text(TrainerSettings.encouragementLine(
                                workoutEncouragement))
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(.accentColor)
                                .multilineTextAlignment(.center)
                            if !TrainerSettings.coachingStyleLocked {
                                HStack(spacing: 10) {
                                    Button("Pat on the back") {
                                        trainerCoachingStyle = "pat"
                                    }
                                    Button("Kick in the butt") {
                                        trainerCoachingStyle = "kick"
                                    }
                                }
                                .font(.system(size: 16, weight: .bold))
                                .frame(minHeight: 44)
                                Text("Coaching style: \(TrainerSettings.coachingStyleLabel)")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            if workoutResting {
                                Text("Rest — breathe, shake it out. Tap Next when you're ready.")
                                    .font(.system(size: 20, weight: .semibold))
                                    .multilineTextAlignment(.center)
                            }
                            checkInBigButton("Watch me demo \(exercise.name)") {
                                call.playAvatarAction(exercise.id)
                                speakEncouragement()
                            }
                            checkInBigButton("Do it with me — count a rep (\(workoutRepCount))") {
                                workoutRepCount += 1
                                call.playAvatarAction(exercise.id)
                                if workoutRepCount % 5 == 0 {
                                    call.speakCaretakerLine(
                                        TrainerSettings.repCheer(workoutRepCount))
                                }
                            }
                            Text("The avatar does the exercise with you — tap each rep and we count together.")
                                .font(.caption).foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            HStack(spacing: 12) {
                                Button("Form check (snapshot)") {
                                    formCheck(exercise)
                                }
                                Button(workoutResting ? "Next exercise" : "Done — rest") {
                                    if workoutResting {
                                        workoutResting = false
                                        advanceWorkout(exercises)
                                    } else {
                                        workoutResting = true
                                        call.speakCaretakerLine(
                                            TrainerSettings.restLine)
                                    }
                                }
                                Button("Finish workout") {
                                    finishWorkout(exercises)
                                }
                            }
                            .font(.system(size: 18, weight: .semibold))
                            .frame(minHeight: 48)
                            Text("Form check is a camera snapshot check, not real-time video. Pain, chest pain, dizziness or trouble breathing: stop and seek help — 911 for anything urgent.")
                                .font(.caption).foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        } else {
                            Text(workoutNote.isEmpty
                                ? "Workout complete. Great work today."
                                : workoutNote)
                                .font(.system(size: 22, weight: .semibold))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(18)
                }
                .frame(maxWidth: 560,
                       maxHeight: max(240, geo.size.height * 0.52))
                .background(Color(.systemBackground).opacity(0.97))
                .cornerRadius(20).shadow(radius: 12)
                .padding(.horizontal, 16)
                .padding(.bottom, geo.size.height < 500 ? 84 : 118)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear {
            if workoutStep == 0 && workoutNote.isEmpty {
                call.speakCaretakerLine(
                    TrainerSettings.workoutStartLine(activeWorkoutTitle))
                if let first = exercises.first {
                    call.playAvatarAction(first.id)
                }
            }
        }
    }

    private func speakEncouragement() {
        workoutEncouragement += 1
        call.speakCaretakerLine(
            TrainerSettings.encouragementLine(workoutEncouragement))
    }

    private func advanceWorkout(_ exercises: [TrainerExercise]) {
        workoutRepCount = 0
        workoutStep += 1
        if workoutStep < exercises.count {
            let next = exercises[workoutStep]
            call.playAvatarAction(next.id)
            call.speakCaretakerLine(
                "Next up: \(next.name), \(next.reps). \(TrainerSettings.encouragementLine(workoutStep))")
        } else {
            finishWorkout(exercises)
        }
    }

    private func finishWorkout(_ exercises: [TrainerExercise]) {
        let done = exercises.prefix(max(workoutStep, 0) + 1)
            .map { $0.name }.joined(separator: ", ")
        workoutStep = exercises.count
        call.speakCaretakerLine(TrainerSettings.workoutFinishLine)
        Task {
            workoutNote = await TrainerStore.record(
                key: TrainerSettings.workoutLogsKey,
                summary: "Trainer workout done: \(activeWorkoutTitle) (\(done)).",
                label: "Workout")
        }
    }

    /// Snapshot form check through Watching vision:
    /// consent toggle first, honest not-real-time
    /// words, coaching feedback only.
    private func formCheck(_ exercise: TrainerExercise) {
        guard UserDefaults.standard.bool(
            forKey: TrainerSettings.formCheckKey) else {
            workoutNote = ""
            call.speakCaretakerLine(
                "Form check is off. Turn on Allow camera form check in Settings, Locked personas, and I'll take a snapshot look at your technique.")
            return
        }
        call.setWatch(on: true)
        call.speakCaretakerLine(
            "Snapshot form check on — not real-time video. Do a few \(exercise.name) reps and I'll comment on your technique from snapshots. \(exercise.formCue)")
    }

    private var startCallButton: some View {
        Button {
            call.startCall()
        } label: {
            Label("Call GUS", systemImage: "phone.fill")
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minWidth: 160)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    // MARK: - First launch (v0.80.0)

    /// The wake-up card: one card, bottom of the screen,
    /// whose contents are the current step and nothing
    /// else. The pre-prompt step is the only one with
    /// buttons — two, opposite answers to one question —
    /// and there is no step with a picker, a list, or a
    /// settings door: the first launch's whole discipline
    /// is that nothing here is a choice about machinery.
    @ViewBuilder
    private var firstLaunchOverlay: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                switch firstLaunchStep {
                case .wakeUp:
                    Text("Waking up…")
                        .font(.headline)
                case .cameraPrePrompt:
                    Text(FirstLaunch.cameraPrePrompt)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        acceptFirstLaunchCamera()
                    } label: {
                        Text("Let Gus see you")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    Button("Not now") { declineFirstLaunchCamera() }
                        .font(.callout)
                case .permissions, .visionLook, .greeting:
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(firstLaunchWaitingForBrain
                             ? "Getting my brain ready — one download, then I wake up."
                             : "Opening my eyes…")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .callScreen:
                    EmptyView()
                }
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(20)
        }
    }

    /// Step one is a beat, not a task: the stage is up
    /// (forced on for this flow — see vrmStageActive),
    /// Seed-san is on it, and the wake-up reads as waking
    /// up. Then the pre-prompt — the explanation BEFORE
    /// the system's ask, never after.
    private func runFirstLaunchWakeUp() {
        firstLaunchStep = .wakeUp
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard firstLaunchStep == .wakeUp else { return }
            firstLaunchStep = .cameraPrePrompt
        }
    }

    /// "Let Gus see you": the system's camera ask, in
    /// context, over the waking face. Granted, the camera
    /// pre-warms while the call connects (CallSession
    /// .prewarmFirstLaunchCamera) so the look's first
    /// frame isn't a cold start. Denied is not a stop:
    /// the flag remembers, the call starts anyway, and
    /// the session notes Vision stayed off once the call
    /// is live to hold the note.
    private func acceptFirstLaunchCamera() {
        firstLaunchStep = .permissions
        Task {
            let granted: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                granted = true
            case .notDetermined:
                granted = await AVCaptureDevice.requestAccess(for: .video)
            case .denied, .restricted:
                granted = false
            @unknown default:
                granted = false
            }
            if granted {
                call.prewarmFirstLaunchCamera()
            } else {
                firstLaunchVisionDenied = true
            }
            beginFirstLaunchCall()
        }
    }

    /// "Not now": the same call, the same hello — by
    /// voice alone. Vision is offered later by the call
    /// screen's own Vision button, in the ordinary way.
    private func declineFirstLaunchCamera() {
        firstLaunchVisionDenied = true
        beginFirstLaunchCall()
    }

    /// The first call starts — unless no brain is on the
    /// phone yet, which on a true first launch means the
    /// bootstrap's silent download is still landing. Then
    /// the call WAITS for it (the overlay says so, in
    /// plain words) instead of connecting into the
    /// "brain isn't downloaded" failure: the download is
    /// the one wait this moment is allowed, and it is
    /// bounded — a failed download stops the wait and the
    /// call starts into the ordinary in-words failure,
    /// with Settings named as the way out, rather than
    /// spinning forever.
    private func beginFirstLaunchCall() {
        firstLaunchStep = .visionLook
        if ActiveBrain.anyPresent {
            call.startCall()
            return
        }
        firstLaunchWaitingForBrain = true
        Task {
            for _ in 0..<900 {
                if ActiveBrain.anyPresent { break }
                if case .failed(_) = library.state(of: GUSModelManifest.brainVision) { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            firstLaunchWaitingForBrain = false
            call.startCall()
        }
    }

    // MARK: - Face + Watch (v0.37.0)

    /// The persona face as its picker button (v0.30.0's
    /// door, factored out in v0.37.0): one face, two sizes —
    /// the screen's dominant visual normally, a participant
    /// tile while watching.
    /// Whether the face on screen right now is the VRM
    /// stage: the switch on — any persona's face (v0.78.0;
    /// through 0.77.x the stage stood in for Gus only).
    /// v0.80.0: the first-launch wake-up forces the stage
    /// on for its one call, whatever the saved switch says
    /// — the waking face IS the 3D avatar — and the saved
    /// switch rules again from the next launch on.
    private var vrmStageActive: Bool { vrmAvatar || firstLaunch }

    /// The stage model for the face on screen (v0.78.0):
    /// ONE shared pair for the whole shelf — Seed-san for
    /// the male personas, the pixiv sample for the female.
    /// The gender rides the persona's voice (am_/bm_ are
    /// the male Kokoro voices, af_/bf_ the female); a face
    /// no starter claims (the stock state, a custom
    /// persona) follows the stock pick instead.
    private var vrmModelFile: String {
        // v0.86.0: from the persona itself (its
        // assigned voice), never by matching face
        // image names across the shelf — Santa is
        // Seed-san at every size.
        let stock = LocalBrain.activeStarter?.avatarModelFile
            ?? (stockAvatarPick == "girl" ? "model.vrm" : "seed.vrm")
        // v0.94.2: the persona's own library avatar
        // wins, then the library default; the legacy
        // imported model still stands when the library
        // has no pick; stock pair last. Revision-
        // stamped so no cache serves a stale model.
        if let avatarID = AvatarLibraryStore.shared
            .avatarID(forPersona:
                        LocalBrain.activeStarter?.id) {
            return AvatarLibraryStore.stageFileName(
                for: avatarID,
                revision: AvatarLibraryStore.shared.revision)
        }
        return CustomAvatarStore.stageModelFile(
            customActive: customAvatar.isActive
                && (LocalBrain.activeStarter == nil
                    || LocalBrain.activeStarter?.id == "gus"),
            revision: customAvatar.revision,
            stockModelFile: stock)
    }

    private func personaFaceButton(side: CGFloat, fullBleed: Bool = false) -> some View {
        Group {
            if vrmStageActive {
                // The VRM stage (v0.76.0; framing v0.77.0):
                // with the stage up, a tap belongs to the
                // stage — headshot ⇄ full body — and the
                // persona picker moves to a long press.
                // Same speech inputs as the photo face,
                // plus the framing and the operator's
                // action asks.
                VRMFaceView(level: call.voiceLevel,
                            speaking: call.gusSpeaking,
                            listening: inCall && call.corePhase == "listening",
                            visemes: call.utteranceVisemes,
                            utteranceStart: call.utteranceStartedAt,
                            framing: avatarFraming,
                            actionName: call.avatarActionName,
                            actionSeq: call.avatarActionSeq,
                            modelFile: vrmModelFile,
                            side: side, fullBleed: fullBleed,
                            onEyePositions: { lx, ly, rx, ry in
                                noteEyePositions(lx, ly, rx, ry)
                            })
                    // The gestures ride their own clear
                    // layer ABOVE the stage (v0.77.2): on
                    // the face itself they never fired in
                    // the field (0.77.0, then 0.77.1 with
                    // the web view's interaction off) —
                    // the web-view stack starves gestures
                    // attached around it, so the tap gets
                    // a surface nothing can swallow.
                    .overlay {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { cycleStage() }
                            .onTapGesture(count: 2) { if !caretakerBare { avatarOnly = true; avatarOnlyControls = false } }
                            .onLongPressGesture { if !caretakerLocked { showPersonaPicker = true } }
                            // v0.100.15: in avatar full screen
                            // this clear layer must not eat
                            // the tap that reopens the
                            // controls — the stage's own tap
                            // owns it there, so the menu
                            // always comes back on one tap.
                            .allowsHitTesting(!avatarOnly)
                    }
            } else {
                // v0.81.0: the portrait face takes the
                // stage's gestures too — tap cycles the
                // size, long-press is the persona door —
                // on the same clear layer the VRM stage
                // uses, so both faces behave one way.
                AvatarFaceView(level: call.voiceLevel,
                               speaking: call.gusSpeaking,
                               listening: inCall && call.corePhase == "listening",
                               visemes: call.utteranceVisemes,
                               utteranceStart: call.utteranceStartedAt,
                               side: side)
                    .overlay {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { cycleStage() }
                            .onTapGesture(count: 2) { if !caretakerBare { avatarOnly = true; avatarOnlyControls = false } }
                            .onLongPressGesture { if !caretakerLocked { showPersonaPicker = true } }
                            // v0.100.15: in avatar full screen
                            // this clear layer must not eat
                            // the tap that reopens the
                            // controls — the stage's own tap
                            // owns it there, so the menu
                            // always comes back on one tap.
                            .allowsHitTesting(!avatarOnly)
                    }
            }
        }
        .accessibilityLabel("Choose persona")
    }

    /// The on-air indicator: while Watch is on, this pill is
    /// on screen — a red dot, the word, and the promise.
    /// There is no state in which the camera runs without it.
    /// v0.74.0: the words are ONE wrapping text — as two
    /// side-by-side texts in the narrow vision column the
    /// promise truncated mid-sentence in the field ("frames
    /// aren't…"), which is the one sentence that must never
    /// be cut.
    private var onAirPill: some View {
        HStack(alignment: .top, spacing: 6) {
            Circle()
                .fill(Color.red)
                .frame(width: 8, height: 8)
                .padding(.top, 3)
            // White words always: this pill only ever
            // floats over the camera picture (v0.84.0 —
            // in light appearance the primary color read
            // black-on-black over the dark capsule).
            (Text("Watching").fontWeight(.semibold).foregroundColor(.white)
             + Text(" — frames aren't saved").foregroundColor(.white.opacity(0.75)))
                .font(.caption)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The camera's own controls (v0.37.0, Grok-shaped;
    /// floating circles since v0.83.0): Flip, Both,
    /// Torch as small translucent circles overlaid on
    /// the picture itself — the PiP's bottom-left, and
    /// the full stage's when the avatar is hidden.
    /// Through v0.82.0 this row sat inside the expanded
    /// control bar, where the bar's own height pushed
    /// it below the fold (Glenn's v0.82.0 field shot:
    /// bar open, no flip in reach). On the picture it
    /// is reachable in every layout, bar open or shut.
    /// Flip swaps front/back (meaningless in Both, so
    /// disabled there), Both runs both cameras at once
    /// (offered only where the phone can), and Torch
    /// lights the back camera's world (disabled
    /// whenever the back camera isn't live or has no
    /// torch). The call-state controls do NOT move
    /// down here — Mute and End stay at the top.
    private var watchControlsRow: some View {
        HStack(spacing: 8) {
            watchMiniButton(
                title: "Flip",
                systemImage: "arrow.triangle.2.circlepath.camera",
                filled: false
            ) {
                call.setWatchMode(call.watchMode == .front ? .back : .front)
            }
            .disabled(call.watchMode == .both)
            .opacity(call.watchMode == .both ? 0.4 : 1)

            if call.watchBothSupported {
                watchMiniButton(
                    title: "Both",
                    systemImage: "rectangle.split.2x1",
                    filled: call.watchMode == .both
                ) {
                    call.setWatchMode(call.watchMode == .both ? .back : .both)
                }
            }

            // v0.100.15: the glasses button is ALWAYS in
            // this row — through v0.100.14 a hidden
            // avatar removed it, so glasses invoked then
            // avatar hidden left no glasses door at all.
            // Tapping it toggles glasses and reopens the
            // menu carrying Show avatar (and turning
            // glasses on unhides the avatar first).
            watchMiniButton(
                title: "Eye reflection",
                systemImage: "eye",
                filled: eyeReflectionOn
            ) {
                toggleEyeReflection()
            }

            watchMiniButton(
                title: "Torch",
                systemImage: "flashlight.on.fill",
                filled: call.watchTorchOn
            ) {
                call.setWatchTorch(!call.watchTorchOn)
            }
            .disabled(!call.watchTorchUsable)
            .opacity(call.watchTorchUsable ? 1 : 0.4)
        }
    }

    /// Live Vision's quality pick (v0.66.0): how
    /// carefully the phone's own eyes look while
    /// watching — Quick trades detail for speed,
    /// Detailed the other way. The segmented control
    /// writes the one persisted preference
    /// (WatchQuality.current) that Settings mirrors,
    /// and the look loop reads it fresh, so a change
    /// lands on the next look, mid-call. On-device
    /// only: Core-mode Watch looks on the core, and
    /// its looks have no tiers to pick.
    private var watchQualityRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Look quality", selection: Binding(
                get: { WatchQuality.current },
                set: { WatchQuality.current = $0 }
            )) {
                ForEach(WatchQuality.allCases) { quality in
                    Text(quality.displayName).tag(quality)
                }
            }
            .pickerStyle(.segmented)
            Text(call.callMode == .onDevice
                ? "How carefully GUS looks: Quick faster, Detailed more detail."
                : "Look quality for on-device looks: Quick faster, Detailed more detail.")
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    /// One floating camera circle (v0.83.0): icon-only
    /// over the picture, Grok's shape — the title
    /// rides the accessibility label, and a filled
    /// accent circle means the thing is ON, the call
    /// screen's standing language.
    private func watchMiniButton(
        title: String,
        systemImage: String,
        filled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(filled ? .white : .white.opacity(0.9))
                .frame(width: 38, height: 38)
                .background(Circle().fill(filled
                    ? Color.accentColor.opacity(0.85)
                    : Color.black.opacity(0.5)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: - Screen viewing (v0.45.0)

    /// The sharing indicator: while the operator's screen
    /// is being shared, this pill is on screen beside the
    /// tile — the app's own word, next to the system's red
    /// indicator that iOS keeps up the whole time. There
    /// is no state in which the screen is shared without
    /// both.
    private var screenSharingPill: some View {
        HStack(alignment: .top, spacing: 6) {
            Circle()
                .fill(Color.red)
                .frame(width: 8, height: 8)
                .padding(.top, 3)
            (Text("Sharing your screen").fontWeight(.semibold)
             + Text(" — frames aren't saved").foregroundColor(.secondary))
                .font(.caption)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The "Your screen" tile: the rolling preview frame
    /// the broadcast extension posts into the app group —
    /// the operator sees exactly what the call sees. Until
    /// the first frame lands it says so, in words.
    private var screenTile: some View {
        ZStack {
            Color.black
            if let preview = call.screenPreview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("Your screen — waiting for the first frame…")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(8)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 118)
        .cornerRadius(10)
        .clipped()
        .accessibilityLabel("Your shared screen")
    }

    /// See-board pill (v0.100.16): minimize the call
    /// onto the Endeavor board. Refreshes the board
    /// snapshot into the call context on the way, so
    /// GUS can talk about what the operator is looking
    /// at. The mini bar (RootView) carries mute/end/
    /// expand over the board; nothing about the call
    /// pauses.
    private var seeBoardPill: some View {
        Button {
            boardContext.refresh()
            NotificationCenter.default.post(
                name: .gusShowBoardTab, object: nil)
            dismiss()
        } label: {
            Label("See board — call keeps going",
                  systemImage: "list.bullet.rectangle")
                .font(.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(
                    Color.secondary.opacity(0.12)))
                .foregroundColor(.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("See the Endeavor board — the call keeps going in a mini bar over it")
    }

    /// Board context + phone controls rows for the
    /// expanded control bar (v0.100.16): refresh the
    /// snapshot GUS talks from, and the guided phone-
    /// controls setup (open apps, Shortcuts, what a
    /// sideload can and cannot do).
    @ViewBuilder
    private var boardAndPhoneRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("Endeavor board", systemImage: "list.bullet.rectangle")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Button {
                    boardContext.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.caption)
                }
            }
            Text(boardContext.note)
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showPhoneControls = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.secondary.opacity(0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: "iphone.gen3")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Phone controls")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                        Text("Open apps and run Shortcuts from GUS — setup, limits, and Shield lockdown in plain words.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// The Share screen row (v0.45.0), under the control
    /// row. What it holds depends on the call:
    ///  - Core, not sharing: the SYSTEM broadcast picker.
    ///    Tapping it opens iOS's own broadcast UI, and the
    ///    operator starts the broadcast THERE — per-session
    ///    consent is Apple's rule, so this app never starts
    ///    a broadcast itself, and the row says so before
    ///    the tap, not after.
    ///  - Core, sharing: the state and the way out (the
    ///    system's indicator / Control Center — the app
    ///    cannot stop a broadcast either).
    ///  - On-device: a plain button that explains itself
    ///    (CallSession.screenShareRefused) — no picker is
    ///    ever presented, because there is nothing that
    ///    could see the screen.
    /// The explainer under the row is always there, in
    /// plain words, BEFORE any sharing starts: what GUS
    /// will see, the red indicator, and how sharing ends.
    @ViewBuilder
    private var screenShareSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if call.callMode == .onDevice {
                Button { call.screenShareRefused() } label: {
                    screenShareRow
                }
                .buttonStyle(.plain)
            } else {
                screenShareRow
            }
            Text("GUS sees your screen only while sharing is on, and iOS shows a red indicator the whole time.")
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var screenShareRow: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(call.screenSharing ? Color.red : Color.secondary.opacity(0.12))
                    .frame(width: 40, height: 40)
                if call.callMode == .core && !call.screenSharing {
                    // The picker IS the button — the system
                    // draws its broadcast glyph in the circle.
                    BroadcastPickerHost()
                        .frame(width: 40, height: 40)
                } else {
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.title3)
                        .foregroundColor(call.screenSharing ? .white : .secondary)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(call.screenSharing ? "Sharing your screen" : "Share screen")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                Text(screenShareCaption)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    private var screenShareCaption: String {
        if call.screenSharing {
            return "GUS can see your screen now. Stop any time from the red indicator or Control Center."
        }
        if call.callMode == .onDevice {
            return "Live screen sharing needs Core mode (this brain can't see a stream). Guided alternative: screenshot the app (Side + Volume Up), then Analyze Photo below — GUS sees that one picture. Switch to Core in the mode row for live sharing."
        }
        return "Tap the button, then start the broadcast in the system's prompt — you start it there, every time."
    }

    // MARK: - Transcript (v0.23.0)

    /// The running transcript of the call, from the data the
    /// session already keeps: completed turns from
    /// `call.turns`, the in-flight reply from
    /// `call.liveReplyText` (sentences land as their playback
    /// starts), and your in-progress words from
    /// `call.liveTranscript`. Auto-scrolls to the newest line
    /// as any of the three changes; the panel flexes to
    /// whatever height the rest of the screen leaves it, so
    /// the controls and composer never move — down to a
    /// floor (v0.47.2): the panel is the only flexible
    /// element in callContent, and everything the screen
    /// gained since v0.23.0 (the persona name, Camera and
    /// Watch controls, stackable notices, push-to-talk,
    /// the Share screen row) was quietly spending its
    /// height, squeezing it toward invisibility on
    /// shorter screens. The minHeight below is the
    /// guarantee that can't happen again; the room comes
    /// from the in-call face stepping down (headerSection)
    /// and the notices' live-call line cap (statusBlock).
    /// v0.74.0: the floor steps down 170 → 120 — the field
    /// showed the sum of every fixed element plus the old
    /// floor exceeding even a large phone's height, so
    /// the Share screen row (the stack's last element)
    /// hung off the bottom edge, half-cut. The floor's
    /// job is a guarantee against invisibility, not a
    /// size; 120 keeps a real, readable panel, and the
    /// panel still flexes up to whatever room the screen
    /// actually leaves it.
    /// The stack inside is a plain VStack, not a
    /// LazyVStack: call turn counts are modest, and a lazy
    /// stack's not-yet-realized bottom anchor made
    /// ScrollViewReader.scrollTo silently no-op — the
    /// anchor now always exists when scrollTranscript
    /// fires.
    private var transcriptPanel: AnyView {
        return AnyView(Group {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Transcript")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                Spacer(minLength: 8)
                // Minimize (v0.84.0): fold the panel from
                // its own header — the same switch Settings
                // and the control bar write. Only in call:
                // pre-call the panel is the screen's
                // explanation of itself.
                if inCall {
                    Button {
                        transcriptExpanded.toggle()
                    } label: {
                        Image(systemName: transcriptExpanded
                            ? "chevron.down.circle" : "chevron.up.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 28, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(transcriptExpanded
                        ? "Shrink transcript" : "Expand transcript")
                    Button {
                        transcriptHidden = true
                    } label: {
                        Image(systemName: "chevron.down.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 28, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide transcript")
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if call.turns.isEmpty && call.photoEntries.isEmpty && call.liveReplyText.isEmpty && call.liveTranscript.isEmpty {
                            Text("What you say and what GUS answers will appear here as you talk.")
                                .font(.callout)
                                .foregroundColor(.secondary)
                        }
                        // v0.36.0: camera entries interleave at
                        // their turn anchors — an entry taken
                        // before turn N renders just before
                        // turn N's rows (in Core mode that IS
                        // the photo's own turn: the photo went
                        // in, the reply came back under it).
                        // Entries anchored past the last turn
                        // (an on-device photo, whose spoken
                        // answer is a local turn that may not
                        // have landed yet, or a permission
                        // denial) render after the turns, before
                        // the live rows.
                        ForEach(Array(call.turns.enumerated()), id: \.element.id) { index, turn in
                            ForEach(call.photoEntries.filter { $0.turnAnchor == index }) { entry in
                                photoEntryRow(entry)
                            }
                            transcriptTurn(turn)
                        }
                        ForEach(call.photoEntries.filter { $0.turnAnchor >= call.turns.count }) { entry in
                            photoEntryRow(entry)
                        }
                        if showLiveReply {
                            transcriptRow(speaker: "GUS", text: call.liveReplyText, tint: .accentColor)
                        }
                        if !call.liveTranscript.isEmpty {
                            transcriptRow(speaker: "You", text: call.liveTranscript + " …", tint: .primary, italic: true)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(Self.transcriptBottomID)
                    }
                    // v0.84.0 clipping fix: the scroll
                    // content keeps clear of the panel
                    // header — Glenn's v0.83.0 shot showed
                    // the first row ("Watching on — GUS
                    // checks snapshots…") half-cut under
                    // the TRANSCRIPT header when the stack
                    // squeezed the panel. The padding plus
                    // the panel's own clip below keep every
                    // row inside its box at any height.
                    // v0.86.0: real breathing room top and
                    // bottom — the field shot showed the
                    // first visible line half-cut at the
                    // scroll viewport's edge.
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Keyboard dismissal (v0.85.0): drag the
                // transcript and the keyboard follows; a
                // tap on it resigns too. Simultaneous,
                // never exclusive — long-press pinning and
                // text selection keep their gestures.
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    TapGesture().onEnded { composerFocused = false })
                .frame(minHeight: 0, maxHeight: .infinity)
                .onChange(of: call.turns.count) { _ in scrollTranscript(proxy) }
                .onChange(of: call.photoEntries.count) { _ in scrollTranscript(proxy) }
                .onChange(of: call.liveTranscript) { _ in scrollTranscript(proxy) }
                .onChange(of: call.liveReplyText) { _ in scrollTranscript(proxy) }
            }
        }
        // v0.84.0: the floor steps down again while the
        // control bar is expanded (120 → 56) — the bar's
        // controls in view outrank panel height, and the
        // panel scrolls; it steps back up on collapse.
        // Full-bleed caps the panel instead (the picture
        // is the screen; the transcript floats over its
        // lower third, never wallpapering it).
        .frame(maxWidth: .infinity,
               minHeight: fullBleedCamera ? 0 : (inCall ? 64 : 120),
               maxHeight: fullBleedCamera ? 190 : (transcriptExpanded ? .infinity : (inCall ? 96 : .infinity)),
               alignment: .topLeading)
        .padding(12)
        .background(fullBleedCamera
            ? Color.black.opacity(0.55)
            : Color.secondary.opacity(0.08))
        .cornerRadius(12)
        .clipped()
            })
    }

    private static let transcriptBottomID = "transcript-bottom"

    private func scrollTranscript(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(Self.transcriptBottomID, anchor: .bottom)
        }
    }

    /// The in-flight reply row shows only until the finished
    /// turn lands carrying the same words — then the turn's
    /// own row is the record and the live row steps aside.
    private var showLiveReply: Bool {
        guard !call.liveReplyText.isEmpty else { return false }
        return call.turns.last?.replyText != call.liveReplyText
    }

    @ViewBuilder
    private func transcriptTurn(_ turn: VoiceSessionState.Turn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if turn.watch == true {
                // An ambient Watch observation (v0.37.0):
                // nobody spoke — GUS looked. The caption
                // says so; the reply row below is the
                // comment, in GUS's name as always.
                Text("GUS LOOKED — LIVE VISION")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
            }
            if let transcript = turn.transcript, !transcript.isEmpty {
                transcriptRow(speaker: "You", text: transcript, tint: .primary)
            }
            if let reply = turn.replyText, !reply.isEmpty {
                transcriptRow(speaker: "GUS", text: reply, tint: .accentColor)
            }
            if turn.interrupted {
                Text("Interrupted — speech cut, nothing else stopped.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func transcriptRow(speaker: String, text: String, tint: Color, italic: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(speaker)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
            Text(text)
                .font(.subheadline)
                .italic(italic)
                .foregroundColor(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Pin from the record (v0.82.0): long-press any
        // transcript line to make it the watch task —
        // "help me pick an outfit" said in Listen becomes
        // the pin, with the spoken read-back.
        .contextMenu {
            Button {
                call.pinVisionTask(text, transcript: nil)
            } label: {
                Label("Pin to a watch task", systemImage: "pin.fill")
            }
        }
    }

    /// One camera entry in the transcript (v0.36.0): the
    /// "You" row for a photo — the thumbnail when there is
    /// one (a problem entry has none), and under it, in
    /// caption words, what happened to it. This row is the
    /// visible record that a photo was taken on this call;
    /// nothing about a capture is silent.
    ///
    /// v0.50.0 (roadmap item 26, Glenn's 2026-11-28
    /// screenshot): the label follows WHOSE entry it is.
    /// An entry WITH a photo is the operator's — "You". An
    /// entry with NO photo is a system notice the call
    /// generated itself (a permission denial, the Live
    /// Vision refusal, Watch turning on or off) — through
    /// v0.49.0 those rendered under "You" too, so GUS's
    /// own words ("Watching needs Core mode — this brain
    /// can't see yet.") read as the operator's. They
    /// render under "GUS" now: the notice is the app
    /// speaking, and the transcript says so.
    @ViewBuilder
    private func photoEntryRow(_ entry: CallPhotoEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.imageData == nil ? "GUS" : "You")
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
            if let data = entry.imageData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 160)
                    .cornerRadius(8)
            }
            Text(entry.note)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The camera button's gate (v0.36.0). Permission first,
    /// in context: a denial (or a device with no camera)
    /// lands as plain words in the transcript via
    /// CallSession.notePhotoProblem — the operator is never
    /// left wondering whether a photo happened. Granted (or
    /// not yet asked — the system prompt then appears over
    /// this very screen, in context) opens the system
    /// camera. Exactly one photo per presentation.
    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            call.notePhotoProblem(
                "Camera access is off for GUS — turn it on in Settings → GUS → Camera if you want GUS to see.")
        case .authorized, .notDetermined:
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                showCamera = true
            } else {
                call.notePhotoProblem("This device has no camera GUS can use.")
            }
        @unknown default:
            call.notePhotoProblem("The camera isn't available right now.")
        }
    }

    // MARK: - Composer (v0.23.0)

    /// Type while talking: the draft sends into the same
    /// conversation through CallSession.sendTypedMessage —
    /// the spoken final's own doors (Shield gate on-device,
    /// the core's server-side scan in Core mode) — and the
    /// reply is spoken as part of the call. The keyboard
    /// changes nothing about hearing; the mic stays live.
    private var composer: AnyView {
        return AnyView(Group {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Type a message…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .focused($composerFocused)
                .onSubmit(sendDraft)
                // The keyboard's own Done (v0.85.0).
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { composerFocused = false }
                    }
                }
            Button(action: sendDraft) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send message")
        }
            })
    }

    private func sendDraft() {
        let text = draft
        draft = ""
        // Sent means done typing (v0.85.0): keyboard away,
        // transcript and stage get the screen back.
        composerFocused = false
        call.sendTypedMessage(text)
    }
}

/// One call control (v0.23.0): a circle with its label
/// underneath. Filled means the state is ON — accent for
/// Speaker, orange for Muted (the state that needs noticing),
/// red always for End. Unfilled is a plain ring with a
/// secondary icon. Same size and spacing for all, so
/// the row reads as one instrument, not buttons that
/// happen to share a line. v0.37.0: 50 pt, down from 60 —
/// the row held six controls then (Watch had joined), and
/// six 60 pt circles are wider than the phone. v0.50.0:
/// the row split — Mute and End wear this shape at the
/// TOP of the screen, Analyze Photo and Live Vision wear
/// it in the bottom dock, and Speaker wears the same
/// shape as a Menu label (speakerControl).
/// The floating-capsule surface (v0.50.1): a translucent
/// material capsule with a hairline edge, dark against the
/// call screen's black in either appearance — the shape
/// the in-call controls and the pre-call Done pill float
/// in (the Muse call-UI language). One definition, so the
/// two floating elements can never drift apart visually.
private struct FloatingCapsuleBackground: View {
    var body: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }
    }
}

private struct CallControlButton: View {
    let title: String
    let systemImage: String
    let filled: Bool
    // Required, and declared before `action` (v0.43.1):
    // v0.40.1's archive failed because the Camera call
    // site omitted this argument — but the v0.41.1 fix
    // (a default here) broke the call sites that DO pass
    // it: a defaulted parameter immediately before the
    // trailing-closure `action` breaks trailing-closure
    // matching (the Speaker site failed with extra /
    // missing argument errors). So every call site
    // passes fillColor explicitly, even Camera, whose
    // button is never filled and never reads the value.
    let fillColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(filled ? fillColor : Color.secondary.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: systemImage)
                        .font(.body)
                        .foregroundColor(filled ? .white : .secondary)
                }
                Text(title)
                    .font(.caption2)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// The face on the call screen (v0.15.5, "the face" —
/// Glenn approved the direction 2026-11-19 and pulled it
/// forward 2026-11-20): the avatar, decoded from its own
/// .b64 master by build-ipa.sh into its imageset — cropped
/// to the head, with a mouth that moves with Kokoro's
/// voice. v0.20.0: the art is the hyper-realistic pair
/// Glenn approved — the boy in Avatar (the default), the
/// girl in AvatarGirl — picked in Settings over
/// gus.avatar.stock, the same key the Mac keeps; the plush
/// portrait that filled this spot through v0.19.0 stays in
/// git history.
///
/// v0.31.0 (Glenn): the face is the ACTIVE PERSONA's —
/// PersonaFace.current resolves it (the persona's own
/// portrait, or the stock pick for the unsettled/Custom
/// states) — and
/// it is MUCH larger: 232 pt, the screen's dominant
/// visual in the shape of Muse's call screen, with the
/// transcript flexing around it and the controls unmoved
/// below. The animation grows with it: the mouth-flap at
/// full size, a breathing idle (a slow ±3% swell, so the
/// face feels alive in silence), and an unmistakable
/// speaking state — the backing disc swells with the
/// voice level itself and a ring pulses outward while
/// GUS talks; the listening pulse from before stays for
/// the hearing phases.
///
/// The mouth is an amplitude lip-flap, deliberately NOT
/// lip-sync: KokoroPlayer publishes the RMS of the samples
/// it is already playing (once per utterance, one pass over
/// data already in memory), and the ellipse's height
/// follows it. The animation adds no work to the audio
/// path: a 12 fps TimelineView reshapes one small ellipse,
/// and the breathing scale and pulses are plain view
/// transforms. If any of this ever threatened the call,
/// the face goes, not the call (Glenn's hard rule).
///
/// v0.32.0 polish (Glenn: the flap was "not very pretty"):
/// the mouth no longer chases the raw level. A MouthFlap
/// smoother sits between the published level and the
/// ellipse — fast attack, slower decay, advanced once per
/// tick — so the mouth moves at a syllable-like cadence
/// instead of jittering with every RMS step; the vertical
/// travel is shorter; the opening is eased (small levels
/// barely part the lips); and the patch itself is softer —
/// lower opacity, a whisper of blur on its edge — so it
/// reads as part of the face rather than pasted on. The
/// mouth centers are measured now, too (LocalBrain's
/// PersonaFace note). Still an amplitude flap, honestly:
/// prettier, not a viseme engine.
///
/// v0.54.0: now it is one — when the sentence playing is
/// one the phone synthesized itself. The speech engine
/// names each sentence as it starts (text + duration,
/// SpeechEngine.onUtteranceChange), the session lays a
/// viseme timeline against the playback clock
/// (VisemeSync), and the ellipse takes the current
/// viseme's WIDTH as well as its openness: lips pressed
/// on B/P/M, rounded small on O/U, dropped open on A.
/// The MouthFlap smoother still stands between the
/// target and the patch, so shapes land at a syllable
/// cadence instead of snapping. Core mode names no
/// sentence, so there the flap remains exactly what it
/// was. Nothing was added to the audio path: the
/// timeline is computed once per sentence on the main
/// actor, and a tick here is one lookup.
///
/// v0.70.0 (the avatar panel round, 9 of 9 seats —
/// "putting the mouth where the lips actually are, and
/// moving it when the speech actually says so"): three
/// changes. PLACEMENT: a face's geometry is derived from
/// the portrait itself by Apple Vision (FaceLandmarks)
/// — lips and eyes measured, not estimated — and the
/// measured PersonaFace record is now the fallback for
/// the window before a verdict lands. THE GATE: a
/// portrait Vision cannot place confidently gets NO
/// mouth at all — the still portrait and this view's
/// speaking treatment (disc, ring, sway) carry the call;
/// a mouth is never drawn at a guessed spot. TIMING:
/// the timeline the shapes come from is Kokoro's own
/// phoneme timeline when the synthesis carries one (the
/// grapheme estimate stands behind it, the flap behind
/// that). And the garnish the panel bundled in: a
/// procedural blink on the measured eyes and a subtle
/// sway — both off under Reduce Motion, both gone when
/// the call ends and this view leaves the screen.
///
/// v0.73.0 (the panel's option B, 8 of 9 seats): for the
/// ten shipped portraits the ellipse is retired in favor
/// of mouth PATCHES — stills of the portrait's own mouth
/// in each viseme shape, swapped over the locked base
/// (MouthPatches.swift). The timeline is the same one,
/// read through the flicker guard (heldSegments: no
/// shape shows for under 60 ms) and blended over 40 ms
/// at the swap; Core mode's amplitude path buckets the
/// flap's smoothed openness into rest / small / open
/// patches under the same hold. The gate is unchanged —
/// no placed face, no mouth, patch or ellipse — and a
/// portrait with no patch set (a custom photo) keeps
/// the ellipse exactly as it was. The blink is
/// untouched: it was never the problem.
///
/// Each face's crop and mouth calibration lives in
/// PersonaFace (LocalBrain.swift, beside the persona it
/// belongs to); every constant is eyeballed until Glenn
/// sees it on his phone and says it is right.
/// The flap's memory (v0.32.0): one smoothed level,
/// advanced once per TimelineView tick toward the live
/// target. Attack (target above the smoothed value) takes
/// a big step per tick — a syllable's onset lands at once;
/// decay takes a small one, so the mouth settles shut over
/// several ticks instead of snapping. Mutating this inside
/// the tick closure is safe: nothing here publishes, so no
/// view invalidation rides on it — the TimelineView's own
/// clock is the redraw.
private final class MouthFlap: ObservableObject {
    private(set) var smoothed: CGFloat = 0

    func advance(toward target: CGFloat) -> CGFloat {
        let step: CGFloat = target > smoothed ? 0.55 : 0.24
        smoothed += (target - smoothed) * step
        if abs(target - smoothed) < 0.002 { smoothed = target }
        return smoothed
    }
}

struct AvatarFaceView: View {
    let level: Float
    let speaking: Bool
    let listening: Bool
    /// The current sentence's viseme timeline and the
    /// moment its playback started (v0.54.0), handed down
    /// from the call session. Empty whenever no local
    /// sentence is playing (Core mode) — the mouth then
    /// keeps the amplitude flap it has always had.
    let visemes: [VisemeSync.Segment]
    let utteranceStart: Date?

    @State private var breathe = false
    @State private var pulse = false
    @State private var sway = false
    /// When this face appeared — the blink's clock
    /// (v0.70.0): lid positions are a pure function of
    /// the time since, read off the mouth's own tick.
    @State private var faceShownAt = Date()
    @StateObject private var flap = MouthFlap()
    /// The mouth-patch player's state (v0.73.0): which
    /// patch is up, which it is fading from, and when the
    /// switch landed — advanced on the patch layer's own
    /// 30 fps tick, below.
    /// The pick, observed (v0.32.0) — the face re-derives
    /// the moment a persona is picked, like every other
    /// surface (see CallView's note).
    @ObservedObject private var personaSelection = PersonaSelection.shared
    /// The landmark verdicts, observed (v0.70.0): when a
    /// portrait's Vision pass lands — placed or gated —
    /// this face re-resolves its geometry in the beat.
    @ObservedObject private var faceGeometry = FaceGeometryStore.shared
    /// Reduce Motion stills the garnish (v0.70.0): no
    /// breathing, no sway, no blink — the portrait and
    /// the mouth's shapes only.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// v0.20.0: the stock avatar pick (Settings → Avatar),
    /// the same key the Mac keeps — "girl" shows AvatarGirl,
    /// anything else is the boy in Avatar, the default.
    /// v0.31.0: it only decides the face when no persona is
    /// active (or the Gus persona, who shares the
    /// boy) — a persona's own portrait outranks it.
    @AppStorage("gus.avatar.stock") private var stockAvatar = "boy"
    private var face: PersonaFace {
        PersonaFace.current(stockGirl: stockAvatar == "girl")
    }

    /// The geometry this face draws with (v0.70.0): the
    /// measured record, resolved against whatever Vision
    /// verdict the cache holds for the portrait — placed
    /// landmarks when the pass found the face, the gate
    /// (no mouth) when it did not, the record alone until
    /// a verdict lands.
    private var resolved: ResolvedFaceGeometry {
        FaceGeometryResolver.resolve(
            face: face, derived: faceGeometry.geometry(for: face.imageName))
    }

    /// The current sentence's timeline through the
    /// flicker guard (v0.73.0): the patch player reads
    /// this held timeline; the ellipse keeps the raw one.
    private var heldVisemes: [VisemeSync.Segment] {
        VisemeSync.heldSegments(visemes, minHold: MouthPatchSet.minHold)
    }

    /// This portrait's mouth-patch rect (v0.73.0), when
    /// the patches draw at all: the portrait has a set
    /// AND the gate allows a mouth. Nil — a custom photo,
    /// a gated portrait — and the ellipse rig stands.
    private var patchRect: MouthPatchSet.PatchRect? {
        resolved.mouthAllowed ? MouthPatchSet.rect(for: face.imageName) : nil
    }

    /// v0.31.0: properly large (see the type comment) —
    /// the old 120 pt face read as a thumbnail next to the
    /// transcript; this one IS the call screen.
    /// v0.37.0: the size is the caller's choice now — the
    /// full 232 pt when the face owns the screen, a 104 pt
    /// participant tile while Watch mode's camera tiles
    /// share it.
    var side: CGFloat = 232

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(speaking ? 0.3 : 0.15))
                .frame(width: side + 20, height: side + 20)
                // The speaking swell: the disc breathes with
                // the voice itself, on the same published
                // level the mouth follows.
                .scaleEffect(speaking ? 1.0 + CGFloat(level) * 0.07 : 1.0)
            if speaking {
                Circle()
                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 2)
                    .frame(width: side + 20, height: side + 20)
                    .scaleEffect(pulse ? 1.1 : 1.0)
                    .opacity(pulse ? 0.12 : 0.55)
            }
            if listening {
                Circle()
                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 2)
                    .frame(width: side + 20, height: side + 20)
                    .scaleEffect(pulse ? 1.1 : 1.0)
                    .opacity(pulse ? 0.15 : 0.6)
            }
            faceView
        }
        .scaleEffect(breathe ? 1.03 : 1.0)
        // The sway (v0.70.0): a sub-2pt drift on a slower
        // clock than the breathing, so the portrait rests
        // like a person holding still, not a statue
        // swelling — and nothing at all under Reduce
        // Motion, where sway never starts and the offset
        // reads zero.
        .offset(x: reduceMotion ? 0 : (sway ? 1.5 : -1.5),
                y: reduceMotion ? 0 : (sway ? 0.8 : -0.8))
        .accessibilityHidden(true)
        .onAppear {
            faceShownAt = Date()
            faceGeometry.ensureDerived(for: face)
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                    breathe = true
                }
                withAnimation(.easeInOut(duration: 5.3).repeatForever(autoreverses: true)) {
                    sway = true
                }
            }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onDisappear {
            // The call ended: every garnish stops with the
            // view, and a later call's face starts settled.
            breathe = false
            sway = false
            pulse = false
        }
        .onChange(of: face.imageName) { _, _ in
            faceGeometry.ensureDerived(for: face)
        }
    }

    private var faceView: AnyView {
        return AnyView(Group {
        GeometryReader { geo in
            let s = geo.size.width
            let rendered = s / face.cropSide
            ZStack(alignment: .topLeading) {
                Image(face.imageName)
                    .resizable()
                    .frame(width: rendered, height: rendered)
                    .offset(x: -face.cropOriginX * rendered, y: -face.cropOriginY * rendered)
                TimelineView(.periodic(from: .now, by: 1.0 / 12.0)) { context in
                    // One smoother step per tick (v0.32.0):
                    // the ellipse follows the flap's memory,
                    // never the raw target — and the
                    // spring that used to animate the raw
                    // level's steps is gone; it was half the
                    // jitter. v0.54.0: the target is the
                    // current viseme's openness when a
                    // sentence's timeline is known, and the
                    // width follows the viseme too — the
                    // smoother now irons shape changes the
                    // same way it ironed level changes.
                    let target = mouthTarget(at: context.date)
                    let tickOpen = flap.advance(toward: speaking ? target.open : 0)
                    ZStack {
                        // THE GATE (v0.70.0): a mouth exists
                        // only when the geometry is allowed
                        // one — a placed Vision verdict or the
                        // measured record. A gated portrait
                        // draws no mouth at all, ever: the
                        // portrait and the speaking disc/ring
                        // carry the call.
                        // The mouth patches (v0.73.0, rebuilt
                        // v0.74.0): where the portrait has a
                        // patch set, the current viseme's
                        // still is the mouth, drawn at its
                        // extraction rect over the locked base
                        // (the rect is in full-portrait space,
                        // so it rides the same crop transform
                        // the base image does). v0.73.0 ran
                        // this layer on its own 30 fps clock
                        // with a stateful player — and in the
                        // field the mouths never moved. The
                        // artwork, the rects, and the assets
                        // in the shipped IPA all verified, so
                        // v0.74.0 moves the patches into THIS
                        // tick — the one that already draws
                        // the blink — as a pure function of
                        // the timeline and the clock (see
                        // patchFrame): one moving part, the
                        // same one the rest of the face uses.
                        // The ellipse below remains the mouth
                        // for faces without a patch set.
                        if resolved.mouthAllowed {
                            if let patchRect {
                                let frame = patchFrame(at: context.date, tickOpen: tickOpen)
                                ZStack(alignment: .topLeading) {
                                    if frame.blend < 1,
                                       let name = MouthPatchSet.assetName(
                                           portrait: face.imageName, viseme: frame.previous) {
                                        patchImage(name, rect: patchRect, rendered: rendered)
                                            .opacity(1 - frame.blend)
                                    }
                                    if let name = MouthPatchSet.assetName(
                                        portrait: face.imageName, viseme: frame.current) {
                                        patchImage(name, rect: patchRect, rendered: rendered)
                                            .opacity(frame.blend)
                                    }
                                }
                                .frame(width: s, height: s)
                            } else {
                                Ellipse()
                                    .fill(Color(red: 0.25, green: 0.13, blue: 0.04).opacity(0.78))
                                    .frame(width: s * resolved.mouthWidth * target.width,
                                           height: mouthHeight(at: context.date, level: tickOpen))
                                    .blur(radius: max(1, s * 0.008))
                                    .position(x: s * resolved.mouthCenter.x, y: s * resolved.mouthCenter.y)
                            }
                        }
                        // The blink (v0.70.0): a soft lid
                        // shadow over each MEASURED eye,
                        // its height the closure BlinkSync
                        // reads off the time since this face
                        // appeared. Unmeasured eyes — and
                        // Reduce Motion — draw nothing.
                        if !reduceMotion,
                           let leftEye = resolved.leftEye,
                           let rightEye = resolved.rightEye {
                            let closure = BlinkSync.lidClosure(
                                at: context.date.timeIntervalSince(faceShownAt))
                            if closure > 0.01 {
                                ForEach([leftEye, rightEye], id: \.x) { eye in
                                    Ellipse()
                                        .fill(Color(red: 0.25, green: 0.13, blue: 0.04).opacity(0.5))
                                        .frame(width: s * resolved.eyeWidth * 1.2,
                                               height: s * resolved.eyeWidth * 0.30 * closure)
                                        .blur(radius: max(1, s * 0.006))
                                        .position(x: s * eye.x, y: s * eye.y)
                                }
                            }
                        }
                    }
                    .frame(width: s, height: s)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
            })
    }

    /// What the mouth is reaching for at this instant
    /// (v0.54.0): when the playing sentence's viseme
    /// timeline is known, the viseme in force at the
    /// playback clock's elapsed time — its openness, gated
    /// on there being real volume (a named sentence whose
    /// level is ~0 is not actually sounding), and its
    /// width. When no sentence is known (Core mode), the
    /// target is the amplitude flap exactly as it was:
    /// openness = the level, width unchanged. Pure view
    /// math — a timeline lookup and a comparison; the
    /// audio path never hears about any of this.
    private func mouthTarget(at date: Date) -> (open: CGFloat, width: CGFloat) {
        if let utteranceStart, !visemes.isEmpty {
            let elapsed = date.timeIntervalSince(utteranceStart)
            let viseme = VisemeSync.viseme(at: elapsed, in: visemes)
            let sounding = level > 0.01
            return (sounding ? CGFloat(viseme.shape.openFactor) : 0,
                    CGFloat(viseme.shape.widthFactor))
        }
        return (CGFloat(level), 1.0)
    }

    /// The patch frame for a tick (v0.74.0): a PURE
    /// function of the viseme timeline and the clock —
    /// the current segment's viseme, the one before it,
    /// and how far into the boundary crossfade the tick
    /// lands. No player state, no second clock: the same
    /// tick that draws the blink draws this. Past the
    /// last segment the mouth fades back to rest off the
    /// final shape; a pause the level meter can hear
    /// (a named sentence at ~no volume) reads as lips
    /// closed. Amplitude mode (Core speech): the flap's
    /// smoothed openness for THIS tick, bucketed — quiet
    /// is rest (the base portrait), a murmur is the small
    /// patch, real volume is the open patch; the flap's
    /// own smoothing is the motion, so no crossfade rides
    /// on top. Not speaking at all is rest, whatever
    /// either path says.
    private func patchFrame(
        at date: Date, tickOpen: CGFloat
    ) -> (current: Viseme, previous: Viseme, blend: Double) {
        guard speaking else { return (.rest, .rest, 1) }
        if let utteranceStart, !visemes.isEmpty {
            let elapsed = date.timeIntervalSince(utteranceStart)
            let held = heldVisemes
            var current: Viseme = .rest
            var previous: Viseme = .rest
            var boundary = 0.0
            if let last = held.last, elapsed >= last.end {
                previous = last.viseme
                boundary = last.end
            } else {
                for (index, segment) in held.enumerated()
                where elapsed < segment.end {
                    current = segment.viseme
                    boundary = segment.start
                    if index > 0 { previous = held[index - 1].viseme }
                    break
                }
                if level <= 0.01 { current = .closed }
            }
            let blend = min(1, max(0, (elapsed - boundary) / MouthPatchSet.crossfade))
            return (current, previous, blend)
        }
        let bucket: Viseme = tickOpen < 0.05 ? .rest : (tickOpen < 0.4 ? .small : .open)
        return (bucket, bucket, 1)
    }

    /// One patch, drawn at its extraction rect over the
    /// locked base: the rect is full-portrait space, so
    /// the crop transform that places the base image
    /// places the patch — same rendered size, offset by
    /// the rect's origin less the crop's origin.
    private func patchImage(
        _ name: String, rect: MouthPatchSet.PatchRect, rendered: CGFloat
    ) -> some View {
        Image(name)
            .resizable()
            .frame(width: rect.width * rendered,
                   height: rect.height * rendered)
            .offset(x: (rect.x - face.cropOriginX) * rendered,
                    y: (rect.y - face.cropOriginY) * rendered)
    }

    /// Mouth height for a tick, from the SMOOTHED level:
    /// closed is a thinner line than v0.31.0's, the travel
    /// is shorter (0.058 of the face over the line, was
    /// 0.085), and the opening is eased — a smoothstep over
    /// the level, so quiet syllables barely part the lips
    /// and only real volume opens the mouth. A slow, small
    /// flutter rides on top so a held vowel doesn't freeze
    /// the mouth mid-shape. Pure view math — the audio path
    /// never hears about any of this.
    private func mouthHeight(at date: Date, level tickLevel: CGFloat) -> CGFloat {
        guard tickLevel > 0.004 else { return side * 0.018 }
        let clamped = min(max(tickLevel, 0), 1)
        let eased = clamped * clamped * (3 - 2 * clamped)
        let flutter = 0.97 + 0.03 * sin(date.timeIntervalSinceReferenceDate * 7)
        return side * (0.018 + eased * 0.058 * CGFloat(flutter))
    }
}

/// The Devices control (v0.31.0): the system route picker
/// as a circle of its own — Bluetooth headsets, AirPlay,
/// the car, every output the phone can see, in the
/// system's own sheet (AVRoutePickerView). Picking a
/// device there routes the call's audio through the
/// session like any route change: CallSession watches
/// route changes, never fights an external device's route,
/// and the Speaker control keeps showing the actual route.
/// v0.50.0: its home moved — through v0.49.0 it was the
/// control row's fourth circle; the Speaker control's
/// menu hosts it now, on the audio-devices sheet
/// (routeDevicesSheet), because one button owns audio
/// routing (Glenn's ruling).
private struct CallRouteButton: View {
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: 40, height: 40)
                RoutePickerView()
                    .frame(width: 40, height: 40)
            }
            Text("Devices")
                .font(.caption)
                .foregroundColor(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Audio devices")
    }
}

private struct RoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .secondaryLabel
        picker.activeTintColor = .systemBlue
        picker.backgroundColor = .clear
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// The system camera, wrapped for SwiftUI (v0.36.0): the
/// stock UIImagePickerController in camera mode — the
/// pragmatic v1, no custom viewfinder. One photo per
/// presentation: the delegate hands back the captured
/// image (or nil on cancel) and the cover dismisses.
private struct CallCameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (UIImage?) -> Void
        init(onCapture: @escaping (UIImage?) -> Void) { self.onCapture = onCapture }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            onCapture(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCapture(nil)
        }
    }
}

/// The Watch preview's SwiftUI host (v0.37.0): the capture
/// controller's container view, embedded as-is — the
/// controller owns the preview layers and their layout;
/// this host only gives the view a place on the call
/// screen. The view is the session's one preview surface,
/// created with the CallSession and reused across calls.
private struct WatchPreviewHost: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// The system broadcast picker's SwiftUI host (v0.45.0):
/// RPSystemBroadcastPickerView is the ONLY door to a
/// ReplayKit broadcast — tapping it presents iOS's own
/// broadcast UI (the consent surface), with our extension
/// preselected via preferredExtension, and the operator
/// starts the broadcast there. The microphone button is
/// off: the call already has the operator's voice through
/// its own hearing path; the broadcast is for the screen.
private struct BroadcastPickerHost: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(
            frame: CGRect(x: 0, y: 0, width: 50, height: 50))
        picker.preferredExtension = "com.startekenterprises.gus.broadcast"
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

/// Moves cheat sheet (v0.94.15, Glenn): every skill
/// the avatar can do as a big kid-friendly button,
/// with the words that trigger it by voice underneath.
/// Tap = do it now; the checkbox hides/shows the
/// Moves button on the call screen.
struct MovesCheatSheet: View {
    @Binding var showMovesButton: Bool
    var trainerExercises: Bool = false
    let play: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    private let moves: [(String, String, String, String)] = [
        ("Wave", "wave", "hand.wave", "say: wave"),
        ("Nod", "nod", "checkmark.circle", "say: nod"),
        ("Bow", "bow", "arrow.down.circle", "say: take a bow"),
        ("Bend", "bend", "figure.stand", "say: bend over"),
        ("Spin", "spin", "arrow.triangle.2.circlepath", "say: spin around"),
        ("Turn around", "turnAround", "arrow.uturn.left", "say: turn around"),
        ("Face me", "faceMe", "face.smiling", "say: face me"),
        ("Jump", "jump", "arrow.up.circle", "say: jump"),
        ("Dance", "dance", "figure.dance", "say: dance"),
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(trainerExercises
                        ? "Tap an exercise and I'll demo it, or just say it on the call. Curls and presses are mimed — no dumbbell props yet."
                        : "Tap a move, or just say it on the call.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    if trainerExercises {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(TrainerExercise.all) { exercise in
                                Button {
                                    play(exercise.id)
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: exercise.symbol).font(.title2)
                                        Text(exercise.name).font(.headline)
                                            .multilineTextAlignment(.center)
                                        Text("say: \(exercise.sayPhrase)").font(.caption2)
                                            .foregroundColor(.secondary)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 92)
                                    .background(Color.accentColor.opacity(0.16))
                                    .cornerRadius(16)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(exercise.name) — say: \(exercise.sayPhrase)")
                            }
                        }
                        Text("Everyday moves")
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(moves, id: \.1) { move in
                            Button {
                                play(move.1)
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: move.2).font(.title2)
                                    Text(move.0).font(.headline)
                                    Text(move.3).font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 92)
                                .background(Color.secondary.opacity(0.12))
                                .cornerRadius(16)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(move.0) — \(move.3)")
                        }
                    }
                    Toggle("Show the Moves button on calls", isOn: $showMovesButton)
                        .font(.subheadline)
                }
                .padding(20)
            }
            .navigationTitle("Moves")
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
