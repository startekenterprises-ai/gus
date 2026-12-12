// GUS v0.87.1 — imported-avatar arms. Field report:
// an Avaturn/Mixamo-rig VRM imported through the
// v0.87.0 door stood on the call stage with both arms
// raised overhead at idle, dropping to normal only
// while waving. The stage driver lowered the arms with
// a fixed rotation direction tuned to the stock pair;
// on the imported rig that same direction lifts them.
// The fix probes each arm at load and keeps whichever
// direction actually lowers the elbow, so idle and
// wave follow the model's own rig. One driver file
// serves iPhone and Mac (build-dmg.sh copies it), so
// these pins cover both stages.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), "utf8");

const driver = read("apps/ios/App/VRMStage/vrm-stage.js");
const buildDmg = read("hosts/mac-app/build-dmg.sh");

test("arm direction is probed per model, not assumed", () => {
  // The probe tries both directions and keeps the one
  // that puts the elbow lower.
  assert.match(driver, /function gusPickArmSign\(gusUpper,gusLower,gusRest\)/);
  assert.match(driver, /for\(let gusS of\[1,-1\]\)/);
  assert.match(driver, /gusUpper\.rotation\.z=gusRest\+gusS\*1\.12/);
  assert.match(driver, /gusLower\.getWorldPosition\(gusP\)/);
  assert.match(driver, /if\(gusP\.y<gusBestY\)/);
  // Rest pose restored after probing.
  assert.match(driver, /gusUpper\.rotation\.z=gusRest;/);
  // Both arms probed at load from their rest rotations.
  assert.match(driver, /gusArmSignR=gusPickArmSign\(us,hs,rbA\)/);
  // v0.88.0: the left lower arm is captured once
  // (gusLoL) for the two-arm wave; the probe reads it.
  assert.match(driver, /gusLoL=Dt\.humanoid\.getNormalizedBoneNode\("leftLowerArm"\)/);
  assert.match(driver, /gusArmSignL=gusPickArmSign\(lfA,gusLoL,lbA\)/);
});

test("idle and wave follow the probed direction", () => {
  assert.match(driver, /us\.rotation\.z=rbA\+gusArmSignR\*1\.12/);
  assert.match(driver, /lfA\.rotation\.z=lbA\+gusArmSignL\*1\.12/);
  // Wave swings opposite the idle-lowering direction,
  // elbow bend included, so it raises from a lowered
  // idle on either rig.
  assert.match(driver, /us\.rotation\.z=this\.baseU-gusArmSignR\*2\.15\*t/);
  assert.match(driver, /hs\.rotation\.z=this\.baseL\+gusArmSignR\*\(Math\.sin\(e\*9\)\*\.45-\.35\)\*t/);
  // The old fixed-direction idle is gone.
  assert.doesNotMatch(driver, /rbA\+1\.12/);
  assert.doesNotMatch(driver, /lbA-1\.12/);
});

test("stock defaults unchanged before any probe", () => {
  // Defaults equal the stock pair's directions, so a
  // model that cannot be probed idles as before.
  assert.match(driver, /gusArmSignR=1,gusArmSignL=-1/);
});

test("Mac stage runs the same driver file", () => {
  assert.match(buildDmg, /cp "\$REPO_DIR\/apps\/ios\/App\/VRMStage\/index\.html" "\$REPO_DIR\/apps\/ios\/App\/VRMStage\/vrm-stage\.js"/);
});
