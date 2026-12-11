// GUS v0.81.0 — the call-screen redesign, stage half
// (Glenn's 2026-12-10 evening direction, from his
// v0.80.1 field shot): Gus is the screen, the camera
// is the picture-in-picture, the machinery collapses
// into one thin bar. Plus the three field fixes that
// rode along: the intermittent hearing (a turn after
// a Watch look was silently dropped), the stock-opener
// greeting, and the Quick/Balanced picker mismatch.
// The Swift cannot be compiled on this machine, so the
// contract is pinned from source, the established
// pattern. The Mac half of the same version is pinned
// in mac-call-stage.test.ts.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const callView = read("apps/ios/App/CallView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");

const header = callView.slice(
  callView.indexOf("private var headerSection"),
  callView.indexOf("private var modeLineText")
);
const bar = callView.slice(
  callView.indexOf("private var controlBar"),
  callView.indexOf("private var inCallSection")
);

test("the stage cycles head → full body → thumbnail on tap", () => {
  assert.match(callView, /@State private var stageThumb = false/);
  assert.match(header, /private func cycleStage\(\)/);
  assert.match(header, /vrmFullBody = true/);
  assert.match(header, /stageThumb = true/);
  // Both faces take the same gestures: tap cycles,
  // long-press is the persona door.
  const taps = callView.match(/\.onTapGesture \{ cycleStage\(\) \}/g) ?? [];
  assert.equal(taps.length, 2, "VRM stage and portrait face both cycle on tap");
});

test("the camera is a draggable, resizable PiP and never dominates", () => {
  assert.match(header, /private var cameraPiP: some View/);
  assert.match(header, /WatchPreviewHost\(view: call\.watchPreviewView\)/);
  assert.match(header, /DragGesture\(\)/);
  assert.match(header, /pipLarge \? 232 : 148/);
  // The old inverted layout is gone: no wide camera
  // tile beside a shrunken persona.
  assert.doesNotMatch(header, /frame\(height: 118\)/);
});

test("the control bar collapses the machinery, default collapsed", () => {
  assert.match(callView, /@State private var controlBarExpanded = false/);
  assert.match(bar, /controlBarExpanded\.toggle\(\)/);
  // Expanded, the bar holds the mode switch, the
  // Watching controls, the quality pick, Share screen.
  assert.match(bar, /modeMenu/);
  assert.match(bar, /watchControlsRow/);
  assert.match(bar, /if call\.callMode == \.onDevice \{\s+watchQualityRow\s+\}/);
  assert.match(bar, /screenShareSection/);
  // Collapsed while Watching, the bar itself carries
  // the promise — the camera never runs without the
  // words on screen.
  assert.match(bar, /Text\("Watching"\)/);
  assert.match(bar, /frames aren't saved/);
});

test("hearing: a turn after a Watch look is answered, never silently dropped", () => {
  const answer = callSession.slice(
    callSession.indexOf("private func answerLocally"),
    callSession.indexOf("func overrideShieldQuarantine")
  );
  // The v0.80.1 bug: this guard returned silently when
  // a look had dropped the brain.
  assert.doesNotMatch(answer, /guard localBrain != nil, phase == \.live else \{ return \}/);
  assert.match(answer, /if localBrain == nil \{/);
  assert.match(answer, /couldn't reload to answer/);
  // A turn held behind a look acknowledges itself:
  // the screen says Thinking, not Listening.
  assert.match(answer, /watchHeldTurn = text[\s\S]*?corePhase = "thinking"/);
});

test("the greeting weaves, never captions, never stock-opens", () => {
  assert.match(callSession, /no 'Welcome to our call', no 'How can I assist you today'/);
  assert.match(callSession, /weave ONE specific thing you noticed into the hello itself/);
  assert.match(callSession, /never as a caption or description/);
});

test("the quality picker tells the truth at first launch", () => {
  const look = callSession.slice(
    callSession.indexOf("func runFirstLaunchLook()"),
    callSession.indexOf("private func startFirstLaunchLook()")
  );
  assert.match(look, /WatchQuality\.current = FirstLaunch\.greetingQuality/);
});
