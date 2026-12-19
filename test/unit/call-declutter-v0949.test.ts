/**
 * v0.94.11: call-screen declutter (Glenn 2026-12-18
 * field shots). Too much was squeezed in: the Vision
 * camera button sat off-screen at the bottom, the
 * composer was cut, top-bar labels truncated
 * ("Spea…", "Pers…"), and the Brain menu was a huge
 * translucent slab. The stage yields, the transcript
 * compacts to a two-line window in call, status goes
 * one line, labels shrink instead of truncating, and
 * menu rows say less. Avatar-only takes the watch
 * pattern: tap once for controls (top bar, framing,
 * captions, Analyze Photo / Vision), tap again to
 * hide them; double-tap still enters avatar-only,
 * "Show full screen" leaves it.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const call = read("apps/ios/App/CallView.swift");
const brain = read("apps/ios/App/BrainViews.swift");

test("stage yields so the dock fits one screen", () => {
  assert.match(call, /case "face": return inCall \? 248 : 300/);
  assert.match(call, /case "full": return inCall \? 272 : 340/);
  assert.match(call, /case "face": return inCall \? 240 : 288/);
  assert.match(call, /VStack\(spacing: inCall \? 8 : 16\)/);
});

test("transcript compacts in call, expands on ask", () => {
  assert.match(call,
    /minHeight: fullBleedCamera \? 0 : \(inCall \? 64 : 120\)/);
  assert.match(call,
    /maxHeight: fullBleedCamera \? 190 : \(transcriptExpanded \? \.infinity : \(inCall \? 96 : \.infinity\)\)/);
});

test("avatar-only: tap toggles controls, watch pattern", () => {
  assert.match(call, /@State private var avatarOnlyControls = false/);
  assert.match(call, /avatarOnlyControls\.toggle\(\)/);
  assert.match(call, /private var avatarOnlyControlsOverlay/);
  // Overlay carries the camera doors Glenn couldn't see.
  const overlay = call.slice(
    call.indexOf("avatarOnlyControlsOverlay"),
    call.indexOf("private var headerSection"));
  assert.ok(overlay.includes("callDockRow"), "dock in overlay");
  assert.ok(overlay.includes("topControlsRow"), "top bar in overlay");
  assert.ok(overlay.includes("Show full screen"), "way back");
  assert.ok(overlay.includes("framingPicker"), "framing in overlay");
  // Double-tap still enters, controls starting hidden.
  assert.match(call,
    /onTapGesture\(count: 2\) \{ avatarOnly = true; avatarOnlyControls = false \}/);
  assert.match(call,
    /tap once for controls, tap again to hide them/);
});

test("top-bar labels shrink, never truncate", () => {
  for (const label of ["Speaker", "Persona", "Brain"]) {
    const at = (label === "Brain" ? brain : call)
      .indexOf(`Text("${label}")`);
    assert.ok(at >= 0, label);
    const near = (label === "Brain" ? brain : call)
      .slice(at, at + 320);
    assert.ok(near.includes("minimumScaleFactor(0.7)"), label);
    assert.ok(near.includes("fixedSize()"), label);
  }
});

test("brain menu rows say less", () => {
  assert.ok(brain.includes('Section("Brain — next turn")'));
  assert.ok(!brain.includes("download in Settings → Brain"));
  assert.ok(!brain.includes("— in use"));
});

test("version 0.94.11 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.94.11"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.94.11"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.94.11;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.94.11"').length - 1, 2);
});
