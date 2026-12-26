/**
 * v0.92.8: persona pull-down, mirrored glasses,
 * eye auto-align, responsive stage.
 * Glenn's field shots 2026-12-14: persona strip would
 * not slide (Therapist cut off), Upper circle mask
 * cropped the head/eyes, Pupils "Size" label wrapped
 * vertically, eyes hidden when menus/transcript
 * expanded. Plus his asks: persona pull-down beside
 * Voice mid-call, Glasses option beside Eyeballs,
 * NVIDIA-style automatic eye alignment.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const callView = read("apps/ios/App/CallView.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const vrmFace = read("apps/ios/App/VRMFaceView.swift");
const stageJs = read("apps/ios/App/VRMStage/vrm-stage.js");
const help = read("packages/panel/src/help.ts");

test("persona strip slides: rearrange drag masked off unless arranging", () => {
  assert.match(picker, /including: arranging \? \.all : \.none/);
  assert.match(picker, /ScrollView\(\.horizontal, showsIndicators: true\)/);
});

test("persona pull-down beside Voice switches mid-call", () => {
  assert.match(callView, /Text\("Persona"\)/);
  assert.match(callView, /person\.2\.fill/);
  assert.match(callView, /func switchPersonaMidCall/);
  assert.match(callView, /LocalBrain\.customPrompt = starter\.effectivePrompt/);
  assert.match(callView, /KokoroVoice\.selected = voice/);
  // Menu lists the arranged shelf with a checkmark.
  assert.match(callView, /ForEach\(personaShelf\.visibleShelf/);
  assert.match(callView, /Label\(starter\.name, systemImage: "checkmark"\)/);
});

test("glasses mode beside eyeballs, persisted, frame + bridge", () => {
  assert.match(callView, /@AppStorage\("gus\.camera\.eyeStyle"\)/);
  assert.match(callView, /Text\("Eyeballs"\)\.tag\("eyeballs"\)/);
  assert.match(callView, /Text\("Glasses"\)\.tag\("glasses"\)/);
  assert.match(callView, /Frame bridge \+ temples/);
  assert.match(callView, /diameter \* 1\.5/);
});

test("auto-align: stage projects eye bones, native seats pair", () => {
  assert.match(stageJs, /getNormalizedBoneNode\("leftEye"\)/);
  assert.match(stageJs, /getNormalizedBoneNode\("rightEye"\)/);
  assert.match(stageJs, /postMessage\("eyes:"/);
  assert.match(stageJs, /\.project\(n\)/);
  assert.match(vrmFace, /body\.hasPrefix\("eyes:"\)/);
  assert.match(callView, /func noteEyePositions/);
  assert.match(callView, /eyeAutoAlign/);
  // Manual override until Reset/Auto.
  assert.match(callView, /eyeManualOverride = true/);
  assert.match(callView, /eyeManualOverride = false/);
});

test("stage yields when transcript expanded; Upper mask no longer crops", () => {
  assert.match(callView, /transcriptExpanded && inCall \{ return 190 \}/);
  assert.match(callView, /transcriptExpanded && inCall \{ return 176 \}/);
  assert.match(callView, /Expand transcript/);
  assert.doesNotMatch(vrmFace, /AnyShape\(Circle\(\)\)/);
  assert.match(vrmFace, /clipShape\(RoundedRectangle\(cornerRadius: fullBleed \? 0 : 28\)\)/);
});

test("Pupils row labels never wrap vertically", () => {
  assert.match(callView, /\.lineLimit\(1\)\.fixedSize\(\)/);
  assert.match(callView, /Two rows \(v0\.92\.8\)/);
});

test("help names glasses, auto-align, persona pull-down", () => {
  assert.match(help, /mirrored Glasses/);
  assert.match(help, /Persona pull-down beside Voice/);
});

test("version 0.100.17 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.17"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.17/);
  const facts = read("site-facts.json");
  assert.equal((facts.match(/0\.100\.17/g) ?? []).length, 2);
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.17/g) ?? []).length, 8);
});
