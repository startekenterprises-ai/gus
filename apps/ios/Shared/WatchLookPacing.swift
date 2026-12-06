import Foundation

// On-device Watch pacing (v0.63.0) — when the phone's own
// eyes take their next look during a call.
//
// Glenn's design, as three rules this type exists to
// hold:
//   1. One look at a time — CallSession's loop never
//      starts a look while one is in flight (its flag,
//      not this type's; this type only answers WHEN).
//   2. Latest frame wins — the caller reads the capture's
//      newest frame at the moment a look starts, and this
//      schedule remembers the hash of the frame that was
//      ACTUALLY looked at, so comparisons are always
//      against the last seen scene, never a stale queue.
//   3. Trigger = scene change OR pacing — never a naive
//      fixed timer. A look is due when the current frame
//      differs enough from the last looked frame (the
//      cheap frame-diff: the capture's own average hash)
//      AND a pace gap derived from the previous look's
//      duration has passed. An unchanged scene is never
//      re-looked: there would be nothing new to say, and
//      a GUS who narrates the same room every twenty
//      seconds is worse than a quiet one. Gradual drift
//      still lands — the comparison is against the last
//      LOOKED frame, so small changes accumulate across
//      frames until they cross the threshold.
//
// Pure value logic (Foundation only) so the pin tests can
// hold it to its numbers and the call session can consult
// it without ceremony. The buffer question — how many
// frames may wait — is deliberately NOT here: the buffer
// is one frame deep by construction (the capture keeps
// only the latest), and the Advanced knob for it is a
// later build.

enum WatchLookPacing {
    /// Bits of the 64-bit average hash that must differ
    /// before a frame counts as a changed scene. The
    /// hash's own contract (WatchFrameEncoder): the same
    /// view differs in a few bits, a new subject flips
    /// many. Six sits between the two — lighting flicker
    /// and sensor noise stay under it, a person walking
    /// in crosses it.
    static let changeThresholdBits = 6

    /// The pace gap after a look, as a fraction of that
    /// look's own duration: a slow look earns a longer
    /// rest, so a struggling phone backs off instead of
    /// queueing heat behind itself, and a fast look can
    /// be followed sooner.
    static let paceFactor: TimeInterval = 0.35

    /// The pace gap's floor and ceiling — the fraction
    /// never makes the gap silly in either direction.
    static let minPaceSeconds: TimeInterval = 2
    static let maxPaceSeconds: TimeInterval = 12

    /// Hamming distance between two average hashes (hex
    /// strings, WatchFrameEncoder's shape). An unreadable
    /// hash is infinitely different — a frame we cannot
    /// compare is treated as new, never as same.
    static func hashDistance(_ a: String, _ b: String) -> Int {
        guard let x = UInt64(a, radix: 16), let y = UInt64(b, radix: 16)
        else { return Int.max }
        return (x ^ y).nonzeroBitCount
    }

    /// The rest owed after a look that took `duration`.
    static func pace(afterLookDuration duration: TimeInterval) -> TimeInterval {
        min(max(duration * paceFactor, minPaceSeconds), maxPaceSeconds)
    }

    /// The rest owed after a look, at a chosen quality
    /// (v0.66.0): the tier's own fraction and clamps.
    /// Balanced IS the spelling above — its constants are
    /// the statics on this type, so the two can never
    /// disagree about what the standard look costs.
    static func pace(afterLookDuration duration: TimeInterval,
                     quality: WatchQuality) -> TimeInterval {
        min(max(duration * quality.paceFactor, quality.minPaceSeconds),
            quality.maxPaceSeconds)
    }
}

/// How carefully the phone's eyes look during an
/// on-device Watch call (v0.66.0, Glenn's ask after the
/// first field test: the looks work, and they're a tad
/// slow). Three tiers trading speed for detail on the
/// three levers that actually cost time:
///
///   1. The frame's size — image tokens dominate a
///      look's cost, so the cap on the frame's long edge
///      is the big lever.
///   2. The observation prompt's ask — a shorter answer
///      is fewer tokens to decode.
///   3. The pace between looks — how soon the next look
///      may start after one ends.
///
/// Balanced is exactly the behavior Watch shipped with
/// in v0.63.0 (768-pixel frames, the brief prompt, the
/// 0.35 pace) and is the default. The change threshold
/// is NOT a lever here: the average hash is computed on
/// the frame before any downscale, so what counts as a
/// changed scene means the same thing at every tier —
/// six bits, always. Everything else about a look is
/// frozen across tiers: one at a time, newest frame
/// wins, no queue, a held turn outranks the observation,
/// frames never saved, looks only into a listening call.
enum WatchQuality: String, CaseIterable, Identifiable {
    case quick
    case balanced
    case detailed

