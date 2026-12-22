/**
 * v0.99.0 Auto vision mode — Glenn 2026-12-22: GUS got
 * discombobulated talking about what he sees while Glenn
 * was describing it. Less overlap, less cutting off,
 * interruptions allowed, pauses allowed, just listen
 * while the human gathers thoughts incoherently — and
 * Auto means GUS picks. Look/Listen/Auto/Pin a task:
 * Auto is silent while the operator talks or thinks,
 * answers scene questions from the stored observation,
 * and speaks an observation only into a real silence,
 * at most once in a while (AutoVisionPolicy, pure, in
 * the mirrored VisionModes.swift). The end-of-speech
 * watchdog also waits longer on a gathering-thoughts
 * fragment, so a pause is not a finished turn.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const modes = read("apps/ios/Shared/VisionModes.swift");
const macModes = read("hosts/mac-app/Sources/GusApp/VisionModes.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");

test("Auto is a mode: case, name, picker order, mirrored", () => {
  assert.equal(macModes, modes, "VisionModes mirrored byte-for-byte");
  assert.match(modes, /case auto/);
  assert.match(modes, /case \.auto: return "Auto"/);
  // Picker order: Look, Listen, Auto, Pin a task last
  // (Pin opens a sheet; the modes that just flip come first).
  const order = ["case look", "case listen", "case auto", "case pinned"]
    .map((c) => modes.indexOf(c));
  assert.ok(order.every((at, i) => at >= 0 && (i === 0 || at > order[i - 1])),
    "allCases order is look/listen/auto/pinned");
  assert.match(callView, /ForEach\(VisionMode\.allCases\)/);
  assert.ok(callView.includes(
    "Auto lets GUS pick — quiet while you talk, speaks up in a real silence."),
    "call screen caption names Auto in plain words");
});

test("Auto has no blanket speak: policy decides per observation", () => {
  // speaksObservations is Look/Pinned only; Auto false.
  assert.match(modes,
    /var speaksObservations: Bool \{ self == \.look \|\| self == \.pinned \}/);
  // The look itself asks the quality tier's prompt, like Listen.
  assert.match(modes, /case \.look, \.listen, \.auto:/);
  // Steering: Listen's grounding (self != .look carries the
  // observation, don't describe unprompted) plus pause tolerance.
  assert.match(modes, /if self != \.look, let observation = latestObservation/);
  assert.match(modes, /do not describe the scene unprompted/);
  assert.match(modes, /if self == \.auto \{/);
  for (const words of ["gathering their thoughts", "Wait",
    "do not fill silence", "do not finish",
    "their sentence", "keep going or interrupt"]) {
    assert.ok(modes.includes(words), words);
  }
});

test("policy thresholds: 4s quiet, 12s silence, 30s between spoken", () => {
  assert.match(modes, /quietAfterHumanSpeechSeconds: Double = 4/);
  assert.match(modes, /silenceBeforeSpeakingSeconds: Double = 12/);
  assert.match(modes, /minSecondsBetweenSpokenObservations: Double = 30/);
  assert.match(modes, /sceneQuestionFreshSeconds: Double = 30/);
  assert.match(modes, /gatheringEndpointSilenceSeconds: Double = 3\.5/);
  assert.match(modes, /normalEndpointSilenceSeconds: Double = 1\.4/);
  assert.match(modes, /enum AutoVisionPolicy/);
  for (const decision of ["case speakObservation", "case staySilent",
    "case answerWithObservation"]) {
    assert.ok(modes.includes(decision), decision);
  }
});

test("decide: human voice outranks, scene question answers, silence speaks", () => {
  const decide = modes.slice(modes.indexOf("static func decide("),
    modes.indexOf("static func isSceneQuestion"));
  // Rule order is the design: speaking/<4s silent first,
  // then scene question, then the silence gate.
  const humanAt = decide.indexOf("humanSpeaking");
  const sceneAt = decide.indexOf("if sceneQuestion");
  const silenceAt = decide.indexOf("silenceBeforeSpeakingSeconds");
  assert.ok(humanAt >= 0 && sceneAt > humanAt && silenceAt > sceneAt,
    "decide checks human, then scene question, then silence");
  assert.match(decide,
    /secondsSinceHumanSpeech < quietAfterHumanSpeechSeconds/);
  assert.match(decide, /return \.answerWithObservation/);
  assert.match(decide,
    /secondsSinceHumanSpeech >= silenceBeforeSpeakingSeconds/);
  // Never spoken counts as due; otherwise 30s must pass.
  assert.match(decide, /if let sinceSpoken = secondsSinceObservationSpoken/);
  assert.match(decide,
    /sinceSpoken >= minSecondsBetweenSpokenObservations/);
  assert.match(decide, /return \.speakObservation/);
  assert.match(decide, /return \.staySilent/);
});

test("scene question heuristic is blunt and explicit", () => {
  const scan = modes.slice(modes.indexOf("static func isSceneQuestion"),
    modes.indexOf("static func isGatheringThoughts"));
  for (const word of ['"what"', '"who"', '"where"', '"which"',
    '"see"', '"look"', '"camera"', '"this"', '"that"']) {
    assert.ok(scan.includes(word), word);
  }
  for (const phrase of ['"can you see"', '"look at this"',
    '"in front of the camera"']) {
    assert.ok(scan.includes(phrase), phrase);
  }
  assert.match(scan, /questionWords\.isDisjoint\(with: words\)/);
  assert.match(scan, /sceneWords\.isDisjoint\(with: words\)/);
});

test("gathering thoughts: fillers, trailing off, short fragments", () => {
  const scan = modes.slice(modes.indexOf("static func isGatheringThoughts"),
    modes.indexOf("static func endpointSilenceSeconds"));
  for (const filler of ['"um"', '"uh"', '"er"', '"like"', '"so"',
    '"and"', '"but"', '"or"']) {
    assert.ok(scan.includes(filler), filler);
  }
  assert.match(scan, /hasSuffix\("\.\.\."\)/);
  assert.match(scan, /words\.count <= 3/);
  // Whole short answers are finished thoughts, never delayed.
  for (const whole of ['"yes"', '"stop"', '"thank you"', '"hang up"']) {
    assert.ok(scan.includes(whole), whole);
  }
  // Endpoint patience follows the fragment.
  const endpoint = modes.slice(
    modes.indexOf("static func endpointSilenceSeconds"));
  assert.match(endpoint, /isGatheringThoughts\(text\)/);
  assert.match(endpoint, /gatheringEndpointSilenceSeconds/);
  assert.match(endpoint, /normalEndpointSilenceSeconds/);
});

test("CallSession wiring: clocks stamped, policy consulted, held turn wins", () => {
  assert.match(callSession, /private var lastHumanSpeechAt: Date\?/);
  assert.match(callSession, /private var lastObservationSpokenAt: Date\?/);
  // Stamped in handleTranscript after the echo guard.
  const handler = callSession.slice(
    callSession.indexOf("private func handleTranscript"),
    callSession.indexOf("private func dispatchSpokenFinal"));
  assert.ok(handler.indexOf("if isEcho(text)") >= 0
    && handler.indexOf("lastHumanSpeechAt = Date()")
      > handler.indexOf("if isEcho(text)"),
    "human-speech stamp sits after the echo guard");
  assert.match(handler, /isFinal \|\| text != lastPartialText/);
  // Any mode speaking an observation stamps the clock.
  const speak = callSession.slice(
    callSession.indexOf("private func speakWatchObservation"));
  assert.ok(speak.indexOf("lastObservationSpokenAt = Date()")
    < speak.indexOf("speakCannedLocalTurn"),
    "speakWatchObservation stamps before speaking");
  // The observation branch asks the policy in Auto, and
  // the held-turn rule still outranks the observation.
  assert.match(callSession, /self\.watchHeldTurn == nil/);
  assert.match(callSession, /else if self\.visionMode == \.auto \{/);
  assert.match(callSession,
    /self\.autoVisionDecision\(\) == \.speakObservation/);
  assert.match(callSession, /AutoVisionPolicy\.decide\(/);
  assert.match(callSession, /AutoVisionPolicy\.isSceneQuestion\(sceneText\)/);
  // A stale scene question must not silence Auto forever,
  // and Auto never speaks over GUS's own reply/composing.
  assert.match(callSession, /AutoVisionPolicy\.sceneQuestionFreshSeconds/);
  assert.match(callSession,
    /self\.corePhase == "listening",\s+!self\.gusSpeaking,/);
  // Silence measured from call start, not a previous call.
  assert.match(callSession, /lastHumanSpeechAt = Date\(\)/);
  assert.match(callSession, /lastObservationSpokenAt = nil/);
});

test("watchdog waits out gathering thoughts instead of fixed 1.4s", () => {
  assert.match(callSession,
    /> AutoVisionPolicy\.endpointSilenceSeconds\(text\)/);
  assert.ok(!callSession.includes(
    "timeIntervalSince(self.lastPartialChangeAt) > 1.4"),
    "no fixed 1.4s endpoint left in the watchdog");
});
