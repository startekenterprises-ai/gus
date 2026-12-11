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
    /// of hanging up.
    static var pinnedTask: String {
        get { UserDefaults.standard.string(forKey: pinnedTaskKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: pinnedTaskKey) }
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
        if self == .pinned, !task.isEmpty {
            parts.append(
                "Pinned task: \(task). Stay on that task — use the camera view and "
                + "the conversation for it, and gently steer back if the talk drifts.")
        }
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
}
