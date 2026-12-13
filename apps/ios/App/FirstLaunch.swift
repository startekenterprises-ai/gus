import Foundation

/// The first-launch wake-up (v0.80.0, Glenn's build order
/// from the 2026-12-09 walk): a fresh install's first
/// launch is a MOMENT, not a setup wizard. No login wall
/// added, no signup, no model picker, no choices — Gus
/// wakes up on the call screen, asks for the camera in
/// plain words, looks at the person through Vision, and
/// says a proper hello. This file holds the flow's shape
/// and its defaults; CallView runs the steps on screen,
/// CallSession owns the look itself, and RootView is the
/// door that presents it — exactly once per install.

/// The flow's steps, IN ORDER — the order is the spec:
/// the avatar wakes, the camera is explained BEFORE the
/// system asks, permissions land, the look happens at
/// the Balanced tier, the greeting speaks, and only then
/// is it the normal call screen. Nothing may jump the
/// queue: a picker or a settings door inserted between
/// these steps is the friction this build exists to
/// remove.
enum FirstLaunchStep: Int, CaseIterable {
    case wakeUp = 0
    case cameraPrePrompt
    case permissions
    case visionLook
    case greeting
    case callScreen
}

enum FirstLaunch {
    /// The one record that the moment already happened.
    /// Absent (a fresh install, or an install meeting
    /// v0.80.0 for the first time) the wake-up is owed;
    /// present, it never repeats — later launches are the
    /// ordinary app, start-in-call preference and all.
    static let completedKey = "gus.firstLaunch.completed"

    static var isPending: Bool {
        !UserDefaults.standard.bool(forKey: completedKey)
    }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: completedKey)
    }

    /// Who wakes up: Gus himself — not the Secret Agent,
    /// not the Devil, not a Wildcard roll (Glenn's calls,
    /// 2026-12-09). The persona pick itself is settled at
    /// app launch by LocalBrain.settleDefaultPersona;
    /// this id names whose VOICE default below is set.
    static let personaID = "gus"

    /// Gus's first-launch voice: the British male Kokoro
    /// voice (bm_george) — Glenn's pick for the wake-up
    /// hello (NOT af_heart, too widely used; NOT
    /// af_nicole, the wrong vibe for a first hello).
    static let voiceID = "bm_george"

    /// The greeting look's tier: Balanced — fast enough
    /// to feel alive, detailed enough to say something
    /// specific. The look reads its frame cap from this
    /// tier, so the promise and the engine can never
    /// disagree about which tier ran.
    static let greetingQuality: WatchQuality = .balanced

    /// The friendly pre-prompt, shown BEFORE the system's
    /// camera ask: what the camera is for, in plain words,
    /// with the privacy fact stated up front. It doubles
    /// as the camera-purpose explanation — the words are
    /// honest: the look is one look, on this phone, and
    /// the frame is never recorded or sent anywhere.
    static let cameraPrePrompt = "Hello — I'm Gus, and I've just woken up on your iPhone. If you let me use the camera, I can look at you and say a proper hello. It's one look, right here on this phone — nothing is recorded, and nothing leaves the iPhone."

    /// The first-launch defaults, settled before the
    /// wake-up cover opens: Gus speaks with the British
    /// male voice unless the operator has ALREADY given
    /// Gus a voice of their own — the assignment is the
    /// operator's overlay (PersonaVoiceAssignment), and a
    /// first launch never overwrites a choice that exists.
    /// The shipped roster is untouched: these are only the
    /// values a never-touched install wakes up with.
    static func prepareDefaults() {
        if PersonaVoiceAssignment.voiceID(forPersona: personaID) == nil {
            PersonaVoiceAssignment.setVoiceID(voiceID, forPersona: personaID)
        }
    }

    /// Zero-choice model bootstrap: the vision pair is
    /// fetched SILENTLY at first shell open — no picker,
    /// no button, no mention of models at all. (In the
    /// App Store shape this download is the essential
    /// Background Asset landing at install; in these alpha
    /// builds the silent auto-download is its equivalent.)
    /// ModelLibrary.download is the one door and it is
    /// safe to knock on blindly: present, downloading, and
    /// can't-fit are all quiet no-ops there. Since v0.90.8
    /// this pair IS the chat brain too — Everyday chats
    /// and sees — so this one silent download is the
    /// whole first-launch model story; the older Qwen3-4B
    /// brain stays usable under Advanced for installs
    /// that already have it.
    static func bootstrap() {
        prepareDefaults()
        if !ModelStore.isPresent(GUSModelManifest.brainVision) {
            // ModelLibrary is main-actor isolated and
            // bootstrap() runs in a plain synchronous
            // context (the shell's onAppear) — hop.
            Task { @MainActor in
                ModelLibrary.shared.download(GUSModelManifest.brainVision)
            }
        }
    }
}
