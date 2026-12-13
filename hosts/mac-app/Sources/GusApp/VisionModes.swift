import Foundation

/// Vision modes (v0.82.0, Glenn's 2026-12-10 direction):
/// what GUS is DOING with its eyes while Watching, as
/// three buttons beside Quick/Balanced/Detailed — the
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
    case pinned

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .look: return "Look"
        case .listen: return "Listen"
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
    /// answers instead); Look and Pinned speak up.
    var speaksObservations: Bool { self != .listen }

    /// The vision engine's ask for an ambient look in
    /// this mode. Look keeps the quality tier's own
    /// prompt (the caller passes it through); Pinned
    /// scopes the look to the task and gives the engine
    /// a silence word, so an unchanged scene does not
    /// narrate itself. Listen looks with the tier's
    /// prompt too — the observation is stored, not
    /// spoken.
    func observationPrompt(qualityPrompt: String, task: String) -> String {
        switch self {
        case .look, .listen:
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
