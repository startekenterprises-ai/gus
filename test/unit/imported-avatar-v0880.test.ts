// GUS v0.88.0 — imported avatar, three field fixes
// (Glenn's walk, 2026-12-11). His imported Avaturn
// model stood on the call stage, but (a) the
// thumbnails still wore a stock portrait, (b) it
// bowed backwards, and (c) "wave both arms" waved
// one. One model, two framings: the thumbnail is the
// same VRM at head framing, no second head file.
// The bow direction is probed at load like the
// v0.87.1 arm direction. One driver file serves
// iPhone and Mac (build-dmg.sh copies it).

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), "utf8");

const driver = read("apps/ios/App/VRMStage/vrm-stage.js");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const macStage = read("hosts/mac-app/Sources/GusApp/VRMStageView.swift");
const macPicker = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");

test("thumbnail wears the imported model, head framing (iOS)", () => {
  // Chat header / active face: imported model when
  // active, stock portrait only when no import.
  assert.match(picker, /if customAvatar\.isActive \{\s*\n\s*ImportedAvatarThumbnailView\(/);
  assert.match(picker, /struct ImportedAvatarThumbnailView: View/);
  assert.match(picker, /framing: "head"/);
  assert.match(picker, /customActive: true, revision: revision/);
  // Picker strip: the selected cell's chip matches too.
  assert.match(picker, /if selected && customAvatar\.isActive/);
  // Stock path untouched when nothing is imported.
  assert.match(picker, /PersonaFace\.current\(stockGirl: stockAvatar == "girl"\)/);
});

test("thumbnail wears the imported model (Mac parity)", () => {
  assert.match(macStage, /var thumbnailSide: CGFloat\? = nil/);
  assert.match(macStage, /if model\.hasCustomModel \{\s*\n\s*return "custom\.vrm"/);
  assert.match(macPicker, /MacVRMStageView\(model: model, thumbnailSide: faceSide\)/);
  assert.match(macPicker, /model\.activePersona\?\.id == starter\.id\s*\n\s*&& model\.hasCustomModel/);
});

test("bow direction is probed per model, not assumed", () => {
  // Both pitch directions tried; forward is the one
  // that moves the head toward the camera (+z world).
  assert.match(driver, /function gusPickBowSign\(gusSpine,gusHead\)/);
  assert.match(driver, /gusSpine\.rotation\.x=gusRest\+gusS\*\.5/);
  assert.match(driver, /gusHead\.getWorldPosition\(gusP\)/);
  assert.match(driver, /if\(gusP\.z>gusBestZ\)/);
  // Rest pose restored after probing.
  assert.match(driver, /gusSpine\.rotation\.x=gusRest;/);
  // Probed at load; stock default +1 before any probe.
  assert.match(driver, /gusBowSign=gusPickBowSign\(uo,vi\)/);
  assert.match(driver, /gusBowSign=1/);
  // Bow and nod pitch along the probed direction.
  assert.match(driver, /uo\.rotation\.x\+=gusBowSign\*\.5\*e/);
  assert.match(driver, /vi\.rotation\.x\+=gusBowSign\*\.25\*e/);
  assert.match(driver, /vi\.rotation\.x\+=gusBowSign\*Math\.sin/);
  // The old assumed-forward bow is gone.
  assert.doesNotMatch(driver, /uo\.rotation\.x\+=\.5\*e/);
});

test("wave both arms raises both, probed, returns to idle", () => {
  assert.match(driver, /waveBoth:\{dur:2\.2/);
  // Both upper arms swing opposite their idle-lowering
  // direction; both elbows bend along their signs.
  assert.match(driver, /us\.rotation\.z=this\.baseU-gusArmSignR\*2\.15\*t/);
  assert.match(driver, /lfA\.rotation\.z=this\.baseUL-gusArmSignL\*2\.15\*t/);
  assert.match(driver, /gusLoL\.rotation\.z=this\.baseLL\+gusArmSignL\*w\*t/);
  // End restores every base it captured.
  assert.match(driver, /lfA&&\(lfA\.rotation\.z=this\.baseUL\)/);
  assert.match(driver, /gusLoL&&\(gusLoL\.rotation\.z=this\.baseLL\)/);
  // Left lower arm captured at load for the action.
  assert.match(driver, /gusLoL=Dt\.humanoid\.getNormalizedBoneNode\("leftLowerArm"\)/);
  // One-arm wave unchanged.
  assert.match(driver, /wave:\{dur:2\.2,start\(\)\{this\.baseU=us\?us\.rotation\.z:0/);
});

test("spoken variants reach waveBoth before plain wave", () => {
  assert.match(callSession, /padded\.contains\("both arms"\)/);
  assert.match(callSession, /padded\.contains\("both hands"\)/);
  assert.match(callSession, /action = "waveBoth"/);
  const both = callSession.indexOf('action = "waveBoth"');
  const plain = callSession.indexOf('action = "wave"');
  assert.ok(both >= 0 && plain > both);
});