    var id: String { rawValue }

    /// The persisted pick (UserDefaults, the gus.*
    /// namespace, the VisionSettings shape). An absent
    /// or unreadable value is Balanced — the shipped
    /// behavior is the fallback, never a surprise tier.
    static let defaultsKey = "gus.watch.quality"

    static var current: WatchQuality {
        get {
            WatchQuality(
                rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? ""
            ) ?? .balanced
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    /// The segmented control's word for the tier.
    var displayName: String {
        switch self {
        case .quick: return "Quick"
        case .balanced: return "Balanced"
        case .detailed: return "Detailed"
        }
    }

    /// Lever 1: the cap on the frame's long edge handed
    /// to the vision engine. Balanced's 768 is the cap
    /// the engine shipped with (LlamaVisionEngine
    /// .maxLongEdge); Quick's smaller frame is roughly a
    /// third of its image tokens, Detailed's larger one
    /// not quite double.
    var frameMaxLongEdge: CGFloat {
        switch self {
        case .quick: return 448
        case .balanced: return 768
        case .detailed: return 1024
        }
    }

    /// Lever 2: what the look asks for. Balanced's line
    /// is byte-identical to the prompt Watch (and chat)
    /// shipped with — the standard look must not drift.
    var observationPrompt: String {
        switch self {
        case .quick:
            return "Name the main thing you see in this photo in one short phrase."
        case .balanced:
            return "Describe what you see in this photo, briefly."
        case .detailed:
            return "Describe what you see in this photo in a few sentences — the main subjects, what they are doing, and anything notable in the scene."
        }
    }

    /// Lever 3: the pace fraction — the rest after a
    /// look, as a fraction of that look's duration.
    /// Quick rests more (its point is a lighter
    /// presence, not a faster narrator); Detailed rests
    /// less, so a changing scene is picked up sooner.
    var paceFactor: TimeInterval {
        switch self {
        case .quick: return 0.6
        case .balanced: return 0.35
        case .detailed: return 0.2
        }
    }

    /// The pace gap's floor at this tier.
    var minPaceSeconds: TimeInterval {
        switch self {
        case .quick: return 4
        case .balanced: return 2
        case .detailed: return 1
        }
    }

    /// The pace gap's ceiling at this tier.
    var maxPaceSeconds: TimeInterval {
        switch self {
        case .quick: return 20
        case .balanced: return 12
        case .detailed: return 8
        }
    }
}

/// One Watch session's look schedule: what was last
/// looked at, when that look ended, and how long it
/// took. Reset when Watch starts and when the camera
/// flips — a new camera's scene owes a first look, not a
/// comparison against the other lens's room.
struct WatchLookSchedule {
    private(set) var lastLookedHash: String?
    private(set) var lastLookEndedAt: Date?
    private(set) var lastLookDuration: TimeInterval = 0

    mutating func reset() {
        lastLookedHash = nil
        lastLookEndedAt = nil
        lastLookDuration = 0
    }

    mutating func noteLookFinished(hash: String, endedAt: Date, duration: TimeInterval) {
        lastLookedHash = hash
        lastLookEndedAt = endedAt
        lastLookDuration = duration
    }

    /// Is a look at a frame with this hash due now? The
    /// first frame of a session is always due (GUS opens
    /// its eyes and looks); after that, change AND pace
    /// must both say yes.
    func lookDue(now: Date, frameHash: String) -> Bool {
        guard let lastHash = lastLookedHash, let ended = lastLookEndedAt
        else { return true }
        guard WatchLookPacing.hashDistance(frameHash, lastHash)
                >= WatchLookPacing.changeThresholdBits
        else { return false }
        return now >= ended.addingTimeInterval(
            WatchLookPacing.pace(afterLookDuration: lastLookDuration))
    }

    /// The same question at a chosen quality (v0.66.0):
    /// identical gates — the first frame is always due,
    /// the change threshold is the same six bits at every
    /// tier — with the tier's own pace standing in for
    /// the standard one.
    func lookDue(now: Date, frameHash: String, quality: WatchQuality) -> Bool {
        guard let lastHash = lastLookedHash, let ended = lastLookEndedAt
        else { return true }
        guard WatchLookPacing.hashDistance(frameHash, lastHash)
                >= WatchLookPacing.changeThresholdBits
        else { return false }
        return now >= ended.addingTimeInterval(
            WatchLookPacing.pace(afterLookDuration: lastLookDuration,
                                 quality: quality))
    }
}
