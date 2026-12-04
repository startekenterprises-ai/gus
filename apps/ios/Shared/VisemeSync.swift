import Foundation

/// Viseme mouth sync (v0.54.0 — the product roadmap's
/// "Mouth sync" item, Glenn's 2026-11-26 requirement: as
/// close to the actual speech as possible, in real time,
/// WITHOUT performance overhead or lag).
///
/// Through v0.53.0 the call screen's mouth was an amplitude
/// lip-flap: one ellipse whose height followed the RMS of
/// the sentence Kokoro was playing. On a hyper-realistic
/// face, open/close-by-loudness reads fake — the mouth
/// never closes on a B, never rounds on an O. This file is
/// the step up the roadmap named: mouth SHAPES (visemes)
/// driven off the playback clock.
///
/// The timing needs no inference and no audio analysis.
/// Kokoro synthesizes ahead of playback, so when a sentence
/// starts playing the app already holds its exact text
/// (SpeechEngine.onUtteranceChange) and its exact duration
/// (samples ÷ sample rate). What remains is arithmetic:
/// estimate each sound's share of the sentence from the
/// text — a grapheme-to-viseme pass with per-class duration
/// weights — and lay the shapes end to end across the
/// duration. The estimate is computed ONCE per sentence, on
/// the main actor, at playback start; the view then reads
/// the shape for the current instant off the playback clock.
/// Nothing is added to the audio path — no per-frame work,
/// nothing on the render thread, nothing the call waits on.
/// Glenn's hard rule stands: if the face ever threatens
/// the call, the face goes, not the call.
///
/// Where no sentence is known (Core mode, whose speech the
/// phone does not synthesize), there are no segments and
/// the face keeps the amplitude flap it already had — the
/// viseme path is an addition, never a gate on the old one.
///
/// Everything here is a pure function of (text, duration),
/// so the suite pins the mapping and the timing math
/// directly (test/unit/ios-viseme-mouth.test.ts).

/// One mouth shape. The set is deliberately small — the
/// shapes a still portrait's mouth patch can actually
/// draw: an ellipse that varies in width, openness, and
/// nothing else.
enum Viseme: Equatable {
    /// Lips together and settled — silence, and the shape
    /// every lookup outside the sentence lands on.
    case rest
    /// B / P / M — lips pressed shut mid-speech.
    case closed
    /// A — jaw dropped, the widest open shape.
    case open
    /// E / I — lips spread wide, modest opening.
    case wide
    /// O / U / W — lips rounded to a small circle.
    case round
    /// F / V — lower lip drawn to the upper teeth: a
    /// narrow, barely-open slit.
    case teeth
    /// The remaining consonants (D / T / N / S / Z / R /
    /// L / TH and friends) — a small neutral opening.
    case small

    /// The patch geometry for this shape, relative to the
    /// face's calibrated mouth: widthFactor multiplies the
    /// mouth's measured width; openFactor is the fraction
    /// of the mouth's full vertical travel (the same travel
    /// the amplitude flap used, so a fully open viseme and
    /// a full-volume flap open the mouth the same amount).
    var shape: (widthFactor: Double, openFactor: Double) {
        switch self {
        case .rest: return (1.0, 0.0)
        case .closed: return (1.0, 0.03)
        case .open: return (0.92, 1.0)
        case .wide: return (1.12, 0.42)
        case .round: return (0.52, 0.58)
        case .teeth: return (0.95, 0.2)
        case .small: return (0.88, 0.3)
        }
    }
}

enum VisemeSync {
    /// One timed mouth shape: the viseme the mouth holds
    /// from `start` to `end`, in seconds from the start of
    /// the sentence's playback.
    struct Segment: Equatable {
        let viseme: Viseme
        let start: Double
        let end: Double
    }

    /// One scanned unit of the text: the viseme it sounds
    /// like and its relative duration weight. Weights are
    /// rough spoken-length classes, not measurements —
    /// vowels carry, lip closures are quick, pauses are
    /// real time the mouth spends at rest.
    private struct Unit {
        let viseme: Viseme
        let weight: Double
    }

    /// The sentence's viseme timeline: segments laid end to
    /// end across `duration`, in order, covering it exactly
    /// (the last segment ends at `duration`). Empty when
    /// there is nothing to time — no text, no duration, or
    /// a sentence with no sounding characters at all.
    static func segments(for text: String, duration: Double) -> [Segment] {
        guard duration > 0 else { return [] }
        let units = scan(text)
        let totalWeight = units.reduce(0) { $0 + $1.weight }
        guard totalWeight > 0 else { return [] }
        var segments: [Segment] = []
        var cursor = 0.0
        for (index, unit) in units.enumerated() {
            let end = index == units.count - 1
                ? duration
                : cursor + duration * unit.weight / totalWeight
            segments.append(Segment(viseme: unit.viseme, start: cursor, end: end))
            cursor = end
        }
        return segments
    }

    /// The viseme in force at `time` seconds into the
    /// sentence. Before the start and after the end the
    /// mouth is at rest; an empty timeline is rest at every
    /// instant (the caller's cue to use the amplitude flap).
    static func viseme(at time: Double, in segments: [Segment]) -> Viseme {
        guard time >= 0 else { return .rest }
        for segment in segments where time < segment.end {
            return segment.viseme
        }
        return .rest
    }

    /// The grapheme-to-viseme scan. Letters are read as the
    /// sounds they most often make in plain English speech;
    /// the digraphs that change the mouth (sh, ch, th, ph)
    /// are read as one sound. Anything that makes no sound
    /// — spaces, punctuation — is a rest, weighted by how
    /// long a speaker actually pauses on it: a comma is a
    /// beat, a sentence end is a longer one.
    private static func scan(_ text: String) -> [Unit] {
        let chars = Array(text.lowercased())
        var units: [Unit] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if let n = next {
                switch (c, n) {
                case ("s", "h"), ("c", "h"):
                    units.append(Unit(viseme: .round, weight: 1.1))
                    i += 2
                    continue
                case ("t", "h"):
                    units.append(Unit(viseme: .small, weight: 1.0))
                    i += 2
                    continue
                case ("p", "h"):
                    units.append(Unit(viseme: .teeth, weight: 0.9))
                    i += 2
                    continue
                default:
                    break
                }
            }
            switch c {
            case "b", "p", "m":
                units.append(Unit(viseme: .closed, weight: 0.8))
            case "f", "v":
                units.append(Unit(viseme: .teeth, weight: 0.9))
            case "o", "u", "w":
                units.append(Unit(viseme: .round, weight: 1.2))
            case "a":
                units.append(Unit(viseme: .open, weight: 1.3))
            case "e", "i", "y":
                units.append(Unit(viseme: .wide, weight: 1.1))
            case "d", "t", "n", "s", "z", "r", "l", "c", "k", "g", "x", "j", "h", "q":
                units.append(Unit(viseme: .small, weight: 0.8))
            case " ":
                units.append(Unit(viseme: .rest, weight: 0.6))
            case ",", ";", ":":
                units.append(Unit(viseme: .rest, weight: 1.0))
            case ".", "!", "?", "…":
                units.append(Unit(viseme: .rest, weight: 1.6))
            default:
                // Digits, quotes, dashes, emoji: no mouth of
                // their own — a short rest, so a spelled-out
                // oddity never stretches the timeline.
                units.append(Unit(viseme: .rest, weight: 0.4))
            }
            i += 1
        }
        return units
    }
}
