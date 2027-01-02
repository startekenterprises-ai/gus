/**
 * v0.93.8 (Glenn 2026-12-18): upper-body avatar eyes
 * stay on screen (camera pulled back), iPhone
 * avatar-only (double-tap / button, single tap
 * cycles, tap restores, CC toggle persisted), Watch
 * avatar-only tap + stay-on + hide-main-text toggles
 * (barge-in and double-tap preserved), and the
 * logo-to-Photos / board-logo crash hardening
 * (bounded thumbnail decode, no full-size decode in
 * body, JPEG-data Photos save, plain-words failure).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const stage = read("apps/ios/App/VRMStage/vrm-stage.js");
const call = read("apps/ios/App/CallView.swift");
const watch = read("apps/ios/Watch/WatchCommunicatorView.swift");
const face = read("apps/ios/App/WatchFaceView.swift");
const plist = read("apps/ios/Info.plist");

test("VRM framing: upper pulled back, eyes on screen", () => {
  assert.ok(stage.includes("gusUpperFrame={pos:new R(c.x,c.y+.03,c.z+1.04),look:new R(c.x,c.y-.01,c.z)}"));
  assert.ok(stage.includes("gusFaceFrame={pos:new R(c.x,c.y+.04,c.z+.74)"));
  assert.ok(stage.includes("gusFullFrame={pos:new R(h.x,h.y,h.z+f*1.02)")); // v0.94.6 width-capped full frame
  assert.ok(!stage.includes("c.z+.66"));
});

test("iPhone avatar-only: double-tap/button in, tap restores, CC persisted", () => {
  assert.match(call, /@State private var avatarOnly = false/);
  assert.match(call, /gus\.avatarOnly\.captions/);
  assert.match(call, /onTapGesture\(count: 2\) \{ if !caretakerBare \{ avatarOnly = true; avatarOnlyControls = false \} \}/);
  assert.match(call, /Label\("Avatar full screen"/);
  assert.match(call, /Toggle\("Captions", isOn: \$avatarOnlyCaptions\)/);
  assert.match(call, /avatarOnlyStage/);
  assert.match(call, /tap once for controls, tap again to hide them/);
  assert.match(call, /onTapGesture \{ cycleStage\(\) \}/);
});

test("Watch avatar-only: tap hides chrome, stay-on + hide-text persisted, controls kept", () => {
  assert.match(watch, /gus\.watch\.avatarOnlyStay/);
  assert.match(watch, /gus\.watch\.hideMainText/);
  assert.match(watch, /Toggle\("Avatar only stays on"/);
  assert.match(watch, /Toggle\("Hide text on main screen"/);
  assert.match(watch, /chromeHidden/);
  // Do-not-regress: barge-in while speaking, double-tap, mute, crown.
  assert.match(watch, /model\.bargeIn\(\)/);
  assert.match(watch, /onTapGesture\(count: 2\)/);
  assert.match(watch, /model\.toggleMute\(\)/);
  assert.match(watch, /digitalCrownRotation/);
  assert.doesNotMatch(watch, /xmark/);
});

test("logo crash: bounded decode, no full-size body decode, data-based Photos save", () => {
  assert.match(face, /boardPreviewImage/);
  assert.match(face, /loadBoardPreview/);
  assert.doesNotMatch(face, /let data = UserDefaults\.standard\.data\(forKey: "gus\.watch\.boardImageJPEG"\),\s*\n\s*let image = UIImage\(data: data\)/);
  assert.match(face, /PHAssetCreationRequest\.forAsset\(\)/);
  assert.match(face, /addResource\(with: \.photo, data: jpeg/);
  assert.match(face, /BoardImageCodec\.maxRawBytes/);
  assert.match(face, /kCGImageSourceThumbnailMaxPixelSize: 512/);
  assert.ok(plist.includes("NSPhotoLibraryUsageDescription"));
  assert.ok(plist.includes("NSPhotoLibraryAddUsageDescription"));
  assert.doesNotMatch(face, /photoLibrary: \.shared\(\)/);
  assert.match(face, /Champagne G/);
});

test("version 0.100.21 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.56"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.56"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.56;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.56"').length - 1, 2);
});
