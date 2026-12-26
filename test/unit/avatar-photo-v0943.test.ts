/**
 * v0.94.3 (Glenn 2026-12-18): Avaturn-style front +
 * 2 side photos, on-device; front photo textures the
 * face, side photos saved with the avatar.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const creator = read("apps/ios/App/AvatarCreator.swift");
const macCreator = read("hosts/mac-app/Sources/GusApp/AvatarCreator.swift");
const view = read("apps/ios/App/AvatarCreatorView.swift");
const plist = read("apps/ios/Info.plist");

test("writer: face photo texture embedded in the VRM", () => {
  assert.match(creator, /facePhotoJPEG/);
  assert.match(creator, /facePatch/);
  assert.match(creator, /"TEXCOORD_0": vec2Accessor/);
  assert.match(creator, /"baseColorTexture": \["index": i\]/);
  assert.match(creator, /"image\/png" : "image\/jpeg"/);
  assert.match(creator, /gltf\["textures"\]/);
  assert.equal(macCreator, creator);
});

test("photo slots: front/left/right, camera + library, honest copy", () => {
  for (const label of ["Front", "Left side", "Right side"]) {
    assert.ok(view.includes(`"${label}"`), label);
  }
  assert.match(view, /photosPicker/);
  assert.match(view, /AvatarCameraPicker/);
  assert.doesNotMatch(view, /photoLibrary:\s*\.shared\(\)/);
  assert.match(view, /photos stay on this iPhone/);
  assert.match(view, /nearestSkinIndex/);
  assert.match(view, /-\\\(suffix\)\.jpg/);
});

test("permission strings name avatar creation", () => {
  assert.match(plist, /Create my avatar/);
  assert.match(plist, /avatar photos stay on this iPhone/);
});

test("version 0.100.17 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.17"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.17"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.17;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.17"').length - 1, 2);
});
