// GUS v0.63.0 — on-device Watch: the phone does its own
// seeing during a voice call. The Swift cannot be compiled
// on this machine, so the contract is pinned from source
// (the established pattern of the ios-*.test.ts files):
// the local door and its gates, one look at a time with
// no backlog, latest frame wins, change-or-pacing trigger
// (never a fixed timer), the engine swap that yields the
// conversation brain before the pair loads, turns held —
// never dropped — during a look, the honest snapshots
// copy, and Core-mode Watch untouched (its own pins live
// in ios-watch-mode.test.ts).

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const callSession = read("apps/ios/Shared/CallSession.swift");
const pacing = read("apps/ios/Shared/WatchLookPacing.swift");
const help = read("packages/panel/src/help.ts");

// The on-device Watch section of CallSession, from its
// MARK to the Core path's beginWatch.
const localWatch = callSession.slice(
  callSession.indexOf("// MARK: - On-device Watch (v0.63.0)"),
  callSession.indexOf("private func beginWatch(sessionId id: String)")
);

test("pacing: change threshold, pace derived from the last look's duration, clamped", () => {
  assert.match(pacing, /static let changeThresholdBits = 6/);
  assert.match(pacing, /static let paceFactor: TimeInterval = 0\.35/);
  assert.match(pacing, /static let minPaceSeconds: TimeInterval = 2/);
  assert.match(pacing, /static let maxPaceSeconds: TimeInterval = 12/);
  // The pace is the clamped fraction of the look's own
  // duration — a slow look earns a longer rest.
  assert.match(
    pacing,
    /min\(max\(duration \* paceFactor, minPaceSeconds\), maxPaceSeconds\)/
  );
  // The frame-diff is the Hamming distance over the
  // capture's average hash; an unreadable hash counts as
  // infinitely different, never as same.
  assert.match(pacing, /\(x \^ y\)\.nonzeroBitCount/);
  assert.match(pacing, /else \{ return Int\.max \}/);
});

test("schedule: first frame always due; after that, change AND pace must both say yes", () => {
  // No look yet → due (GUS opens its eyes and looks).
  assert.match(
    pacing,
    /guard let lastHash = lastLookedHash, let ended = lastLookEndedAt\s+else \{ return true \}/
  );
  // Unchanged scene → never re-looked (nothing new to say).
  assert.match(
    pacing,
    /guard WatchLookPacing\.hashDistance\(frameHash, lastHash\)\s+>= WatchLookPacing\.changeThresholdBits\s+else \{ return false \}/
  );
  // Changed scene still waits out the pace gap measured
  // from when the last look ENDED.
  assert.match(
    pacing,
    /now >= ended\.addingTimeInterval\(\s+WatchLookPacing\.pace\(afterLookDuration: lastLookDuration\)\)/
  );
  // The schedule remembers the frame actually looked at.
  assert.match(
    pacing,
    /mutating func noteLookFinished\(hash: String, endedAt: Date, duration: TimeInterval\)/
  );
});

test("one look at a time: the in-flight flag gates the loop and the look itself", () => {
  assert.match(callSession, /private var watchLookInFlight = false/);
  // The loop tick can never start a look behind a look.
  const loop = localWatch.slice(
    localWatch.indexOf("private func startWatchLookLoop()"),
    localWatch.indexOf("private func maybeStartWatchLook()")
  );
  assert.match(loop, /!self\.watchLookInFlight/);
  // The look sets the flag before the engine call and
  // clears it only in the completion.
  const look = localWatch.slice(localWatch.indexOf("private func startWatchLook("));
  assert.match(look, /watchLookInFlight = true/);
  assert.ok(
    look.indexOf("watchLookInFlight = true") < look.indexOf("engine!.describe("),
    "the flag is set before the engine is asked"
  );
  assert.match(look, /self\.watchLookInFlight = false/);
  // No frame queue exists anywhere in the session: the
  // buffer is the capture's single latest frame, by
  // construction — a backlog cannot form.
  assert.doesNotMatch(callSession, /watchFrameQueue|pendingWatchFrames|lookQueue/);
});

