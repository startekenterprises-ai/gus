/**
 * v0.70.0 (avatar panel round, 2026-12-06 — 9 of 9 seats):
 * the avatar liveness pins.
 *
 * What is pinned here:
 *  - Placement: FaceLandmarks derives a portrait's mouth
 *    and eyes with Apple Vision (VNDetectFaceLandmarksRequest),
 *    caches the verdict per portrait (gus.faceGeometry.v1),
 *    and the resolver converts full-art fractions into the
 *    crop window with the v0.32.0 formula — (value − origin)
 *    ÷ side — with the measured PersonaFace record as the
 *    fallback while no verdict exists.
 *  - The gate: FaceLandmarkDeriver.assess, exercised through
 *    a reference implementation — a landmark set is placed
 *    only when it agrees on a confident, roughly frontal
 *    face (pose bounds, lip-point count, sane mouth width,
 *    mouth inside the face's lower half and below the eye
 *    line). A gated verdict forbids the mouth in CallView
 *    outright: the patch is drawn only inside
 *    `if resolved.mouthAllowed`.
 *  - Timing: the phoneme timeline — Kokoro's own result
 *    (phonemes / inputIds / predictedDurations) rides
 *    KokoroRuntime → SpeechEngine → CallSession, and
 *    VisemeSync lays the model's frames against the real
 *    duration, exercised through a reference implementation:
 *    BOS/EOS rest with their real frames, modifiers inherit
 *    the shape in force, consecutive shapes merge, an
 *    alignment that fails to reconcile falls back to the
 *    weighted layout of the same phoneme sequence.
 *  - The phoneme→viseme map: bilabials closed, open vowels
 *    open, back vowels and W rounded, F/V teeth, front
 *    vowels wide, silence and punctuation rest.
 *  - The garnish: BlinkSync's irregular cadence (a pure
 *    function — closure is 1 mid-blink, 0 in the gaps, and
 *    the loop wraps), the sway, and Reduce Motion stilling
 *    blink, sway, and breathing at the view.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const faceLandmarks = read("apps/ios/Shared/FaceLandmarks.swift");
const visemeSync = read("apps/ios/Shared/VisemeSync.swift");
const speechEngine = read("apps/ios/Shared/SpeechEngine.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");
const kokoroTTS = read("apps/ios/Shared/KokoroTTS.swift");

// ----------------------------------------------------------------
// Text pins — placement, the gate, the store
// ----------------------------------------------------------------

test("landmarks: the Vision pass, the cache, and the resolver exist as designed", () => {
  assert.ok(faceLandmarks.includes("VNDetectFaceLandmarksRequest"));
  assert.ok(faceLandmarks.includes('static let defaultsKey = "gus.faceGeometry.v1"'));
  assert.ok(faceLandmarks.includes("func ensureDerived(for face: PersonaFace)"));
  assert.ok(faceLandmarks.includes("static func assess("));
  assert.ok(faceLandmarks.includes("static func derive(from image: CGImage) -> FaceGeometry?"));
  // The resolver converts with the v0.32.0 formula.
  assert.ok(faceLandmarks.includes("x: (point.x - face.cropOriginX) / face.cropSide"));
  assert.ok(faceLandmarks.includes("mouthWidth: derived.mouthWidth / face.cropSide"));
  // A gated verdict forbids the mouth; no verdict leaves
  // the measured record standing.
  assert.ok(faceLandmarks.includes("guard derived.mouthPlaced else {"));
  assert.ok(faceLandmarks.includes("mouthAllowed: false"));
});

test("landmarks: the gate's bounds are the documented ones", () => {
  assert.ok(faceLandmarks.includes("if let yaw, abs(yaw) > 0.45 { return .gated }"));
  assert.ok(faceLandmarks.includes("if let roll, abs(roll) > 0.5 { return .gated }"));
  assert.ok(faceLandmarks.includes("guard outerLips.count >= 12 else { return .gated }"));
  assert.ok(faceLandmarks.includes("guard mouthCenter.y > faceBox.midY else { return .gated }"));
  assert.ok(faceLandmarks.includes("guard mouthCenter.y > eyeLine + 0.02 else { return .gated }"));
});

test("gate: the call screen draws the mouth only when allowed", () => {
  // v0.73.0: the ellipse's condition carries the patch
  // stand-down too — the gate itself is unchanged, and
  // the patch rect is gated by the same mouthAllowed.
  assert.ok(callView.includes("if resolved.mouthAllowed {"));
  assert.ok(callView.includes("if let patchRect {"));
  assert.ok(callView.includes("resolved.mouthAllowed ? MouthPatchSet.rect(for: face.imageName) : nil"));
  assert.ok(callView.includes("faceGeometry.ensureDerived(for: face)"));
  assert.ok(callView.includes("FaceGeometryResolver.resolve("));
  // The gated face keeps the speaking treatment: the disc
  // and ring live outside the mouth's gate, untouched.
  assert.ok(callView.includes(".scaleEffect(speaking ? 1.0 + CGFloat(level) * 0.07 : 1.0)"));
});

// ----------------------------------------------------------------
// Reference implementation — FaceLandmarkDeriver.assess
// (fractions of the image, top-left origin, as in the Swift)
// ----------------------------------------------------------------

type Pt = { x: number; y: number };
type Box = { minX: number; minY: number; width: number; height: number };
const boxOf = (b: Box) => ({
  ...b,
  maxX: b.minX + b.width,
  maxY: b.minY + b.height,
  midY: b.minY + b.height / 2,
});
function centroid(points: Pt[]): Pt {
  const n = points.length;
  return {
    x: points.reduce((a, p) => a + p.x, 0) / n,
    y: points.reduce((a, p) => a + p.y, 0) / n,
  };
}
type AssessResult = {
  mouthPlaced: boolean;
  mouthCenterX?: number;
  mouthCenterY?: number;
  mouthWidth?: number;
  eyeWidth?: number | null;
};
function assess(
  faceBoxIn: Box,
  outerLips: Pt[],
  leftEye: Pt[],
  rightEye: Pt[],
  yaw: number | null,
  roll: number | null,
): AssessResult {
  const faceBox = boxOf(faceBoxIn);
  const gated: AssessResult = { mouthPlaced: false };
  if (!(faceBox.width >= 0.18 && faceBox.height >= 0.18)) return gated;
  if (yaw !== null && Math.abs(yaw) > 0.45) return gated;
  if (roll !== null && Math.abs(roll) > 0.5) return gated;
  if (outerLips.length < 12) return gated;
  const mouthCenter = centroid(outerLips);
  const xs = outerLips.map((p) => p.x);
  const mouthWidth = Math.max(...xs) - Math.min(...xs);
  if (!(mouthWidth >= 0.08 && mouthWidth <= 0.5)) return gated;
  const widthShare = mouthWidth / faceBox.width;
  if (!(widthShare >= 0.15 && widthShare <= 0.65)) return gated;
  const slack = 0.1 * Math.max(faceBox.width, faceBox.height);
  if (
    !(
      mouthCenter.x >= faceBox.minX - slack &&
      mouthCenter.x <= faceBox.maxX + slack &&
      mouthCenter.y >= faceBox.minY - slack &&
      mouthCenter.y <= faceBox.maxY + slack
    )
  )
    return gated;
  if (!(mouthCenter.y > faceBox.midY)) return gated;
  const geometry: AssessResult = {
    mouthPlaced: true,
    mouthCenterX: mouthCenter.x,
    mouthCenterY: mouthCenter.y,
    mouthWidth,
    eyeWidth: null,
  };
  if (leftEye.length >= 6 && rightEye.length >= 6) {
    const left = centroid(leftEye);
    const right = centroid(rightEye);
    const leftWidth = Math.max(...leftEye.map((p) => p.x)) - Math.min(...leftEye.map((p) => p.x));
    const rightWidth = Math.max(...rightEye.map((p) => p.x)) - Math.min(...rightEye.map((p) => p.x));
    const eyeLine = (left.y + right.y) / 2;
    if (!(mouthCenter.y > eyeLine + 0.02)) return gated;
    geometry.eyeWidth = (leftWidth + rightWidth) / 2;
  }
  return geometry;
}
// A ring of points around a center — a stand-in landmark set.
function ring(cx: number, cy: number, rx: number, ry: number, n: number): Pt[] {
  return Array.from({ length: n }, (_, i) => {
    const a = (i / n) * Math.PI * 2;
    return { x: cx + rx * Math.cos(a), y: cy + ry * Math.sin(a) };
  });
}
const goodBox: Box = { minX: 0.1, minY: 0.1, width: 0.7, height: 0.8 };
const goodLips = ring(0.45, 0.68, 0.12, 0.03, 14);
const goodLeftEye = ring(0.32, 0.38, 0.045, 0.015, 8);
const goodRightEye = ring(0.58, 0.38, 0.045, 0.015, 8);

test("assess: a plausible frontal face is placed, mouth and eyes measured", () => {
  const g = assess(goodBox, goodLips, goodLeftEye, goodRightEye, 0.1, -0.05);
  assert.equal(g.mouthPlaced, true);
  assert.ok(Math.abs((g.mouthCenterX as number) - 0.45) < 1e-9);
  assert.ok(Math.abs((g.mouthCenterY as number) - 0.68) < 1e-9);
  assert.ok(Math.abs((g.mouthWidth as number) - 0.24) < 1e-9);
  assert.ok(Math.abs((g.eyeWidth as number) - 0.09) < 1e-9);
});

test("assess: pose, thin evidence, and impossible layouts are gated", () => {
  // Turned too far.
  assert.equal(assess(goodBox, goodLips, goodLeftEye, goodRightEye, 0.9, 0).mouthPlaced, false);
  // Too few lip points to mean anything.
  assert.equal(
    assess(goodBox, ring(0.45, 0.68, 0.12, 0.03, 5), goodLeftEye, goodRightEye, 0, 0).mouthPlaced,
    false,
  );
  // A sliver of a mouth.
  assert.equal(
    assess(goodBox, ring(0.45, 0.68, 0.02, 0.01, 14), goodLeftEye, goodRightEye, 0, 0).mouthPlaced,
    false,
  );
  // Mouth above the eye line: not the face it claims to be.
  const highBox: Box = { minX: 0.1, minY: 0.05, width: 0.7, height: 0.4 };
  assert.equal(
    assess(highBox, ring(0.45, 0.3, 0.12, 0.02, 14), ring(0.32, 0.35, 0.045, 0.015, 8), ring(0.58, 0.35, 0.045, 0.015, 8), 0, 0)
      .mouthPlaced,
    false,
  );
  // No eyes: the mouth still places; the blink simply
  // has nothing measured to draw on.
  const noEyes = assess(goodBox, goodLips, [], [], 0, 0);
  assert.equal(noEyes.mouthPlaced, true);
  assert.equal(noEyes.eyeWidth, null);
});

// ----------------------------------------------------------------
// Reference implementation — the resolver's conversion
// ----------------------------------------------------------------

test("resolver: full-art fractions convert into the crop window; a gated verdict forbids the mouth", () => {
  const face = { cropOriginX: 0.14, cropOriginY: 0.193, cropSide: 0.72, mouthCenterX: 0.5, mouthCenterY: 0.806, mouthWidth: 0.278 };
  const convert = (v: number, origin: number) => (v - origin) / face.cropSide;
  // A derived mouth at full-art (0.50, 0.775), width 0.20.
  assert.ok(Math.abs(convert(0.5, face.cropOriginX) - 0.5) < 1e-9);
  assert.ok(Math.abs(convert(0.775, face.cropOriginY) - 0.8083333333333333) < 1e-9);
  assert.ok(Math.abs(0.2 / face.cropSide - 0.2777777777777778) < 1e-9);
  // The Swift resolver's three doors, pinned by text above:
  // placed → converted geometry; gated → mouthAllowed
  // false; no verdict → the measured record, allowed.
  assert.ok(faceLandmarks.includes("mouthCenter: FacePoint(x: face.mouthCenterX, y: face.mouthCenterY)"));
});

// ----------------------------------------------------------------
// Text pins — the phoneme timeline wiring
// ----------------------------------------------------------------

test("phoneme wiring: Kokoro's result carries the timeline up to the session", () => {
  assert.ok(kokoroTTS.includes("struct KokoroSpeechTimeline: Equatable"));
  assert.ok(kokoroTTS.includes("phonemes: result.phonemes"));
  assert.ok(kokoroTTS.includes("inputIds: result.inputIds"));
  assert.ok(kokoroTTS.includes("predictedDurations: result.predictedDurations"));
  assert.ok(speechEngine.includes("let timeline: KokoroSpeechTimeline?"));
  assert.ok(speechEngine.includes("timeline: result.timeline"));
  assert.ok(callSession.includes("timeline: KokoroSpeechTimeline?)"));
  assert.ok(callSession.includes("phonemes: timeline.phonemes,"));
  assert.ok(callSession.includes("inputIds: timeline.inputIds,"));
  assert.ok(callSession.includes("tokenFrames: timeline.tokenFrames,"));
  // The grapheme timeline remains the rung below.
  assert.ok(callSession.includes("utteranceVisemes = VisemeSync.segments(for: text, duration: duration)"));
});

// ----------------------------------------------------------------
// Reference implementation — VisemeSync's phoneme timeline
// ----------------------------------------------------------------

type V = "rest" | "closed" | "open" | "wide" | "round" | "teeth" | "small";
function visemeForPhoneme(scalar: string): V {
  switch (scalar) {
    case "p":
    case "b":
    case "m":
      return "closed";
    case "a":
    case "æ":
    case "ɑ":
    case "ʌ":
      return "open";
    case "i":
    case "ɪ":
    case "e":
    case "ɛ":
      return "wide";
    case "o":
    case "ɔ":
    case "u":
    case "ʊ":
    case "w":
      return "round";
    case "f":
    case "v":
      return "teeth";
    case " ":
    case ".":
    case ",":
    case "!":
    case "?":
    case ";":
    case ":":
    case "…":
    case "'":
    case "’":
    case '"':
    case "“":
    case "”":
    case "(":
    case ")":
    case "-":
    case "–":
    case "—":
    case "/":
      return "rest";
    default:
      return "small";
  }
}
function isModifier(scalar: string): boolean {
  const v = scalar.codePointAt(0)!;
  return v === 0x02c8 || v === 0x02cc || v === 0x02d0 || (v >= 0x0300 && v <= 0x036f);
}
const phonemeWeight = (v: V): number =>
  ({ rest: 1.0, closed: 0.8, open: 1.3, wide: 1.1, round: 1.2, teeth: 0.9, small: 0.8 })[v];

type Seg = { viseme: V; start: number; end: number };
function weightedSegments(phonemes: string, duration: number): Seg[] {
  if (duration <= 0) return [];
  const units: { viseme: V; weight: number }[] = [];
  let inForce: V = "rest";
  for (const scalar of phonemes) {
    if (isModifier(scalar)) {
      units.push({ viseme: inForce, weight: 0.3 });
      continue;
    }
    const shape = visemeForPhoneme(scalar);
    units.push({ viseme: shape, weight: phonemeWeight(shape) });
    inForce = shape;
  }
  const total = units.reduce((a, u) => a + u.weight, 0);
  if (total <= 0) return [];
  const out: Seg[] = [];
  let cursor = 0;
  units.forEach((u, idx) => {
    const end = idx === units.length - 1 ? duration : cursor + (duration * u.weight) / total;
    out.push({ viseme: u.viseme, start: cursor, end });
    cursor = end;
  });
  return out;
}
function phonemeSegments(
  phonemes: string,
  inputIds: number[],
  tokenFrames: number[],
  duration: number,
): Seg[] {
  if (!(duration > 0) || inputIds.length !== tokenFrames.length || inputIds.length === 0) return [];
  const totalFrames = tokenFrames.reduce((a, f) => a + f, 0);
  if (totalFrames <= 0) return [];
  const scalars = [...phonemes];
  const units: { viseme: V; frames: number }[] = [];
  let scalarIndex = 0;
  let inForce: V = "rest";
  for (let index = 0; index < inputIds.length; index++) {
    const frames = tokenFrames[index];
    if (inputIds[index] === 0) {
      units.push({ viseme: "rest", frames });
      inForce = "rest";
      continue;
    }
    if (scalarIndex >= scalars.length) return weightedSegments(phonemes, duration);
    const scalar = scalars[scalarIndex];
    scalarIndex += 1;
    if (isModifier(scalar)) {
      units.push({ viseme: inForce, frames });
    } else {
      const shape = visemeForPhoneme(scalar);
      units.push({ viseme: shape, frames });
      inForce = shape;
    }
  }
  if (scalarIndex !== scalars.length) return weightedSegments(phonemes, duration);
  const secondsPerFrame = duration / totalFrames;
  const laid: Seg[] = [];
  let cursor = 0;
  for (const unit of units) {
    if (unit.frames <= 0) continue;
    const end = cursor + unit.frames * secondsPerFrame;
    const last = laid[laid.length - 1];
    if (last && last.viseme === unit.viseme) {
      laid[laid.length - 1] = { viseme: last.viseme, start: last.start, end };
    } else {
      laid.push({ viseme: unit.viseme, start: cursor, end });
    }
    cursor = end;
  }
  if (laid.length > 0) {
    const last = laid[laid.length - 1];
    laid[laid.length - 1] = { viseme: last.viseme, start: last.start, end: duration };
  }
  return laid;
}

test("phoneme map: the sound classes land on their shapes", () => {
  assert.equal(visemeForPhoneme("p"), "closed");
  assert.equal(visemeForPhoneme("b"), "closed");
  assert.equal(visemeForPhoneme("m"), "closed");
  assert.equal(visemeForPhoneme("a"), "open");
  assert.equal(visemeForPhoneme("æ"), "open");
  assert.equal(visemeForPhoneme("o"), "round");
  assert.equal(visemeForPhoneme("u"), "round");
  assert.equal(visemeForPhoneme("w"), "round");
  assert.equal(visemeForPhoneme("f"), "teeth");
  assert.equal(visemeForPhoneme("v"), "teeth");
  assert.equal(visemeForPhoneme("i"), "wide");
  assert.equal(visemeForPhoneme("ɛ"), "wide");
  assert.equal(visemeForPhoneme("ə"), "small");
  assert.equal(visemeForPhoneme("s"), "small");
  assert.equal(visemeForPhoneme(" "), "rest");
  assert.equal(visemeForPhoneme("."), "rest");
  // The Swift map is the same table, pinned by its cases.
  assert.ok(visemeSync.includes('case "p", "b", "m":'));
  assert.ok(visemeSync.includes('case "o", "ɔ", "u", "ʊ", "w":'));
  assert.ok(visemeSync.includes("static func viseme(forPhoneme scalar: Unicode.Scalar) -> Viseme"));
  assert.ok(visemeSync.includes("static func isPhonemeModifier(_ scalar: Unicode.Scalar) -> Bool"));
});

test("phoneme timing: the model's frames lay out against the real duration", () => {
  // "pɑp" between BOS/EOS: frames 2/5/10/5/2 over 2.4 s
  // is 0.1 s a frame — rest, closed, open, closed, rest.
  const segs = phonemeSegments("pɑp", [0, 5, 9, 5, 0], [2, 5, 10, 5, 2], 2.4);
  assert.deepEqual(
    segs.map((s) => s.viseme),
    ["rest", "closed", "open", "closed", "rest"],
  );
  assert.equal(segs[0].start, 0);
  assert.ok(Math.abs(segs[0].end - 0.2) < 1e-9);
  assert.ok(Math.abs(segs[2].start - 0.7) < 1e-9);
  assert.ok(Math.abs(segs[2].end - 1.7) < 1e-9);
  assert.equal(segs[segs.length - 1].end, 2.4, "the last segment ends exactly on the duration");
  for (let k = 1; k < segs.length; k++) {
    assert.equal(segs[k].start, segs[k - 1].end, "no gaps, no overlaps");
  }
});

test("phoneme timing: a stress mark inherits the shape in force, and shapes merge", () => {
  // "bˈa": b (4 frames), ˈ inherits closed (2), a opens (6).
  const segs = phonemeSegments("bˈa", [0, 7, 8, 9, 0], [0, 4, 2, 6, 0], 1.2);
  assert.deepEqual(
    segs.map((s) => s.viseme),
    ["closed", "open"],
  );
  assert.ok(Math.abs(segs[0].end - 0.6) < 1e-9);
  assert.equal(segs[1].end, 1.2);
});

test("phoneme timing: an alignment that fails to reconcile falls back to the weighted layout", () => {
  // Two phoneme scalars but only one non-BOS token: the
  // frames cannot be trusted piecemeal, so the same
  // phonemes are weighted across the duration instead.
  const segs = phonemeSegments("ba", [0, 7, 0], [1, 10, 1], 1.1);
  assert.deepEqual(
    segs.map((s) => s.viseme),
    ["closed", "open"],
  );
  assert.ok(Math.abs(segs[0].end - (1.1 * 0.8) / 2.1) < 1e-9);
  assert.equal(segs[segs.length - 1].end, 1.1);
  // Nothing to time: empty in, empty out.
  assert.deepEqual(phonemeSegments("", [], [], 1.0), []);
  assert.deepEqual(phonemeSegments("ba", [0, 7, 0], [0, 0, 0], 1.0), []);
  assert.deepEqual(phonemeSegments("ba", [0, 7, 0], [1, 10, 1], 0), []);
});

// ----------------------------------------------------------------
// Reference implementation — BlinkSync, and the garnish pins
// ----------------------------------------------------------------

const blinkGaps = [2.9, 4.3, 3.4, 5.6, 2.7, 4.9, 3.8, 6.1, 3.1, 4.4];
const blinkDuration = 0.3;
const cycleLength = blinkGaps.reduce((a, g) => a + g, 0) + blinkGaps.length * blinkDuration;
function lidClosure(time: number): number {
  if (time <= 0) return 0;
  let t = time % cycleLength;
  for (const gap of blinkGaps) {
    if (t < gap) return 0;
    t -= gap;
    if (t < blinkDuration) return Math.sin((Math.PI * t) / blinkDuration);
    t -= blinkDuration;
  }
  return 0;
}

test("blink: closed mid-blink, open in the gaps, and the loop wraps", () => {
  assert.equal(lidClosure(0), 0);
  assert.equal(lidClosure(1.0), 0, "inside the first gap the lid is open");
  assert.ok(Math.abs(lidClosure(2.9 + 0.15) - 1) < 1e-9, "mid-blink the lid is shut");
  assert.equal(lidClosure(2.9 + 0.3 + 2.0), 0, "the second gap is open too");
  assert.ok(Math.abs(lidClosure(cycleLength + 2.9 + 0.15) - 1) < 1e-9, "the cadence loops");
  assert.ok(faceLandmarks.includes("static let gaps: [Double] = [2.9, 4.3, 3.4, 5.6, 2.7, 4.9, 3.8, 6.1, 3.1, 4.4]"));
  assert.ok(faceLandmarks.includes("static func lidClosure(at time: Double) -> Double"));
});

test("garnish: blink and sway are drawn from measured eyes, and Reduce Motion stills them", () => {
  assert.ok(callView.includes("BlinkSync.lidClosure("));
  assert.ok(callView.includes("let leftEye = resolved.leftEye"));
  assert.ok(callView.includes("@Environment(\\.accessibilityReduceMotion) private var reduceMotion"));
  assert.ok(callView.includes("sway ? 1.5 : -1.5"));
  assert.ok(callView.includes("if !reduceMotion {"));
  // The blink draws nothing when the eyes are unmeasured:
  // the guard is on the resolved eyes, not the face.
  assert.ok(callView.includes("let rightEye = resolved.rightEye"));
});
