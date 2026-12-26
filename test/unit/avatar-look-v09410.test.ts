/**
 * v0.94.18: avatar look v2 (Glenn 2026-12-18 19:19
 * field shot, Face framing). The photo face sat
 * inside a pale shell halo, DOUBLE glasses (the
 * photo's own plus modeled boxy frames), a brown
 * jaw block with a pink mouth disc floating below
 * the photo chin, and a red tie block. Fixes: the
 * patch covers the front of the head, shell tone
 * deepens under the feather, modeled glasses /
 * stubble / mouth never draw over a front photo,
 * lip-sync morphs the photo's own mouth region,
 * jaw/neck continuous, ears smaller, navy tie,
 * tighter face crop. Writer stays byte-identical
 * on Mac. Honest ceiling: procedural body + photo
 * texture is a likeness, not a photoreal scan.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const creator = read("apps/ios/App/AvatarCreator.swift");
const macCreator = read(
  "hosts/mac-app/Sources/GusApp/AvatarCreator.swift");
const view = read("apps/ios/App/AvatarCreatorView.swift");

test("writer byte-identical on Mac", () => {
  assert.equal(macCreator, creator);
});

test("photo patch covers the front of the head", () => {
  assert.match(creator, /thetaSpan: 2\.35/);
  assert.match(creator, /phi0: 0\.30, phi1: 2\.45/);
  assert.match(creator,
    /radii: Vec3\(x: 0\.109, y: 0\.138, z: 0\.116\)/);
  // Tighter crop: less background halo in the texture.
  assert.match(view, /\* 1\.45,/);
  assert.match(view, /locations: \[0, 0\.84, 1\]/);
});

test("no double glasses, no modeled mouth over photo", () => {
  assert.match(creator, /if o\.glasses && !hasPhoto \{/);
  assert.match(view, /options\.glasses = false/);
  assert.match(creator, /if !hasPhoto \{\s+m\.ellipsoid\(center: Vec3\(x: 0, y: 1\.588/);
  // Stubble/beard shell also stands down for a photo.
  assert.match(creator, /if hasPhoto \{[\s\S]{0,200}?\} else if o\.facialHair == \.stubble/);
});

test("lip-sync morphs the photo mouth itself", () => {
  assert.match(creator, /case none, mouth, eye, brow, photoMouth/);
  assert.match(creator, /tagMouth: true/);
  assert.match(creator, /case \("aa", \.photoMouth\):/);
  // Photo primitives carry morphs and binds.
  assert.match(creator,
    /photoPrimitives\.append\(meshPrimitive\([\s\S]{0,120}?withMorphs: true\)\)/);
  assert.match(creator, /photoNodes\.map \{ node in/);
});

test("jaw, ears, tie read natural", () => {
  assert.match(creator,
    /center: Vec3\(x: 0, y: 1\.595, z: 0\.010\)/);
  assert.match(creator,
    /radii: Vec3\(x: 0\.012, y: 0\.024, z: 0\.020\)/);
  // Navy tie, no burgundy block.
  assert.match(creator,
    /let tie = AvatarSwatch\(name: "Tie", r: 0\.07,/);
  assert.doesNotMatch(creator, /r: 0\.42,\s+g: 0\.08, b: 0\.14/);
});

test("version 0.100.18 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.18"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.18"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.18;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.18"').length - 1, 2);
});