test("trigger: a half-second tick of cheap checks consults the schedule — no fixed look timer", () => {
  const loop = localWatch.slice(
    localWatch.indexOf("private func startWatchLookLoop()"),
    localWatch.indexOf("private func maybeStartWatchLook()")
  );
  assert.match(loop, /Task\.sleep\(nanoseconds: 500_000_000\)/);
  assert.match(loop, /self\.maybeStartWatchLook\(\)/);
  // The look itself is schedule-gated, and the frame is
  // read from the capture at the moment the look starts
  // (latest frame wins — nothing is snapshotted earlier).
  const maybe = localWatch.slice(
    localWatch.indexOf("private func maybeStartWatchLook()"),
    localWatch.indexOf("private func startWatchLook(")
  );
  // v0.66.0: the schedule is consulted at the current
  // quality tier (its pace is the tier's); the gates
  // themselves are unchanged — see ios-watch-quality.
  assert.match(maybe, /let quality = WatchQuality\.current/);
  assert.match(maybe, /watchSchedule\.lookDue\(now: Date\(\), frameHash: hash, quality: quality\)/);
  // v0.86.0: the selected camera(s) are the source.
  assert.match(maybe, /watchMode\.slots\.compactMap/);
  assert.match(maybe, /WatchFrameEncoder\.averageHash\(of: frame\)/);
  // A look only starts into a listening call: no
  // generation in flight, GUS not speaking, no Shield-held
  // turn waiting on the operator.
  assert.match(maybe, /corePhase == "listening", localGenerationDone, !gusSpeaking/);
  assert.match(maybe, /pendingShieldQuarantine == nil/);
});

test("the swap: the conversation brain is dropped BEFORE the pair loads; the look waits for no reply", () => {
  const look = localWatch.slice(localWatch.indexOf("private func startWatchLook("));
  assert.match(look, /localBrain = nil/);
  assert.ok(
    look.indexOf("localBrain = nil") < look.indexOf("engine!.describe("),
    "the brain yields the slot before the vision pair loads"
  );
  // The look runs through the same VisionDescribing
  // door. v0.66.0: the ask and the frame size are the
  // quality tier's — Balanced's prompt is byte-identical
  // to the one this pin used to hold here (and to
  // chat's); ios-watch-quality.test.ts pins the tiers.
  // v0.86.0: var, released before the brain reloads.
  assert.match(look, /var engine: VisionDescribing\? = LlamaVisionEngine\(\)/);
  // v0.82.0: the tier's ask rides through the vision
  // mode's scoping (Look/Listen pass it through verbatim).
  assert.match(look, /qualityPrompt: quality\.observationPrompt/);
  assert.match(look, /prompt: lookPrompt/);
  assert.match(look, /maxLongEdge: quality\.frameMaxLongEdge/);
  // Trail crumbs distinguish a Watch look from a chat one.
  assert.match(look, /VisionTrail\.note\("watch-engine-start", entryID: entry\.id\)/);
  assert.match(look, /VisionTrail\.note\("watch-engine-answered", entryID: entry\.id\)/);
});

test("turns spoken mid-look are held, never dropped — and outrank the observation", () => {
  // The hold sits at the top of the one local-answer door.
  const answer = callSession.slice(
    callSession.indexOf("private func answerLocally(_ text: String)"),
    callSession.indexOf("private func answerLocally(_ text: String)") + 1400
  );
  // v0.81.0: the hold acknowledges itself (corePhase
  // thinking) — through v0.80.1 the screen kept saying
  // Listening through the ~15 s hold and the question
  // read as not heard.
  assert.match(answer, /if watchLookInFlight \{\s+watchHeldTurn = text[\s\S]*?corePhase = "thinking"\s+return\s+\}/);
  // The completion dispatches the held turn through the
  // same door (Shield gate included), after reloading the
  // brain the look dropped.
  const dispatch = localWatch.slice(
    localWatch.indexOf("private func dispatchHeldWatchTurn()")
  );
  assert.match(dispatch, /answerLocally\(held\)/);
  assert.match(dispatch, /localBrain = loaded/);
  // While a turn is held, the observation is NOT spoken:
  // the operator's live words describe the present.
  const look = localWatch.slice(localWatch.indexOf("private func startWatchLook("));
  assert.match(look, /self\.watchHeldTurn == nil/);
  assert.ok(
    look.indexOf("self.watchHeldTurn == nil") <
      look.indexOf("self.speakWatchObservation(text)"),
    "the held-turn check guards the observation's telling"
  );
});

