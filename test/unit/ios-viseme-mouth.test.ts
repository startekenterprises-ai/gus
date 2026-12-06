/**
 * v0.54.0 (product roadmap, "Mouth sync"): the viseme
 * mouth pins.
 *
 * What is pinned here:
 *  - VisemeSync's shape table and grapheme mapping exist
 *    in the Swift exactly as designed (lips pressed for
 *    B/P/M, rounded for O/U/W, open for A, the digraphs
 *    sh/ch/th/ph read as single sounds, punctuation as
 *    weighted rests).
 *  - The timing math, exercised through a reference
 *    implementation of the documented algorithm: segments
 *    cover the sentence's duration contiguously and end
 *    exactly on it, boundaries fall at the weight-proportional
 *    instants, and lookups outside the sentence are rest.
 *  - The wiring: the SpeechEngine protocol names the
 *    sentence (onUtteranceChange), the Kokoro engine fires
 *    it from speak() with the counted duration, the session
 *    lays the timeline, and the call screen reads shapes
 *    off the playback clock.
 *  - The hard constraints: KokoroPlayer (the audio path)
 *    never hears about visemes, and MouthFlap remains
 *    `private final class MouthFlap: ObservableObject`.
 *  - The Devil's re-shot portrait: the level-head art is
 *    what ships (a real PNG behind the .b64 master) and
 *    PersonaFace carries the measured calibration for it.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const visemeSync = read("apps/ios/Shared/VisemeSync.swift");
const speechEngine = read("apps/ios/Shared/SpeechEngine.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");
const kokoroTTS = read("apps/ios/Shared/KokoroTTS.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");

test("viseme: the shape table — pressed, rounded, open mouths", () => {
  assert.ok(visemeSync.includes("enum Viseme: Equatable"));
  assert.ok(visemeSync.includes("case .rest: return (1.0, 0.0)"));
  assert.ok(visemeSync.includes("case .closed: return (1.0, 0.03)"));
  assert.ok(visemeSync.includes("case .open: return (0.92, 1.0)"));
  assert.ok(visemeSync.includes("case .wide: return (1.12, 0.42)"));
  assert.ok(visemeSync.includes("case .round: return (0.52, 0.58)"));
  assert.ok(visemeSync.includes("case .teeth: return (0.95, 0.2)"));
  assert.ok(visemeSync.includes("case .small: return (0.88, 0.3)"));
});

test("viseme: the grapheme mapping — letters and digraphs to shapes", () => {
  assert.ok(visemeSync.includes('case "b", "p", "m":'));
  assert.ok(visemeSync.includes("Unit(viseme: .closed, weight: 0.8)"));
  assert.ok(visemeSync.includes('case "f", "v":'));
  assert.ok(visemeSync.includes('case "o", "u", "w":'));
  assert.ok(visemeSync.includes("Unit(viseme: .round, weight: 1.2)"));
  assert.ok(visemeSync.includes('case "a":'));
  assert.ok(visemeSync.includes("Unit(viseme: .open, weight: 1.3)"));
  assert.ok(visemeSync.includes('case "e", "i", "y":'));
  // The digraphs are read as ONE sound, before single letters.
  assert.ok(visemeSync.includes('case ("s", "h"), ("c", "h"):'));
  assert.ok(visemeSync.includes('case ("t", "h"):'));
  assert.ok(visemeSync.includes('case ("p", "h"):'));
  // Pauses are real time: a sentence end rests longer than a comma.
  assert.ok(visemeSync.includes('case ".", "!", "?", "…":'));
  assert.ok(visemeSync.includes("Unit(viseme: .rest, weight: 1.6)"));
  assert.ok(visemeSync.includes("Unit(viseme: .rest, weight: 1.0)"));
});

// A reference implementation of the documented algorithm
// (VisemeSync.scan + segments), so the timing properties
// are exercised, not just described.
type V = "rest" | "closed" | "open" | "wide" | "round" | "teeth" | "small";
function scan(text: string): { viseme: V; weight: number }[] {
  const chars = [...text.toLowerCase()];
  const units: { viseme: V; weight: number }[] = [];
  let i = 0;
  while (i < chars.length) {
    const c = chars[i];
    const n = chars[i + 1];
    if (n !== undefined) {
      if ((c === "s" && n === "h") || (c === "c" && n === "h")) {
        units.push({ viseme: "round", weight: 1.1 });
        i += 2;
        continue;
      }
      if (c === "t" && n === "h") {
        units.push({ viseme: "small", weight: 1.0 });
        i += 2;
        continue;
      }
      if (c === "p" && n === "h") {
        units.push({ viseme: "teeth", weight: 0.9 });
        i += 2;
        continue;
      }
    }
    if ("bpm".includes(c)) units.push({ viseme: "closed", weight: 0.8 });
    else if ("fv".includes(c)) units.push({ viseme: "teeth", weight: 0.9 });
    else if ("ouw".includes(c)) units.push({ viseme: "round", weight: 1.2 });
    else if (c === "a") units.push({ viseme: "open", weight: 1.3 });
    else if ("eiy".includes(c)) units.push({ viseme: "wide", weight: 1.1 });
    else if ("dtnszrlckgxjhq".includes(c)) units.push({ viseme: "small", weight: 0.8 });
    else if (c === " ") units.push({ viseme: "rest", weight: 0.6 });
    else if (",;:".includes(c)) units.push({ viseme: "rest", weight: 1.0 });
    else if (".!?…".includes(c)) units.push({ viseme: "rest", weight: 1.6 });
    else units.push({ viseme: "rest", weight: 0.4 });
    i += 1;
  }
  return units;
}
function segments(text: string, duration: number) {
  if (duration <= 0) return [];
  const units = scan(text);
  const total = units.reduce((a, u) => a + u.weight, 0);
  if (total <= 0) return [];
  const out: { viseme: V; start: number; end: number }[] = [];
  let cursor = 0;
  units.forEach((u, idx) => {
    const end = idx === units.length - 1 ? duration : cursor + (duration * u.weight) / total;
    out.push({ viseme: u.viseme, start: cursor, end });
    cursor = end;
  });
  return out;
}
function visemeAt(time: number, segs: { viseme: V; start: number; end: number }[]): V {
  if (time < 0) return "rest";
  for (const s of segs) if (time < s.end) return s.viseme;
  return "rest";
}

test("viseme timing: segments cover the duration, boundaries at the weights", () => {
  // "Bob": closed 0.8, round 1.2, closed 0.8 — total 2.8,
  // so a 2.8 s sentence cuts at exactly 0.8 and 2.0.
  const segs = segments("Bob", 2.8);
  assert.deepEqual(
    segs.map((s) => s.viseme),
    ["closed", "round", "closed"],
  );
  assert.equal(segs[0].start, 0);
  assert.ok(Math.abs(segs[0].end - 0.8) < 1e-9);
  assert.ok(Math.abs(segs[1].end - 2.0) < 1e-9);
  assert.equal(segs[2].end, 2.8, "the last segment ends exactly on the duration");
  // Contiguity on a real sentence, at an unround duration.
  const real = segments("Well, hello there — sit down.", 3.7);
  assert.equal(real[0].start, 0);
  assert.equal(real[real.length - 1].end, 3.7);
  for (let k = 1; k < real.length; k++) {
    assert.equal(real[k].start, real[k - 1].end, "no gaps, no overlaps");
  }
});

test("viseme timing: digraphs are one sound; lookups outside are rest", () => {
  assert.deepEqual(
    scan("fish").map((u) => u.viseme),
    ["teeth", "wide", "round"],
    "sh scans as a single rounded sound, not s + h",
  );
  assert.deepEqual(
    scan("the").map((u) => u.viseme),
    ["small", "wide"],
  );
  const segs = segments("Bob", 2.8);
  assert.equal(visemeAt(-0.1, segs), "rest");
  assert.equal(visemeAt(0.4, segs), "closed");
  assert.equal(visemeAt(1.4, segs), "round");
  assert.equal(visemeAt(2.8, segs), "rest");
  assert.equal(visemeAt(0.5, []), "rest", "no timeline: rest (the flap's cue)");
  assert.deepEqual(segments("", 2.0), []);
  assert.deepEqual(segments("hello", 0), []);
});

test("viseme wiring: the engine names the sentence, the session times it", () => {
  assert.ok(
    speechEngine.includes("var onUtteranceChange: ((String, Double, KokoroSpeechTimeline?) -> Void)? { get set }"),
    "the protocol carries the utterance seam (v0.70.0: the phoneme timeline rides along)",
  );
  assert.ok(
    speechEngine.includes("Double(speech.samples.count) / speech.sampleRate"),
    "the duration is counted from the samples, never measured",
  );
  assert.ok(speechEngine.includes("self.onUtteranceChange?(text, utteranceDuration, speech.timeline)"));
  assert.ok(
    callSession.includes("speaker.onUtteranceChange = {"),
    "the session wires the seam beside onLevelChange",
  );
  assert.ok(
    callSession.includes("utteranceVisemes = VisemeSync.segments(for: text, duration: duration)"),
    "the timeline is computed once per sentence, in the session",
  );
  assert.ok(callSession.includes("@Published private(set) var utteranceVisemes"));
  assert.ok(callSession.includes("@Published private(set) var utteranceStartedAt"));
});

test("viseme wiring: the face reads shapes off the playback clock", () => {
  assert.ok(callView.includes("visemes: call.utteranceVisemes"));
  assert.ok(callView.includes("utteranceStart: call.utteranceStartedAt"));
  assert.ok(callView.includes("VisemeSync.viseme(at: elapsed, in: visemes)"));
  assert.ok(
    callView.includes("width: s * resolved.mouthWidth * target.width"),
    "the patch takes the viseme's width as well as its openness (v0.70.0: at the resolved geometry)",
  );
  assert.ok(
    callView.includes("return (CGFloat(level), 1.0)"),
    "with no sentence known, the target is the amplitude flap, unchanged",
  );
});

test("viseme constraints: the audio path never hears about it; MouthFlap stands", () => {
  assert.ok(
    !kokoroTTS.includes("VisemeSync") && !kokoroTTS.includes("onUtteranceChange"),
    "KokoroPlayer and the runtime carry no viseme work — zero added work on the audio path",
  );
  assert.ok(
    callView.includes("private final class MouthFlap: ObservableObject"),
    "MouthFlap remains exactly the class the conformance pin guards",
  );
  assert.ok(
    callView.includes("flap.advance(toward: speaking ? target.open : 0)"),
    "the smoother still stands between the target and the patch",
  );
});

test("devil portrait: the level head ships, with its measured calibration", () => {
  const b64 = read(
    "apps/ios/App/Assets.xcassets/AvatarDevil.imageset/AvatarDevil.png.b64",
  );
  const png = Buffer.from(b64, "base64");
  assert.ok(png.length > 500_000, "a full portrait behind the master");
  assert.deepEqual(
    [...png.subarray(0, 4)],
    [0x89, 0x50, 0x4e, 0x47],
    "the master decodes to a PNG",
  );
  assert.ok(localBrain.includes("cropOriginX: 0.164, cropOriginY: 0.105, cropSide: 0.66"));
  assert.ok(
    localBrain.includes("mouthCenterX: 0.50, mouthCenterY: 0.80, mouthWidth: 0.314"),
    "the measured mouth (center 0.494/0.633, corners level at 0.614/0.618) in crop space",
  );
});
