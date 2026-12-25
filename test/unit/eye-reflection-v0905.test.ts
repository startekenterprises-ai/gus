/**
 * v0.90.5: Eye reflection — the camera window moves
 * into the avatar's pupils as an option (off by
 * default; off is the PiP exactly as before), like
 * seeing yourself reflected in a real person's eyes.
 * Presentation only: the capture session and its one
 * preview surface are untouched; the circles ride the
 * latest-frame store, front camera preferred.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const callView = read("apps/ios/App/CallView.swift");
const session = read("apps/ios/Shared/CallSession.swift");
const help = read("packages/panel/src/help.ts");

test("toggle exists, persisted, default off, eye icon beside Flip/Both/Torch", () => {
  assert.match(callView, /@AppStorage\("gus\.camera\.eyeReflection"\) private var eyeReflection = false/);
  assert.match(callView, /title: "Eye reflection",\s*\n\s*systemImage: "eye",\s*\n\s*filled: eyeReflection/);
  assert.match(callView, /toggleEyeReflection\(\)/);
});

test("PiP hides in reflection mode; no-avatar falls back untouched", () => {
  assert.match(callView, /eyeReflectionOn && call\.watchOn && !stageHidden/);
  assert.match(callView, /if call\.watchOn && !eyeReflectionActive \{\s*\n\s*cameraPiP/);
  // v0.100.15: the glasses button is ALWAYS offered —
  // gating it on a shown avatar stranded the menu when
  // glasses were invoked then the avatar hidden. The
  // reflection itself still requires a shown avatar.
  assert.match(callView, /watchMiniButton\(\s*\n\s*title: "Eye reflection"/);
  assert.doesNotMatch(callView, /if !stageHidden \{\s*\n\s*watchMiniButton/);
});

test("two reflection circles, dragged as a pair, tap to resize", () => {
  const pair = callView.slice(callView.indexOf("eyeReflectionPair"));
  assert.equal((pair.match(/eyeReflectionCircle\(/g) ?? []).length >= 2, true);
  assert.match(pair, /DragGesture\(minimumDistance: 0\)/);
  assert.match(pair, /setEyeAlignment\(/);
  assert.match(pair, /MagnificationGesture\(\)/);
  assert.match(callView, /clipShape\(Circle\(\)\)/);
});

test("front feed preferred, back only when that is all that runs", () => {
  assert.match(session, /var eyeReflectionIsFront: Bool \{\s*\n\s*watchMode\.slots\.contains\(\.front\)/);
  assert.match(session, /let slot: WatchCameraSlot = eyeReflectionIsFront \? \.front : \.back/);
  assert.match(session, /watchCapture\.latestFrame\(for: slot\)/);
  // Reflection mirrors the front feed.
  assert.match(callView, /call\.eyeReflectionBoth \? front/);
});

test("help registry names the option", () => {
  assert.match(help, /Eye reflection: the camera window leaves its corner/);
});