test("the local door: gates in a person's order, each refusal in plain words, camera asked in context", () => {
  const door = localWatch.slice(
    localWatch.indexOf("private func startLocalWatch()"),
    localWatch.indexOf("private func beginLocalWatch()")
  );
  // Kill switch first (vision off was a deliberate act —
  // the toggle explains, it doesn't argue), then the
  // pair's download, then the camera's own permission.
  assert.ok(
    door.indexOf("VisionSettings.enabled") <
      door.indexOf("ActiveBrain.bestVisionEntry() == nil"),
    "the kill switch is checked before the pair"
  );
  assert.match(door, /Watching needs on-device vision — it's turned off in Settings\./);
  // v0.86.0: the gate offers the switch/download inline.
  assert.match(door, /visionBrainOffer = VisionBrainOffer\(/);
  assert.match(door, /AVCaptureDevice\.requestAccess\(for: \.video\)/);
  assert.match(door, /self\.beginLocalWatch\(\)/);
});

test("both cameras on-device too — offered where the device can, clamped where it can't", () => {
  const begin = localWatch.slice(
    localWatch.indexOf("private func beginLocalWatch()"),
    localWatch.indexOf("private func startWatchLookLoop()")
  );
  assert.match(begin, /watchBothSupported = WatchCaptureController\.isMultiCamSupported/);
  assert.match(begin, /if watchMode == \.both, !watchBothSupported \{ watchMode = \.back \}/);
  // A camera flip owes the new lens a first look.
  assert.match(callSession, /if transport == \.local \{ watchSchedule\.reset\(\) \}/);
});

test("naming honesty: the start note says snapshots, not live video — and frames aren't saved", () => {
  // (Asserted in two halves around the string
  // interpolation — the wording is the contract, the
  // interpolation is mechanics.)
  assert.match(localWatch, /Watching on — GUS checks snapshots from the /);
  assert.match(
    localWatch,
    /while you talk and speaks up when something catches its eye\. It isn't live video, and frames aren't saved\./
  );
  // Nothing in the on-device Watch path writes a frame
  // anywhere: the look encodes in memory and the trail
  // logs stage words only.
  assert.doesNotMatch(
    localWatch,
    /UIImageWriteToSavedPhotosAlbum|createFile|Data\(contentsOf|write\(to:/
  );
  // The Mac panel's Watch help carries the same honesty
  // for the phone's watching (the v0.63.0 Mac-parity
  // line): snapshots while you talk, not live video, and
  // no frame leaves the phone.
  const watchHelp = help.slice(
    help.indexOf('id: "panel-watch"'),
    help.indexOf('id: "devices"')
  );
  assert.match(watchHelp, /the phone now does its own watching instead/);
  assert.match(watchHelp, /it checks snapshots while you talk \(it is not live video\)/);
  assert.match(watchHelp, /no frame leaves the phone/);
});

test("the observation is a watch turn: nobody spoke, and the pump's Shield scan still applies", () => {
  assert.match(
    localWatch,
    /speakCannedLocalTurn\(transcript: nil, canned: text, watchObservation: true\)/
  );
  // The canned path carries the marker into the turn
  // record — the call screen's GUS LOOKED label keys off
  // it — and the default for every other canned line
  // stays unmarked.
  assert.match(callSession, /watch: watchObservation \? true : nil/);
  assert.match(callSession, /watchObservation: Bool = false/);
});

test("stopping Watch stops the loop; a look in flight finishes but is never spoken into an off watch", () => {
  const stop = callSession.slice(
    callSession.indexOf("private func stopWatch(announce: Bool)"),
    callSession.indexOf("private func stopWatch(announce: Bool)") + 1600
  );
  assert.match(stop, /watchLookTask\?\.cancel\(\)/);
  assert.match(stop, /watchSchedule\.reset\(\)/);
  // The completion re-checks watchOn before speaking.
  const look = localWatch.slice(localWatch.indexOf("private func startWatchLook("));
  assert.match(look, /if self\.watchOn, self\.phase == \.live, self\.watchHeldTurn == nil/);
});
