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
  assert.match(callView, /eyeReflection\.toggle\(\)/);
});

test("PiP hides in reflection mode; no-avatar falls back untouched", () => {
  assert.match(callView, /private var eyeReflectionActive: Bool \{\s*\n\s*eyeReflection && call\.watchOn && !stageHidden/);
  assert.match(callView, /if call\.watchOn && !eyeReflectionActive \{\s*\n\s*cameraPiP/);
  // Toggle itself is not offered with the avatar hidden.
  assert.match(callView, /if !stageHidden \{\s*\n\s*watchMiniButton\(\s*\n\s*title: "Eye reflection"/);
});

test("two reflection circles, dragged as a pair, tap to resize", () => {
  const pair = callView.slice(callView.indexOf("eyeReflectionPair"));
  assert.equal((pair.match(/eyeReflectionCircle\(diameter: diameter\)/g) ?? []).length, 2);
  assert.match(pair, /DragGesture\(\)/);
  assert.match(pair, /eyeOffset = CGSize\(/);
  assert.match(pair, /onTapGesture \{ eyeLarge\.toggle\(\) \}/);
  assert.match(callView, /clipShape\(Circle\(\)\)/);
});

test("front feed preferred, back only when that is all that runs", () => {
  assert.match(session, /var eyeReflectionIsFront: Bool \{\s*\n\s*watchMode\.slots\.contains\(\.front\)/);
  assert.match(session, /let slot: WatchCameraSlot = eyeReflectionIsFront \? \.front : \.back/);
  assert.match(session, /watchCapture\.latestFrame\(for: slot\)/);
  // Reflection mirrors the front feed.
  assert.match(callView, /scaleEffect\(x: call\.eyeReflectionIsFront \? -1 : 1, y: 1\)/);
});

test("help registry names the option", () => {
  assert.match(help, /Eye reflection: the camera window leaves its corner/);
});
