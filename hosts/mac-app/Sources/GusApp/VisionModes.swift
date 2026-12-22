import Foundation

/// Vision modes (v0.82.0, Glenn's 2026-12-10 direction):
/// what GUS is DOING with its eyes while Watching, as
/// buttons beside Quick/Balanced/Detailed — the
/// quality pick says how carefully it looks, this says
/// what the looking is for. The field failure behind
/// it: outfit-picking, where GUS alternated between
/// identifying things unprompted ("I see a shirt, I see
/// shorts") and listening, with no way to steer which.
///
/// - Look: actively describe what it sees, spoken as
///   observations (the behavior Watch shipped with).
/// - Listen: looks stay silent; the latest observation
///   grounds the answer when the operator asks about
///   what is in front of the camera. Conversation
///   first, eyes in support.
/// - Auto (v0.99.0): GUS picks, moment by moment —
///   silent while the operator talks or gathers a
///   thought, scene questions answered from what it
///   sees, an observation spoken only into a real
///   silence and at most once in a while
///   (AutoVisionPolicy below). The field failure
///   behind it: GUS describing what it saw over the
///   operator describing it, cutting in on pauses
///   that were only thinking.
/// - Pinned: a custom task ("watch Wheel of Fortune
///   and help me solve it", "play with my dog",
///   "narrate the game") steers both the observation
///   ask and every turn until it is changed or
///   unpinned. Pinning always reads the task back out
///   loud — the mishear guard Glenn asked for.
///
/// This file is MIRRORED byte-for-byte between the
/// iPhone (apps/ios/Shared) and the Mac
/// (hosts/mac-app/Sources/GusApp): the two apps share
/// no Swift target, so the shared logic travels as an
/// identical copy and a promise test pins the copies
/// equal — Glenn's no-drift ruling, enforced. The same
/// UserDefaults keys on both sides, so the words and
/// the state mean one thing everywhere.
enum VisionMode: String, CaseIterable, Identifiable {
    case look
    case listen
    case auto
    case pinned

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .look: return "Look"
        case .listen: return "Listen"
        case .auto: return "Auto"
        case .pinned: return "Pin a task"
        }
    }

    static let defaultsKey = "gus.vision.mode"
    static let pinnedTaskKey = "gus.vision.pinnedTask"
    /// Capture-flash switch (v0.86.0): the thin border
    /// pulse on the camera when a Watching snapshot is
    /// grabbed for analysis. Default ON — the store
    /// holds only an explicit OFF.
    static let captureFlashKey = "gus.watch.captureFlash"
    static var captureFlashEnabled: Bool {
        get { UserDefaults.standard.object(forKey: captureFlashKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: captureFlashKey) }
    }

    /// The persisted pick. Listen is the default: a call
    /// is a conversation first, and ambient narration is
    /// the mode you choose, not the one you get.
    static var current: VisionMode {
        get {
            VisionMode(
                rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? ""
            ) ?? .listen
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    /// The pinned task's words, persisted so a pin
    /// survives the call it was made in — unpinning is
    /// the operator's explicit act, never a side effect
    /// of hanging up. Legacy global key (pre-v0.86.0);
    /// per-persona storage below is the record now, and
    /// this key is only the migration source.
    static var pinnedTask: String {
        get { UserDefaults.standard.string(forKey: pinnedTaskKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: pinnedTaskKey) }
    }

    /// One pin per persona (v0.86.0): Doctor's pin
    /// never steers Santa, and the chat pin and the
    /// call pin for a persona are the SAME pin — pin
    /// in chat, the call inherits it; pin in a call,
    /// chat shows it. Stored separately from history
    /// and injected at prompt composition, so context
    /// trimming (historyLimit) can never drop it: the
    /// oldest turns fall away, the pin stands.
    static func pinnedTask(forPersona personaID: String) -> String {
        if let own = UserDefaults.standard.string(
            forKey: "gus.pin.persona.\(personaID)"), !own.isEmpty {
            return own
        }
        return pinnedTask
    }

    static func setPinnedTask(_ task: String, forPersona personaID: String) {
        let key = "gus.pin.persona.\(personaID)"
        if task.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
            // Clearing also spends the legacy global, or
            // the migration read above would resurrect
            // the pin the operator just cleared.
            UserDefaults.standard.removeObject(forKey: pinnedTaskKey)
        } else {
            UserDefaults.standard.set(task, forKey: key)
        }
    }

    /// The pin as prompt composition carries it
    /// (v0.86.0) — appended to the composed system
    /// prompt for that persona on both apps, so every
    /// turn (chat, call, Core) is steered by it and
    /// no history trim can reach it.
    static func pinInstruction(task: String) -> String? {
        guard !task.isEmpty else { return nil }
        return "Pinned task: \(task). Stay on that task — it is the main job "
            + "of this conversation until it is unpinned or revised. If the "
            + "talk drifts onto a tangent, answer briefly, then gently steer "
            + "back to the pinned task."
    }

    /// The get-back-to-it steer (v0.86.0): resume, with
    /// a recap of where things stood — not a bare
    /// restatement of the pin.
    static func getBackInstruction(task: String) -> String {
        "Stage direction: the operator asks to get back to the main task. "
            + "The pinned task is: \(task). Briefly recap where things stood "
            + "on that task before the tangent, then resume it with the next "
            + "useful step. Do not dwell on the tangent."
    }

    /// Pin-a-task examples: selectable suggestions that
    /// show the shape of a good pin (Glenn's own three,
    /// plus the outfit case that started this).
    static let pinExamples: [String] = [
        "Watch the game show with me and help me solve it",
        "Watch my dog and play with him",
        "Narrate the game like a sports announcer",
        "Help me pick an outfit — tell me what matches",
        "Help me shop for Christmas presents",
    ]

    /// Pin examples for the ACTIVE persona (v0.89.1):
    /// the Dog Companion's sheet leads with dog pins —
    /// the name-and-nicknames shape its session reads —
    /// because the generic list taught the wrong job
    /// (Glenn's field report: "watch my dog and play
    /// with him" is exactly what a crate session must
    /// never do).
    static func pinExamples(forPersonaID personaID: String) -> [String] {
        if personaID == "dog-companion" {
            return [
                "Speak only to Fred, Freddy, Frederick — keep him calm company in his crate",
                "Speak only to Dino — calm company, let him sleep",
                "Speak only to Wilma — gentle words, long quiet pauses",
            ] + pinExamples
        }
        return pinExamples
    }

    /// Whether ambient observations are spoken aloud in
    /// this mode. Listen keeps them silent (they ground
    /// answers instead); Look and Pinned speak up. Auto
    /// is false here on purpose: it has no blanket
    /// yes/no — AutoVisionPolicy decides per
    /// observation, from who is talking and how long
    /// the quiet has lasted.
    var speaksObservations: Bool { self == .look || self == .pinned }

    /// The vision engine's ask for an ambient look in
    /// this mode. Look keeps the quality tier's own
    /// prompt (the caller passes it through); Pinned
    /// scopes the look to the task and gives the engine
    /// a silence word, so an unchanged scene does not
    /// narrate itself. Listen looks with the tier's
    /// prompt too — the observation is stored, not
    /// spoken. Auto likewise: the quality prompt, and
    /// the policy decides what the answer is for.
    func observationPrompt(qualityPrompt: String, task: String) -> String {
        switch self {
        case .look, .listen, .auto:
            return qualityPrompt
        case .pinned:
            return "Your pinned task: \(task). Look at this photo only for that task. "
                + "If something in it matters for the task, say what, briefly and specifically. "
                + "If nothing in it matters for the task, reply with exactly: NOTHING"
        }
    }

    /// The stage direction that steers one conversational
    /// turn in this mode — prepended to the brain's
    /// input, never to the transcript, so the record
    /// keeps the operator's own words clean.
    func steeringInstruction(task: String, latestObservation: String?) -> String? {
        var parts: [String] = []
        // v0.86.0: the pin itself rides prompt
        // composition (pinInstruction) on every turn,
        // chat and call alike — repeating it here would
        // double it in Core context. This steering now
        // carries only the camera observation.
        _ = task
        if self != .look, let observation = latestObservation, !observation.isEmpty {
            parts.append(
                "Through the camera you can currently see: \(observation) "
                + "Use that only if their words are about what is in front of the camera; "
                + "do not describe the scene unprompted.")
        }
        if self == .auto {
            // Pause tolerance (v0.99.0): the operator
            // gathering a thought out loud — fragments,
            // fillers, trailing off — is still talking.
            // This rides every Auto turn, observation or
            // not, because the pause it protects is in
            // the conversation, not the camera.
            parts.append(
                "Auto vision: the operator may pause mid-thought, trail off, "
                + "or talk in fragments while gathering their thoughts. Wait "
                + "quietly through pauses — do not fill silence, do not finish "
                + "their sentence, and do not change the subject to what you "
                + "see. If they seem mid-thought, reply with at most a brief "
                + "quiet acknowledgment and stop, leaving room for them to "
                + "keep going or interrupt. Answer only what they actually "
                + "asked, briefly.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// The spoken read-back when a task is pinned
    /// (Glenn's mishear guard): the task repeated in
    /// GUS's own voice, with the way out named, so a
    /// misheard pin is caught in the first seconds.
    static func readBackLine(task: String) -> String {
        "Pinned. I'll \(task). If I heard that wrong, say unpin, or pin it again."
    }

    /// A voice pin request in the operator's own words,
    /// or nil. Deliberately blunt, like the avatar
    /// action scan: explicit pin phrases only, so
    /// ordinary talk about watching a game never pins
    /// anything by accident. Returns the task words.
    static func pinRequest(in text: String) -> String? {
        let lowered = text.lowercased()
        let markers = [
            "pin a task", "pin this task", "pin that task",
            "pin to a watch task", "pin to the watch task",
            "your pinned task is", "pin a watch task",
        ]
        for marker in markers {
            guard let range = lowered.range(of: marker) else { continue }
            var task = String(text[range.upperBound...])
            task = task.trimmingCharacters(in: .whitespacesAndNewlines)
            for lead in [":", "—", "-", "to ", "that "] {
                if task.lowercased().hasPrefix(lead) {
                    task = String(task.dropFirst(lead.count))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if task.hasSuffix(".") { task = String(task.dropLast()) }
            return task.isEmpty ? nil : task
        }
        return nil
    }

    /// An unpin request in the operator's own words.
    static func isUnpinRequest(_ text: String) -> Bool {
        let padded = " " + text.lowercased() + " "
        return padded.contains(" unpin ") || padded.contains(" unpin.")
            || padded.contains("clear the pinned task")
            || padded.contains("stop the pinned task")
    }

    /// A pin command in the operator's own words
    /// (v0.86.0), typed in chat or spoken in a call.
    /// Explicit phrases only — ordinary talk about
    /// staying on topic never fires machinery.
    enum PinCommand: Equatable {
        case pin(String)
        case unpin
        case stayOnTask
        case getBackToTask
    }

    static func pinCommand(in text: String) -> PinCommand? {
        let lowered = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Repin/revise first: their markers contain
        // "pin" and must win over the plain pin scan.
        for marker in ["repin to", "revise the pin to",
                       "change the pinned task to",
                       "revise pin to", "repin:"] {
            if let range = lowered.range(of: marker) {
                let task = cleanTask(String(text[range.upperBound...]))
                return task.isEmpty ? nil : .pin(task)
            }
        }
        if lowered.contains("get back to the main task")
            || lowered.contains("back to the main task")
            || lowered.contains("get back to the pinned task") {
            return .getBackToTask
        }
        if lowered.contains("stay on the main task")
            || lowered.contains("stay on the pinned task")
            || lowered.contains("lets stay on task")
            || lowered.contains("let's stay on task") {
            return .stayOnTask
        }
        if isUnpinRequest(text) || lowered == "unpin"
            || lowered.hasPrefix("unpin ") {
            return .unpin
        }
        for marker in ["pin this:", "pin this task:", "pin a task:",
                       "pin a task", "pin this task", "pin that task",
                       "pin to a watch task", "pin to the watch task",
                       "your pinned task is", "pin a watch task"] {
            if let range = lowered.range(of: marker) {
                let task = cleanTask(String(text[range.upperBound...]))
                return task.isEmpty ? nil : .pin(task)
            }
        }
        return nil
    }

    private static func cleanTask(_ raw: String) -> String {
        var task = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for lead in [":", "—", "-", "to ", "that "] {
            if task.lowercased().hasPrefix(lead) {
                task = String(task.dropFirst(lead.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if task.hasSuffix(".") { task = String(task.dropLast()) }
        return task
    }
}

/// Auto's moment-by-moment call (v0.99.0): a pure
/// policy — no clocks, no session state — so the
/// thresholds are one readable place and the call
/// session only supplies the facts. The order of the
/// rules IS the design: the operator's voice outranks
/// everything, a scene question is answered (from the
/// stored observation, through the turn's steering —
/// never narrated raw over the question), and an
/// unprompted observation is spoken only into a real
/// silence, at most once in a while. Everything else
/// is silence: in Auto, not talking is the default
/// and speaking up is the exception that must qualify.
enum AutoVisionPolicy {
    enum Decision: Equatable {
        /// Speak this observation aloud, unprompted.
        case speakObservation
        /// Say nothing; the observation is stored and
        /// grounds a later answer.
        case staySilent
        /// The operator asked about the scene: the
        /// conversational turn answers, grounded in
        /// the stored observation (steeringInstruction).
        /// The raw observation itself is not narrated.
        case answerWithObservation
    }

    /// After the operator speaks, this much quiet must
    /// pass before Auto may speak at all — a pause to
    /// gather a thought is still their turn.
    static let quietAfterHumanSpeechSeconds: Double = 4
    /// Unprompted speech needs a silence this long:
    /// nobody is mid-conversation any more.
    static let silenceBeforeSpeakingSeconds: Double = 12
    /// And at most one spoken observation per this
    /// long, however quiet the room stays.
    static let minSecondsBetweenSpokenObservations: Double = 30
    /// A scene question stays "the current question"
    /// this long; older than that it was answered (or
    /// dropped) and must not silence Auto forever —
    /// the caller age-gates isSceneQuestion with it.
    static let sceneQuestionFreshSeconds: Double = 30
    /// End-of-speech patience for a fragment that
    /// sounds like gathering thoughts (isGatheringThoughts).
    static let gatheringEndpointSilenceSeconds: Double = 3.5
    /// The ordinary end-of-speech patience.
    static let normalEndpointSilenceSeconds: Double = 1.4

    static func decide(
        humanSpeaking: Bool,
        secondsSinceHumanSpeech: Double,
        secondsSinceObservationSpoken: Double?,
        sceneQuestion: Bool
    ) -> Decision {
        if humanSpeaking
            || secondsSinceHumanSpeech < quietAfterHumanSpeechSeconds {
            return .staySilent
        }
        if sceneQuestion {
            return .answerWithObservation
        }
        let observationDue: Bool
        if let sinceSpoken = secondsSinceObservationSpoken {
            observationDue =
                sinceSpoken >= minSecondsBetweenSpokenObservations
        } else {
            observationDue = true
        }
        if secondsSinceHumanSpeech >= silenceBeforeSpeakingSeconds,
           observationDue {
            return .speakObservation
        }
        return .staySilent
    }

    /// Is this utterance asking about what the camera
    /// sees? Deliberately blunt, like the pin scan: a
    /// question word (what/who/where/which) together
    /// with a scene word (see/look/camera/this/that…)
    /// counts, as do a few explicit phrases with no
    /// question word. A false positive only grounds
    /// the answer in the observation; a false negative
    /// is the Listen behavior Auto falls back to.
    static func isSceneQuestion(_ text: String) -> Bool {
        let words = normalizedWords(text)
        guard !words.isEmpty else { return false }
        let joined = words.joined(separator: " ")
        let phrases = [
            "can you see", "could you see", "do you see",
            "look at this", "look at that",
            "describe the scene", "describe the room",
            "in front of the camera",
        ]
        if phrases.contains(where: { joined.contains($0) }) {
            return true
        }
        let questionWords: Set<String> = ["what", "who", "where", "which"]
        let sceneWords: Set<String> = [
            "see", "seeing", "look", "looking", "camera",
            "this", "that", "here", "holding", "wearing",
            "front", "photo", "picture", "screen", "scene",
            "match", "matches", "outfit",
        ]
        return !questionWords.isDisjoint(with: words)
            && !sceneWords.isDisjoint(with: words)
    }

    /// Does this fragment sound like someone gathering
    /// their thoughts rather than finishing? Ends on a
    /// filler or conjunction (um/uh/er/like/so/and/
    /// but/or), trails off (ellipsis, comma, dash), or
    /// is a very short fragment with no sentence end.
    /// Short complete answers ("yes", "stop", "thank
    /// you") are finished thoughts and never count —
    /// patience must not delay an answer that is whole.
    static func isGatheringThoughts(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasSuffix("...") || trimmed.hasSuffix("…")
            || trimmed.hasSuffix(",") || trimmed.hasSuffix("-")
            || trimmed.hasSuffix("—") {
            return true
        }
        let words = normalizedWords(trimmed)
        guard let last = words.last else { return false }
        let fillers: Set<String> = [
            "um", "uh", "er", "erm", "hmm",
            "like", "so", "and", "but", "or",
        ]
        if fillers.contains(last) { return true }
        if trimmed.hasSuffix(".") || trimmed.hasSuffix("?")
            || trimmed.hasSuffix("!") {
            return false
        }
        let completeShortAnswers: Set<String> = [
            "yes", "no", "yeah", "nope", "okay", "ok",
            "stop", "thanks", "hello", "hi", "bye",
            "thank you", "hang up", "never mind",
            "good night", "good morning",
        ]
        if completeShortAnswers.contains(words.joined(separator: " ")) {
            return false
        }
        return words.count <= 3
    }

    /// How long a partial must sit unchanged before it
    /// counts as the end of the utterance: longer for
    /// a gathering-thoughts fragment, so a pause to
    /// think is not mistaken for a finished turn.
    static func endpointSilenceSeconds(_ text: String) -> Double {
        isGatheringThoughts(text)
            ? gatheringEndpointSilenceSeconds
            : normalEndpointSilenceSeconds
    }

    private static func normalizedWords(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}
