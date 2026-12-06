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
}
