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
///
/// v0.70.0 (the avatar panel round, 9 of 9 seats): the
/// grapheme timeline below is no longer the best rung.
/// Kokoro's synthesis result carries the model's own
/// phoneme timeline — the phoneme string, token ids, and
/// predicted per-token durations — and the section at the
/// foot of this file lays THOSE against the duration
/// when the engine hands them up. The grapheme scan
/// remains, as the fallback it always honestly was.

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
        var laid: [Segment] = []
        var cursor = 0.0
        for (index, unit) in units.enumerated() {
            let end = index == units.count - 1
                ? duration
                : cursor + duration * unit.weight / totalWeight
            laid.append(Segment(viseme: unit.viseme, start: cursor, end: end))
            cursor = end
        }
        return laid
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

    /// The flicker guard (v0.73.0, the avatar panel's
    /// binding condition for the mouth-patch player): a
    /// timeline in which no shape holds for less than
    /// `minHold` seconds. A segment shorter than the hold
    /// is merged into its longer neighbor — the neighbor's
    /// shape absorbs the short segment's span — repeating
    /// until every remaining segment clears the hold or
    /// one segment is all that is left. Adjacent segments
    /// left sharing a shape coalesce. The first segment's
    /// start and the last segment's end are preserved, so
    /// the held timeline covers exactly the span the raw
    /// one did. The ellipse path keeps reading the raw
    /// timeline; only the patch player reads this one —
    /// a swapped still tolerates no strobing, where the
    /// ellipse's smoother ironed it out on its own.
    static func heldSegments(_ segments: [Segment], minHold: Double) -> [Segment] {
        guard segments.count > 1, minHold > 0 else { return segments }
        var held = segments
        while held.count > 1 {
            var shortest: Int?
            for (index, segment) in held.enumerated()
            where segment.end - segment.start < minHold {
                if let current = shortest,
                   held[current].end - held[current].start
                    <= segment.end - segment.start {
                    continue
                }
                shortest = index
            }
            guard let index = shortest else { break }
            // The longer neighbor absorbs the short
            // segment's span; an edge segment has only
            // the one neighbor.
            if index == 0 {
                held[1] = Segment(
                    viseme: held[1].viseme,
                    start: held[0].start, end: held[1].end)
                held.remove(at: 0)
            } else if index == held.count - 1 {
                held[index - 1] = Segment(
                    viseme: held[index - 1].viseme,
                    start: held[index - 1].start, end: held[index].end)
                held.remove(at: index)
            } else {
                let left = held[index - 1]
                let right = held[index + 1]
                if left.end - left.start >= right.end - right.start {
                    held[index - 1] = Segment(
                        viseme: left.viseme,
                        start: left.start, end: held[index].end)
                } else {
                    held[index + 1] = Segment(
                        viseme: right.viseme,
                        start: held[index].start, end: right.end)
                }
                held.remove(at: index)
            }
            // Coalesce any equal neighbors the merge made.
            var merged: [Segment] = []
            for segment in held {
                if let last = merged.last, last.viseme == segment.viseme {
                    merged[merged.count - 1] = Segment(
                        viseme: last.viseme, start: last.start, end: segment.end)
                } else {
                    merged.append(segment)
                }
            }
            held = merged
        }
        return held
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

    // MARK: - The phoneme timeline (v0.70.0)

    /// The panel round's timing fix, landed on evidence:
    /// the grapheme scan above was an ESTIMATE of the
    /// speech — letters guessed into shapes. But Kokoro's
    /// own synthesis result carries the REAL timeline: the
    /// exact IPA phoneme string the chain spoke, the token
    /// ids it encoded to, and the model's predicted
    /// duration for every token, in acoustic frames — the
    /// very durations the vocoder consumed. FluidAudio's
    /// KokoroAneSynthesisResult exposes all three
    /// (phonemes / inputIds / predictedDurations), and
    /// KokoroRuntime hands them up with the samples. This
    /// section lays those frames against the utterance's
    /// real duration (samples ÷ sample rate, counted by
    /// the speech engine as before): seconds per frame is
    /// the duration divided by the frames' total, so the
    /// timeline self-calibrates — no hop size is assumed,
    /// and the shapes land when the sounds actually do.
    ///
    /// Alignment is positional and checked, never hoped:
    /// token ids walk in order; id 0 is BOS/EOS (Kokoro's
    /// vocab gives no real phoneme id 0), each other token
    /// consumes the next phoneme scalar. If the counts do
    /// not reconcile exactly — a chunked synthesis, an
    /// out-of-vocab drop — the frames are not trusted
    /// piecemeal and the SAME phoneme sequence is laid out
    /// by class weights across the duration instead
    /// (segments(phonemes:duration:)). And if there is no
    /// phoneme data at all, the caller keeps the grapheme
    /// timeline above: the ladder is real frames → phoneme
    /// weights → graphemes → the amplitude flap, honest at
    /// every rung.

    /// One phoneme's mouth. The map is by sound class,
    /// over the IPA scalars Misaki (Kokoro's G2P) emits:
    /// silence and punctuation rest; the bilabials press
    /// shut; the open vowels drop the jaw; the front
    /// vowels spread; the back vowels and W round; F/V
    /// draw to the teeth; everything else — the remaining
    /// consonants and the schwas — is the small neutral
    /// opening.
    static func viseme(forPhoneme scalar: Unicode.Scalar) -> Viseme {
        switch scalar {
        case "p", "b", "m":
            return .closed
        case "a", "æ", "ɑ", "ʌ":
            return .open
        case "i", "ɪ", "e", "ɛ":
            return .wide
        case "o", "ɔ", "u", "ʊ", "w":
            return .round
        case "f", "v":
            return .teeth
        case " ", ".", ",", "!", "?", ";", ":", "…",
             "'", "’", "\"", "“", "”", "(", ")", "-", "–", "—", "/":
            return .rest
        default:
            return .small
        }
    }

    /// A phoneme MODIFIER: a stress mark, a length mark,
    /// or a combining diacritic. Modifiers are their own
    /// tokens in Kokoro's string, with their own predicted
    /// frames — but they are not sounds of their own; the
    /// mouth holds the shape of the sound they modify.
    static func isPhonemeModifier(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x02C8, 0x02CC, 0x02D0: // ˈ ˌ ː
            return true
        case 0x0300...0x036F: // combining diacriticals (nasal tilde & friends)
            return true
        default:
            return false
        }
    }

    /// The sentence's viseme timeline from Kokoro's own
    /// phonemes and predicted token frames, laid against
    /// the utterance's real `duration`. Empty when there
    /// is nothing to time (no duration, no tokens, no
    /// frames) — the caller's cue to fall back a rung.
    static func segments(
        phonemes: String,
        inputIds: [Int32],
        tokenFrames: [Int32],
        duration: Double
    ) -> [Segment] {
        guard duration > 0,
              inputIds.count == tokenFrames.count,
              !inputIds.isEmpty
        else { return [] }
        let totalFrames = tokenFrames.reduce(0, +)
        guard totalFrames > 0 else { return [] }
        let scalars = Array(phonemes.unicodeScalars)
        // The checked walk: BOS/EOS (id 0) rest with their
        // real frames; every other token consumes one
        // phoneme scalar, in order. A modifier inherits
        // the shape in force. Any count that fails to
        // reconcile sends the whole sequence to the
        // weighted layout rather than trusting a shifted
        // alignment.
        var units: [(viseme: Viseme, frames: Int32)] = []
        var scalarIndex = 0
        var inForce: Viseme = .rest
        for (index, id) in inputIds.enumerated() {
            let frames = tokenFrames[index]
            if id == 0 {
                units.append((viseme: .rest, frames: frames))
                inForce = .rest
                continue
            }
            guard scalarIndex < scalars.count else {
                return segments(phonemes: phonemes, duration: duration)
            }
            let scalar = scalars[scalarIndex]
            scalarIndex += 1
            if isPhonemeModifier(scalar) {
                units.append((viseme: inForce, frames: frames))
            } else {
                let shape = viseme(forPhoneme: scalar)
                units.append((viseme: shape, frames: frames))
                inForce = shape
            }
        }
        guard scalarIndex == scalars.count else {
            return segments(phonemes: phonemes, duration: duration)
        }
        // Lay the frames out: seconds per frame from the
        // REAL duration, consecutive equal shapes merged,
        // and the last segment ending exactly on the
        // duration, as the grapheme timeline promises.
        let secondsPerFrame = duration / Double(totalFrames)
        var laid: [Segment] = []
        var cursor = 0.0
        for unit in units where unit.frames > 0 {
            let end = cursor + Double(unit.frames) * secondsPerFrame
            if let last = laid.last, last.viseme == unit.viseme {
                laid[laid.count - 1] = Segment(
                    viseme: last.viseme, start: last.start, end: end)
            } else {
                laid.append(Segment(viseme: unit.viseme, start: cursor, end: end))
            }
            cursor = end
        }
        if let last = laid.last {
            laid[laid.count - 1] = Segment(
                viseme: last.viseme, start: last.start, end: duration)
        }
        return laid
    }

    /// The same phoneme sequence laid out by class
    /// weights when the model's frames cannot be aligned
    /// to it: the sounds are still Kokoro's real phonemes
    /// (never letters), only their lengths are estimated.
    static func segments(phonemes: String, duration: Double) -> [Segment] {
        guard duration > 0 else { return [] }
        var units: [Unit] = []
        var inForce: Viseme = .rest
        for scalar in phonemes.unicodeScalars {
            if isPhonemeModifier(scalar) {
                units.append(Unit(viseme: inForce, weight: 0.3))
                continue
            }
            let shape = viseme(forPhoneme: scalar)
            units.append(Unit(viseme: shape, weight: phonemeWeight(for: shape)))
            inForce = shape
        }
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

    /// Spoken-length classes for the weighted layout —
    /// the grapheme scan's weights, carried to the sound
    /// classes they always described.
    private static func phonemeWeight(for viseme: Viseme) -> Double {
        switch viseme {
        case .rest: return 1.0
        case .closed: return 0.8
        case .open: return 1.3
        case .wide: return 1.1
        case .round: return 1.2
        case .teeth: return 0.9
        case .small: return 0.8
        }
    }
}
