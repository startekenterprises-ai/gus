import Foundation

/// The Dog Companion (v0.89.0, Glenn's 2026-12-13
/// direction): a persona whose caller is a dog resting
/// in a crate while its person is away. The field
/// failure behind it: pinned-task attempts ("speak only
/// to Fred, very few dog friendly words, keep company,
/// no playing, let him rest, frequent long pauses")
/// still produced a Therapist talking TO the operator
/// ABOUT the dog — "Maybe it's time for a walk or some
/// playtime soon!" — the two things that must never be
/// said to a crate-bound dog nobody is home to let out.
///
/// A prompt alone cannot hold this job, so the behavior
/// is machinery, not manners:
///
/// - The spoken lines are CANNED, from the small list
///   below — a few soft words, no trigger words (play,
///   walk, outside, door, leash, ball, food, treat),
///   no promises about the person coming back, and no
///   questions outside Demo's soft rhetorical praise
///   ("Who's a good boy?"). The brain never
///   improvises at the dog.
/// - Silence is the default. A line is spoken only on
///   the cadence `quietSeconds(for:)` allows, and never
///   while the dog is sleeping — sleep is the point.
/// - Watching looks are classified into a dog state and
///   LOGGED, never narrated. Restlessness earns one
///   soothing line (throttled); calm earns presence
///   lines minutes apart; sleep earns nothing.
/// - When the session ends, the owner gets a report:
///   how long, the state timeline, how many lines were
///   spoken. The report is composed here, in plain
///   words, from the logged entries alone — it claims
///   nothing the looks did not show.
///
/// This file is MIRRORED byte-for-byte between the
/// iPhone (apps/ios/Shared) and the Mac
/// (hosts/mac-app/Sources/GusApp), the VisionModes
/// discipline: the two apps share no Swift target, so
/// the shared logic travels as an identical copy and a
/// promise test pins the copies equal. The call-side
/// wiring (timer, looks, end-of-session report) lives
/// in the iPhone's CallSession, where the crate-side
/// phone is; the Mac carries the persona and this
/// logic until its own call surface needs them.
enum DogCompanion {
    /// The persona starter's stable id, both shelves.
    static let personaID = "dog-companion"

