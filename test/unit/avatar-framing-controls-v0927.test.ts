/**
 * v0.92.7: avatar framing + controls visibility.
 * Glenn's field shots 2026-12-14: Face framing zoomed
 * until eyes cropped at the stage top (pupil cams
 * beside the nose, eyes off-screen), and Full body's
 * 484pt stage pushed the Vision/video button off the
 * bottom. Face camera pulls back, stage heights cap,
 * camera controls pin inside the stage, pupil drag
 * clamps in bounds, alignment keys version to eye2.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const callView = read("apps/ios/App/CallView.swift");
const vrmFace = read("apps/ios/App/VRMFaceView.swift");
const stageJs = read("apps/ios/App/VRMStage/vrm-stage.js");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macStage = read("hosts/mac-app/Sources/GusApp/VRMStageView.swift");

test("Face camera pulled back, head never cropped", () => {
  // Was z+.33 (eyes cropped); headshot z+.46 was fine.
  assert.match(stageJs, /gusFaceFrame=\{pos:new R\(c\.x,c\.y\+\.04,c\.z\+\.74\),look:new R\(c\.x,c\.y\+\.01,c\.z\)\}/);
  assert.doesNotMatch(stageJs, /c\.z\+\.33/);
  assert.match(stageJs, /gusUpperFrame=\{pos:new R\(c\.x,c\.y\+\.03,c\.z\+1.04\),look:new R\(c\.x,c\.y-\.01,c\.z\)\}/);
  // Full body keeps head/feet margin.
  assert.match(stageJs, /gusFullFrame=\{pos:new R\(h\.x,h\.y,h\.z\+f\*1\.02\)/);
});

test("stage heights capped so composer + Vision dock stay visible", () => {
  assert.match(callView, /case "face": return inCall \? 248 : 300/);
  assert.match(callView, /case "full": return inCall \? 272 : 340/);
  assert.match(callView, /case "face": return inCall \? 240 : 288/);
  assert.match(vrmFace, /framing == "full" \? min\(side \* 1\.86, fullBleed \? 980 : 360\) : side/);
  assert.doesNotMatch(callView, /484/);
  assert.match(macStage, /case "full": return 400/);
  assert.match(macStage, /case "face": return 300/);
});

test("camera controls pinned inside stage bottom, every framing", () => {
  assert.match(callView, /if call\.watchOn && !caretakerBare \{\s+VStack \{\s+Spacer\(\)\s+HStack \{\s+watchControlsRow/);
  assert.match(callView, /\.padding\(\.bottom, 10\)/);
  // (cameraFullStage keeps its own bottom-leading row;
  // the PiP no longer duplicates it.)
});

test("pupil defaults on the eye line, keys versioned, drag clamped", () => {
  for (const src of [callView, macChat]) {
    assert.match(src, /gus\.eye2\.face\.dy"\) private var eyeFaceDY = -48\.0/);
    assert.match(src, /gus\.eye2\.face\.spacing"\) private var eyeFaceSpacing = 56\.0/);
    assert.match(src, /gus\.eye2\.upper\.dy"\) private var eyeUpperDY = -52\.0/);
    assert.match(src, /gus\.eye2\.full\.dy"\) private var eyeFullDY = -148\.0/);
    assert.match(src, /setEyeAlignment\(dx: 0, dy: -48, spacing: 56, diameter: 30\)/);
    assert.doesNotMatch(src, /"gus\.eye\./);
  }
  // Drag clamps within stage bounds on iOS.
  assert.match(callView, /let maxDX = max\(0, 160 - \(eyeSpacing \+ eyeDiameter\) \/ 2\)/);
  assert.match(callView, /let maxDY = max\(0, Double\(stageHeight\) \/ 2 - 24\)/);
  assert.match(macChat, /-160\), 160\)/);
});

test("version 0.100.21 in every spot", () => {
  for (const p of ["package.json", "site-facts.json", "packages/shared/src/version.ts"]) {
    assert.match(read(p), /0\.100\.39/, p);
    assert.doesNotMatch(read(p), /0\.92\.6/, p);
  }
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.39;/g) ?? []).length, 8);
});
