/**
 * v0.94.6 (Glenn 2026-12-18): guided front/left/
 * right selfies OR uploaded photos — explicit
 * either/or, neither forced, same generation path.
 * Face-detected feathered likeness, side patches.
 * Honest copy: photo-textured, on-device, not a
 * cloud hyperreal scan.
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

test("either/or photo source, equal prominence, plain copy", () => {
  assert.match(view, /Text\("Take selfies"\)\.tag\("selfies"\)/);
  assert.match(view, /Text\("Upload photos"\)\.tag\("upload"\)/);
  assert.match(view, /front is required, sides are optional/);
  assert.match(view, /Your choice; nothing is forced/);
  assert.match(view, /photos stay on this iPhone/);
  assert.match(view, /not a cloud-generated scan/);
});

test("guided sequence front/left/right with guidance and retake", () => {
  assert.match(view, /struct GuidedSelfieView/);
  assert.match(view, /Look straight at the camera/);
  assert.match(view, /Turn your head left/);
  assert.match(view, /Turn your head right/);
  assert.match(view, /Skip this side/);
  assert.match(view, /Button\("Retake"\)/);
  assert.match(view, /cameraOverlayView/);
  assert.match(view, /cameraDevice = \.front/);
  assert.match(view, /acceptGuidedPhotos/);
});

test("same generation path for selfies and uploads", () => {
  // Both doors land in acceptPhoto -> face texture
  // -> regenerate; guided just calls it per slot.
  assert.match(view, /photoSlot = slot\s+acceptPhoto\(image\)/);
  assert.match(view, /faceTexturePNG\(from: image\)/);
});

test("face-detected feathered texture, center fallback", () => {
  assert.match(view, /import Vision/);
  assert.match(view, /VNDetectFaceRectanglesRequest/);
  assert.match(view, /drawRadialGradient/);
  assert.match(view, /destinationIn/);
  assert.match(view, /pngData\(\)/);
});

test("side photo patches in the writer, Mac copy in sync", () => {
  assert.match(creator, /leftPhotoJPEG/);
  assert.match(creator, /rightPhotoJPEG/);
  assert.match(creator, /thetaCenter: Double\.pi \/ 2 \+ 0\.98/);
  assert.match(creator, /thetaCenter: Double\.pi \/ 2 - 0\.98/);
  assert.match(creator, /"alphaMode": "BLEND"/);
  assert.equal(macCreator, creator);
});

test("camera permission copy covers guided selfies", () => {
  assert.match(plist, /NSCameraUsageDescription/);
  assert.match(plist, /Create my avatar/);
  assert.match(plist, /stay on this iPhone/);
});

test("version 0.100.16 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.16"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.16"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.16;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.16"').length - 1, 2);
});