    /// How much company, as three choices (v0.90.4,
    /// the operator's direction — the same three-pick
    /// shape as Look/Listen/Pin and Quick/Balanced/
    /// Detailed): the v0.89.1 cadence is right for a
    /// dog alone all afternoon and far too slow to
    /// demo or test while he is awake, and overnight
    /// even that is more voice than a sleeping house
    /// wants. Demo speaks often enough to show the
    /// behavior in a minute; Medium is the shipped
    /// cadence; Rest is barely-there presence. Sleep
    /// is silence in every mode — that rule is not a
    /// setting. (v0.91.1, field report: Demo at 15
    /// seconds still read as slow and inactive when
    /// tested beside the crate — and silent entirely
    /// when the camera saw no awake dog. Demo is now
    /// truly active company: a warm line about every
    /// 8 seconds, attention and praise, talking even
    /// when no dog is in view, so testing it on
    /// yourself beside the crate actually demos.
    /// Medium and Rest are unchanged.)
    enum CadenceMode: String, CaseIterable, Identifiable {
        case demo
        case medium
        case rest

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .demo: return "Demo"
            case .medium: return "Medium"
            case .rest: return "Rest / Night"
            }
        }

        /// The pick's plain-words promise, under the
        /// segmented control on both apps.
        var blurb: String {
            switch self {
            case .demo:
                return "Demo: active company — a warm line about every 8 seconds while awake, for showing and testing beside the crate. Still nothing while sleeping."
            case .medium:
                return "Medium: a gentle line about every 90 seconds while awake, rarer at rest, nothing while sleeping."
            case .rest:
                return "Rest / Night: barely-there presence — a line every several minutes, nothing while sleeping."
            }
        }

        static let defaultsKey = "gus.dog.cadenceMode"

        /// The persisted pick; Medium until chosen.
        static var current: CadenceMode {
            get {
                CadenceMode(
                    rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? ""
                ) ?? .medium
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
        }

        /// How often the session timer checks the
        /// cadence: fine enough that Demo's 8-second
        /// lines actually land on time, coarse enough
        /// that a Rest night costs almost no wake-ups.
        var tickSeconds: TimeInterval {
            switch self {
            case .demo: return 2
            case .medium: return 15
            case .rest: return 60
            }
        }
    }

    /// What a look (or a heard sound) says the dog is
    /// doing. Deliberately coarse: a snapshot can show
    /// posture, not feelings, and the report must not
    /// pretend otherwise.
    enum DogState: String, Equatable {
        case sleeping
        case resting
        case awakeCalm
        case restless
        case distressed
        case notVisible
        case unknown

        /// The report's plain words for the state.
        var reportWords: String {
            switch self {
            case .sleeping: return "sleeping"
            case .resting: return "resting calmly"
            case .awakeCalm: return "awake and calm"
            case .restless: return "restless"
            case .distressed: return "barking or whining"
            case .notVisible: return "not in view"
            case .unknown: return "unclear"
            }
        }
    }

    /// One logged moment of the session: when, what
    /// state the look showed, and the look's own words
    /// (kept for the report's honesty, quoted nowhere
    /// the dog can hear).
    struct Entry: Equatable {
        let at: Date
        let state: DogState
        let note: String
    }

    /// The vision engine's ask for a crate look: the
    /// dog's state only, one short phrase, nothing
    /// about the room. Scoped hard because the generic
    /// scene ask is what produced walk-and-play
    /// narration in the field.
    static let observationPrompt =
        "Look only at the dog in this photo. Reply with one short phrase "
        + "naming only the dog's state: sleeping, resting calmly, awake "
        + "and calm, restless, barking or whining, panting, scratching, "
        + "or not visible. Nothing about the room, nothing else."

    /// Classify a look's words into a state. Keyword
    /// order is the safety order: distress first (it
    /// earns the soothing line soonest), sleep before
    /// calm (a sleeping dog must never be woken by a
    /// presence line), not-visible before resting (an
    /// empty crate is not a resting dog).
    static func classify(_ observation: String) -> DogState {
        let text = observation.lowercased()
        func has(_ words: [String]) -> Bool {
            words.contains { text.contains($0) }
        }
        if has(["bark", "whin", "howl", "pant", "scratch",
                "trembl", "drool", "chewing the", "biting the"]) {
            return .distressed
        }
        if has(["not visible", "no dog", "empty", "can't see",
                "cannot see", "out of view"]) {
            return .notVisible
        }
        if has(["sleep", "asleep", "eyes closed", "eyes shut"]) {
            return .sleeping
        }
        if has(["restless", "pacing", "circling", "standing",
                "shifting", "moving around", "awake and moving"]) {
            return .restless
        }
        if has(["resting", "lying", "laying", "curled",
                "settled", "relaxed"]) {
            return .resting
        }
        if has(["awake", "calm", "sitting", "looking"]) {
            return .awakeCalm
        }
        return .unknown
    }

    /// How long the companion stays quiet in each state
    /// before one more short line may be spoken, per
    /// cadence mode (v0.90.4; Demo retuned v0.91.1).
    /// Sleep is infinite in every mode: never wake the
    /// dog to keep it company. Not-visible is silence
    /// in Medium and Rest — an empty crate earns no
    /// voice — but Demo ignores it: Demo is for
    /// testing beside the crate, where the camera may
    /// see the operator and no dog at all, and a demo
    /// that goes silent demonstrates nothing. Demo's
    /// awake, restless, distressed, unknown, and
    /// not-visible states all earn a line about every
    /// 8 seconds; resting earns one about every 20.
    static func quietSeconds(for state: DogState,
                             mode: CadenceMode) -> TimeInterval {
        switch mode {
        case .demo:
            switch state {
            case .distressed: return 8
            case .restless: return 8
            case .awakeCalm, .unknown: return 8
            case .notVisible: return 8
            case .resting: return 20
            case .sleeping: return .infinity
            }
        case .medium:
            // The v0.89.1 field tune: v0.89.0's
            // five-to-eight-minute silences read as
            // "then nothing" — company the dog cannot
            // hear is not company. Awake earns a line
            // about every ninety seconds, resting a
            // rarer one, sleep still none.
            switch state {
            case .distressed: return 60
            case .restless: return 90
            case .awakeCalm, .unknown: return 90
            case .resting: return 240
            case .sleeping, .notVisible: return .infinity
            }
        case .rest:
            switch state {
            case .distressed: return 120
            case .restless: return 240
            case .awakeCalm, .unknown: return 480
            case .resting: return 720
            case .sleeping, .notVisible: return .infinity
            }
        }
    }

    /// The Medium cadence, for callers with no mode in
    /// hand.
    static func quietSeconds(for state: DogState) -> TimeInterval {
        quietSeconds(for: state, mode: .medium)
    }

    /// Whether a line may be spoken now: the state
    /// allows it and the mode's quiet interval has
    /// passed since the last spoken line.
    static func shouldSpeak(state: DogState,
                            mode: CadenceMode = .medium,
                            secondsSinceLastSpoke: TimeInterval) -> Bool {
        secondsSinceLastSpoke >= quietSeconds(for: state, mode: mode)
    }

    /// The greeting, the moment the session starts:
    /// a few words, then silence does the work. In
    /// Demo (v0.91.1) it is warmer and more present —
    /// sitting-beside-him energy from the first line,
    /// so a test beside the crate feels company at
    /// once, not a whisper and a wait.
    static func greetingLine(dogName: String?,
                             mode: CadenceMode = .medium) -> String {
        if mode == .demo {
            if let dogName, !dogName.isEmpty {
                return "Hi, \(dogName). Hi, sweet boy. "
                    + "I'm right here with you. "
                    + "Who's a good boy? You are."
            }
            return "Hi. Hi, sweet dog. "
                + "I'm right here with you. "
                + "Who's a good boy? You are."
        }
        if let dogName, !dogName.isEmpty {
            return "Hi, \(dogName). Rest now."
        }
        return "Hi. Good dog. Rest now."
    }

    /// The presence lines, rotated (v0.89.1: a wider
    /// rotation, gently entertaining — Glenn's field
    /// note was that the same few words over and over
    /// is not company either). Every name the operator
    /// pinned takes its turn in the templates, so Fred
    /// hears Fred, Freddy, and Frederick the way his
    /// people actually call him. No trigger words, no
    /// promises, no questions — pinned by test. These
    /// are the Medium/Rest lines, unchanged; Demo
    /// takes the richer rotation below.
    static func presenceLines(dogNames: [String],
                              mode: CadenceMode = .medium) -> [String] {
        if mode == .demo {
            return demoPresenceLines(dogNames: dogNames)
        }
        let names = dogNames.isEmpty ? [""] : dogNames
        var lines: [String] = []
        for name in names {
            if name.isEmpty {
                lines += [
                    "Good doggy. Rest.",
                    "Who's a good dog. You are.",
                    "Sweet dog. Easy now.",
                    "There's my good dog.",
                    "Easy. Easy. Good dog.",
                    "I'm right here. Rest.",
                ]
            } else {
                lines += [
                    "Good doggy, \(name).",
                    "Who's a good dog. \(name) is.",
                    "Sweet \(name). Rest.",
                    "There's my \(name).",
                    "\(name), \(name). Good dog.",
                    "Easy, \(name). Easy.",
                    "I'm right here, \(name).",
                    "Good boy, \(name). Sleepy boy.",
                ]
            }
        }
        return lines
    }

    /// The Demo presence lines (v0.91.1): mentally
    /// entertaining company, not physical play —
    /// attention and praise, sitting-beside-him
    /// energy, on the 8-second cadence. Soft
    /// rhetorical praise questions ("Who's a good
    /// boy?") are allowed here and ONLY here; Medium
    /// and Rest keep the no-questions rule. The
    /// trigger-word ban holds in every mode, Demo
    /// included — no play, walk, outside, door,
    /// leash, ball, food, or treat talk, and no
    /// promises anyone is coming. Pinned by test.
    static func demoPresenceLines(dogNames: [String]) -> [String] {
        let names = dogNames.isEmpty ? [""] : dogNames
        var lines: [String] = []
        for name in names {
            if name.isEmpty {
                lines += [
                    "Who's a good boy? You are. You are.",
                    "Who's my good dog? You are.",
                    "There's my good dog. There's my sweet dog.",
                    "Look at you. So good.",
                    "Hi, sweet dog. I'm right here with you.",
                    "Good doggy. Best doggy.",
                    "I see you, good dog.",
                    "Who's so handsome? You are.",
                    "Easy now. Just you and me.",
                    "Who's a good dog? That's you.",
                    "Rest easy. I'm beside you.",
                    "Sweet dog. Gentle dog.",
                ]
            } else {
                lines += [
                    "Who's a good boy, \(name)? You are. You are.",
                    "Who's my good boy? \(name) is.",
                    "There's my \(name). There's my good boy.",
                    "Look at you, \(name). So good.",
                    "Hi, \(name). Hi, sweet boy.",
                    "Good boy, \(name). Best boy.",
                    "\(name), \(name). I see you, good boy.",
                    "Who's so handsome? \(name) is.",
                    "Sweet \(name). I'm right here with you.",
                    "Easy now, \(name). Just you and me.",
                    "Who's a good dog? That's you, \(name).",
                    "Good doggy, \(name). Sweet doggy.",
                    "Rest easy, \(name). I'm beside you.",
                    "Soft boy, \(name). Gentle boy.",
                ]
            }
        }
        return lines
    }

    /// The soothing lines for a restless or barking
    /// dog: the same calm, a touch firmer, still few
    /// words and then quiet. Medium/Rest lines,
    /// unchanged; Demo takes the warmer set below.
    static func soothingLines(dogNames: [String],
                              mode: CadenceMode = .medium) -> [String] {
        if mode == .demo {
            return demoSoothingLines(dogNames: dogNames)
        }
        let names = dogNames.isEmpty ? [""] : dogNames
        var lines: [String] = []
        for name in names {
            if name.isEmpty {
                lines += [
                    "Shhh. Rest now.",
                    "Good dog. Settle.",
                    "I'm here. Shhh.",
                    "Easy now. Easy.",
                ]
            } else {
                lines += [
                    "Shhh, \(name). Rest now.",
                    "Good dog, \(name). Settle.",
                    "I'm here, \(name). Shhh.",
                    "Easy, \(name). Easy now.",
                ]
            }
        }
        return lines
    }

    /// The Demo soothing lines (v0.91.1): the same
    /// attention and praise as the Demo presence
    /// rotation, a touch softer for a restless dog,
    /// on Demo's 8-second cadence. Praise questions
    /// here are Demo-only, as everywhere; the
    /// trigger-word ban holds.
    static func demoSoothingLines(dogNames: [String]) -> [String] {
        let names = dogNames.isEmpty ? [""] : dogNames
        var lines: [String] = []
        for name in names {
            if name.isEmpty {
                lines += [
                    "Shhh. Who's a good boy? You are.",
                    "Easy now. I'm right here with you.",
                    "Good dog. Settle now. Shhh.",
                    "There's my good dog. Easy now.",
                    "Sweet dog. Rest easy. I'm beside you.",
                ]
            } else {
                lines += [
                    "Shhh, \(name). Who's a good boy? You are.",
                    "Easy, \(name). I'm right here with you.",
                    "Good boy, \(name). Settle now. Shhh.",
                    "There's my \(name). Easy now.",
                    "Sweet \(name). Rest easy. I'm beside you.",
                    "Shhh now. Good dog, \(name). Good dog.",
                ]
            }
        }
        return lines
    }

    /// The dog's names from the operator's pinned
    /// task (v0.89.1): the name and every nickname the
    /// pin lists — "Speak only to Fred, Freddy,
    /// Frederick — keep him calm company" — because a
    /// dog settles to the names his people use. Only
    /// explicit shapes count ("speak to …", "talk
    /// to …", "keep … company", "nicknames: …"), each
    /// name capitalized letters; a wrong guess is
    /// worse than none. The owner's own name is
    /// deliberately NOT harvested: hearing it with
    /// nobody home is likelier to wind the dog up
    /// than settle him.
    static func dogNames(fromPin pin: String) -> [String] {
        let markers = ["speak only to ", "talk only to ",
                       "speak to ", "talk to ",
                       "nicknames: ", "nickname: ", "keep "]
        let lowered = pin.lowercased()
        for marker in markers {
            guard let range = lowered.range(of: marker) else { continue }
            let rest = String(pin[range.upperBound...])
            var names: [String] = []
            for chunk in rest.split(separator: ",") {
                let words = chunk.split(whereSeparator: { !$0.isLetter })
                guard let first = words.first else { break }
                let word = String(first)
                let stopWords = ["company", "calm", "him", "her",
                                 "the", "and", "in", "while"]
                if stopWords.contains(word.lowercased()) { break }
                guard word.count >= 2,
                      let head = word.first, head.isUppercase
                else { break }
                if !names.contains(word) { names.append(word) }
                // A chunk with more words after the name
                // ("Frederick — keep him calm") ends the
                // list; a bare name chunk continues it.
                if words.count > 1 { break }
            }
            if !names.isEmpty { return names }
        }
        return []
    }

    /// The first pinned name, for the greeting and
    /// the report.
    static func dogName(fromPin pin: String) -> String? {
        dogNames(fromPin: pin).first
    }

    /// The owner's end-of-session report, composed from
    /// the logged entries alone: duration, the state
    /// timeline (changes only — a resting dog looked at
    /// ten times is one line, not ten), how many lines
    /// were spoken, and the last state seen. It says
    /// what the looks showed and no more; with no
    /// looks at all it says that plainly instead of
    /// inventing a quiet afternoon.
    static func report(dogName: String?, startedAt: Date,
                       endedAt: Date, entries: [Entry],
                       linesSpoken: Int) -> String {
        let who = dogName ?? "The dog"
        let minutes = max(1, Int(endedAt.timeIntervalSince(startedAt) / 60))
        let duration = minutes == 1 ? "1 minute" : "\(minutes) minutes"
        var lines: [String] = [
            "Dog Companion report — \(who), \(duration).",
        ]
        if entries.isEmpty {
            lines.append(
                "No camera looks ran this session, so there is no "
                + "state timeline — only the quiet company lines.")
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            var lastState: DogState?
            for entry in entries where entry.state != lastState {
                lines.append(
                    "\(formatter.string(from: entry.at)) — \(entry.state.reportWords).")
                lastState = entry.state
            }
            let slept = entries.contains { $0.state == .sleeping }
            let upset = entries.contains {
                $0.state == .distressed || $0.state == .restless
            }
            if slept && !upset {
                lines.append("\(who) slept and stayed settled.")
            } else if upset {
                lines.append(
                    "There were restless spells; each got one short "
                    + "soothing line, then quiet.")
            }
        }
        lines.append(
            linesSpoken == 0
                ? "No lines were spoken — silence the whole session."
                : "\(linesSpoken) short line\(linesSpoken == 1 ? "" : "s") "
                    + "spoken, none while sleeping.")
        return lines.joined(separator: "\n")
    }
}
