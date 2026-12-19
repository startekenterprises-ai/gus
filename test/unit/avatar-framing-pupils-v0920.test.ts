/**
 * v0.92.0: avatar framing options (Face / Upper body /
 * Full body big) + pupil-cam alignment fix — drag with
 * accumulation, pinch resize, spacing/size steppers,
 * alignment persisted per framing, eye toggle switches
 * to Face and restores. Glenn's field shots: circles
 * at hips (full body) and cheeks (head close-up).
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
const help = read("packages/panel/src/help.ts");

test("framing options persisted, segmented under stage, both platforms", () => {
  for (const src of [callView, macChat]) {
    assert.match(src, /@AppStorage\("gus\.avatar\.framing"\) private var avatarFraming = "upper"/);
    assert.match(src, /Picker\("Avatar framing", selection: \$avatarFraming\)/);
    assert.match(src, /Text\("Face"\)\.tag\("face"\)/);
    assert.match(src, /Text\("Upper body"\)\.tag\("upper"\)/);
    assert.match(src, /Text\("Full body"\)\.tag\("full"\)/);
  }
  // Full body nearly fills stage height; Face is big.
  assert.match(callView, /case "full": return inCall \? 272 : 340/);
  assert.match(callView, /case "face": return inCall \? 248 : 300/);
  assert.match(vrmFace, /framing == "full" \? min\(side \* 1\.86, fullBleed \? 980 : 360\) : side/);
  assert.match(macStage, /case "full": return 400/);
});

test("VRM driver has face/upper/full camera presets", () => {
  assert.match(stageJs, /gusFaceFrame=\{pos:new R\(c\.x,c\.y\+\.03,c\.z\+\.58\)/);
  assert.match(stageJs, /gusUpperFrame=\{pos:new R\(c\.x,c\.y\+\.02,c\.z\+\.92\)/);
  assert.match(stageJs, /gusFullFrame=\{pos:new R\(h\.x,h\.y,h\.z\+f\*1\.02\)/);
  assert.match(stageJs, /i==="full"\?gusFullFrame:i==="face"\?gusFaceFrame:i==="upper"\?gusUpperFrame:ur/);
});

test("pupil alignment persisted per framing with sane defaults", () => {
  for (const src of [callView, macChat]) {
    for (const f of ["face", "upper", "full"]) {
      for (const k of ["dx", "dy", "spacing", "diameter"]) {
        assert.match(src, new RegExp(`gus\\.eye2\\.${f}\\.${k}`));
      }
    }
    assert.match(src, /resetEyeAlignment\(\)/);
  }
  // Full-body defaults sit near the head at top, tiny.
  assert.match(callView, /gus\.eye2\.full\.dy"\) private var eyeFullDY = -148\.0/);
  assert.match(callView, /gus\.eye2\.full\.spacing"\) private var eyeFullSpacing = 10\.0/);
});

test("drag accumulates, pinch resizes, spacing steppers exist", () => {
  assert.match(callView, /eyeDragBase = CGSize\(width: eyeDX, height: eyeDY\)/);
  assert.match(callView, /base\.width \+ value\.translation\.width/);
  assert.match(callView, /highPriorityGesture\(/);
  assert.match(callView, /MagnificationGesture\(\)/);
  assert.match(callView, /eyeStepper\(label: "Spacing"/);
  assert.match(callView, /eyeStepper\(label: "Size"/);
  assert.match(macChat, /eyeDragBase = CGSize\(width: eyeDX, height: eyeDY\)/);
  assert.match(macChat, /"Pupil spacing smaller"/);
});

test("eye toggle switches to Face and restores prior framing", () => {
  for (const src of [callView, macChat]) {
    assert.match(src, /framingBeforeEye = avatarFraming/);
    assert.match(src, /avatarFraming = "face"/);
    assert.match(src, /if let prior = framingBeforeEye \{ avatarFraming = prior \}/);
  }
  assert.match(help, /Face \/ Upper body \/ Full body pick under the stage/);
  assert.match(help, /alignment is remembered per framing/);
});
