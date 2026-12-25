/**
 * v0.94.7 (Glenn's Mac screenshot 2026-12-18): the
 * "Make me an avatar" sheet was dense, overlapping,
 * and truncated, with no photo upload/camera path.
 * Now an Avaturn-style stepped creator — Photos
 * (take OR upload, front/left/right), Body, Head,
 * Outfit, Glasses, Shoes, Action — in its own file,
 * with the photo-persona door and the ambiguous
 * photo-instead button gone from the sheet, the
 * .vrm door kept, and the draw-a-picture job
 * separated under its own plain label. Plus the
 * avatar-look fixes from Glenn's iPhone full-body
 * shot the same evening: bigger head, continuous
 * torso, elbow bend, shirt V + tie, seated pocket
 * square, larger face patch, thinner glasses,
 * sneaker shape, tapered hands.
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
const stepped = read(
  "hosts/mac-app/Sources/GusApp/MacAvatarCreatorView.swift");
const sidebar = read(
  "hosts/mac-app/Sources/GusApp/SidebarView.swift");
const model = read(
  "hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const plist = read("hosts/mac-app/Resources/Info.plist");
const pkg = read("hosts/mac-app/Package.swift");
const sheet = sidebar.slice(
  sidebar.indexOf("struct MakeAvatarView"));

test("stepped tabs with icons and labels, Photos first", () => {
  for (const label of ["Photos", "Body", "Head",
    "Outfit", "Glasses", "Shoes", "Action"]) {
    assert.match(stepped,
      new RegExp(`case \\w+ = "${label}"`), label);
  }
  for (const icon of ["camera", "figure.stand",
    "person.crop.circle", "tshirt", "eyeglasses",
    "shoeprints.fill", "hand.wave"]) {
    assert.ok(stepped.includes(`"${icon}"`), icon);
  }
  assert.match(stepped,
    /@State private var tab: MacAvatarCreatorTab = \.photos/);
  // SwiftPM globs Sources/GusApp: no file list to
  // update for the new view file.
  assert.match(pkg,
    /executableTarget\(name: "GusApp", path: "Sources\/GusApp"\)/);
});

test("photos either/or: take or upload, guidance, skip", () => {
  assert.match(stepped, /Text\("Take photos"\)/);
  assert.match(stepped, /Text\("Upload photos"\)/);
  assert.match(stepped, /your choice, neither is forced/);
  assert.match(stepped, /Look straight at the camera/);
  assert.match(stepped, /Turn your head left/);
  assert.match(stepped, /Turn your head right/);
  assert.match(stepped,
    /Button\("Skip photos \(preset only\)"\)/);
  assert.match(stepped, /tab = \.body/);
  assert.match(stepped, /"Retake"/);
  assert.match(stepped, /Button\("Remove"\)/);
  // Honest likeness + on-device copy.
  assert.match(stepped, /photos stay on this Mac/);
  assert.match(stepped, /not a cloud scan/);
  assert.match(stepped, /nothing is uploaded/);
});

test("camera: own controller instance, tap-gated, stops", () => {
  assert.match(stepped,
    /@StateObject private var camera = MacCameraController\(\)/);
  assert.match(stepped, /MacCameraPreviewView\(camera: camera\)/);
  assert.match(stepped, /camera\.turnOn\(\)/);
  assert.match(stepped, /camera\.turnOff\(\)/);
  assert.match(stepped, /camera\.latestFrame\(\)/);
  assert.match(stepped, /camera\.problem/);
  assert.match(stepped, /onDisappear \{ camera\.turnOff\(\) \}/);
  // No stage embed: WebKit WebGL verdict on this Mac.
  assert.doesNotMatch(stepped, /MacVRMStageView/);
  assert.match(stepped, /No live 3D preview on this Mac/);
  assert.match(stepped, /full-body avatar on your iPhone/);
});

test("upload: NSOpenPanel per slot, bounded decode", () => {
  assert.match(stepped, /NSOpenPanel\(\)/);
  assert.match(stepped, /panel\.allowedContentTypes = \[\.image\]/);
  assert.match(stepped, /maxRawBytes = 25_000_000/);
  assert.match(stepped, /maxPixelSize = 1024/);
  assert.match(stepped, /CGImageSourceCreateThumbnailAtIndex/);
  assert.match(stepped,
    /kCGImageSourceCreateThumbnailWithTransform/);
  // Center-crop square 512 PNG into the photo fields.
  assert.match(stepped, /width: 512, height: 512/);
  assert.match(stepped, /options\.facePhotoJPEG = data/);
  assert.match(stepped, /options\.leftPhotoJPEG = data/);
  assert.match(stepped, /options\.rightPhotoJPEG = data/);
});

test("steps carry the choices; create off main actor", () => {
  assert.match(stepped, /struct MacAvatarBodyTab/);
  assert.match(stepped, /struct MacAvatarHeadTab/);
  assert.match(stepped, /struct MacAvatarOutfitTab/);
  assert.match(stepped, /struct MacAvatarGlassesTab/);
  assert.match(stepped, /struct MacAvatarShoesTab/);
  assert.match(stepped, /struct MacAvatarActionTab/);
  assert.match(stepped, /AvatarDescribeParser\.apply/);
  assert.match(stepped, /Slider\(value: \$options\.build/);
  assert.match(stepped, /Toggle\("Wear glasses"/);
  assert.match(stepped, /"Create this avatar"/);
  assert.match(stepped, /Task\.detached/);
  assert.match(stepped, /AvatarCreator\.makeVRM\(snapshot\)/);
  assert.match(stepped, /model\.saveCreatedAvatar\(data: data\)/);
  assert.match(model, /func saveCreatedAvatar\(data: Data\)/);
  assert.match(model,
    /func createAvatar\(options: AvatarCreatorOptions\)/);
  // Preset pick keeps photos and action.
  assert.match(stepped, /next\.facePhotoJPEG = options\.facePhotoJPEG/);
  assert.match(stepped, /next\.action = options\.action/);
});

test("action enum stored in asset extras, both writers", () => {
  assert.match(creator,
    /enum AvatarAction: String, CaseIterable, Identifiable, Sendable/);
  for (const action of ["idle", "wave", "bow",
    "nod", "spin"]) {
    assert.match(creator,
      new RegExp(`case ${action}\\n`), action);
  }
  assert.match(creator,
    /var action: AvatarAction = \.idle/);
  assert.match(creator,
    /"extras": \["gusAction": o\.action\.rawValue\]/);
  assert.equal(macCreator, creator);
  assert.match(stepped, /stored inside the avatar file/);
});

test("sheet: creator, .vrm kept, draw job separated", () => {
  assert.match(sheet, /MacAvatarCreatorView\(model: model\)/);
  assert.match(sheet,
    /Button\("Use your own 3D model \(\.vrm\)…"\)/);
  assert.match(sheet, /Remove custom model/);
  assert.match(sheet,
    /Text\("Or ask GUS to draw a picture avatar"\)/);
  assert.match(sheet, /Button\("Cancel"\)/);
  assert.match(sheet, /ScrollView/);
  assert.match(sheet, /\.frame\(width: 640, height: 720\)/);
  assert.match(sheet,
    /\.fixedSize\(horizontal: false,/);
  // Gone from this sheet (and the whole sidebar):
  // the photo-persona door, the ambiguous photo
  // button, and the old dense section.
  assert.doesNotMatch(sheet, /New persona from a photo/);
  assert.doesNotMatch(sheet, /Use a photo instead/);
  assert.doesNotMatch(sidebar, /MacAvatarCreatorSection/);
  assert.doesNotMatch(sidebar, /struct PhotoPersonaView/);
  // The draw job sits below the creator.
  assert.ok(sheet.indexOf("MacAvatarCreatorView")
    < sheet.indexOf("Or ask GUS to draw"));
});

test("camera permission copy covers avatar photos", () => {
  assert.match(plist, /NSCameraUsageDescription/);
  assert.match(plist, /only when you tap/);
  assert.match(plist, /stay on this Mac/);
});

test("look: head ~1/7, lathed torso, narrower hips", () => {
  // Head height 0.264 m on a ~1.81 m figure.
  assert.match(creator,
    /let headRadii = Vec3\(x: 0\.110, y: 0\.140, z: 0\.114\)/);
  assert.match(creator, /~1\/7 of the ~1\.81 m figure/);
  // One continuous lathe, not stacked ellipsoids:
  // shoulders rx 0.172, waist 0.138, hips 0.146.
  assert.match(creator, /mutating func lathe\(/);
  assert.match(creator, /\(y: 1\.40, rx: 0\.172 \* w/);
  assert.match(creator, /\(y: 1\.10, rx: 0\.138 \* w/);
  assert.match(creator, /\(y: 0\.98, rx: 0\.146 \* w/);
  assert.doesNotMatch(creator, /0\.205 \* w/);
});

test("look: shirt V, contrasting tie, seated square", () => {
  assert.match(creator, /mutating func frontStrip\(/);
  assert.match(creator, /Shirt V, tie, pocket square/);
  // Tie wider than the old 0.038 slab; navy since
  // v0.94.18 (burgundy read as a red block).
  assert.match(creator, /halfWidth: 0\.021/);
  assert.match(creator, /let tie = AvatarSwatch\(name: "Tie", r: 0\.07,/);
  assert.match(creator, /Tie knot at the collar/);
  // Pocket square on the chest surface, z 0.088.
  assert.match(creator,
    /x: 0\.092 \* w, y: 1\.375, z: 0\.088/);
});

test("look: elbow bend, tapered hand, sneaker", () => {
  // Forearm bends forward in bind geometry; the
  // stage's z-rotation lowering keeps the bend.
  assert.match(creator,
    /to: Vec3\(x: side \* 0\.74, y: 1\.46, z: 0\.085\)/);
  assert.match(creator, /radius: 0\.054 \* w, color: outfit/);
  assert.match(creator, /radius: 0\.044 \* w/);
  assert.match(creator, /thumb hint/);
  assert.match(creator, /Shirt cuff at the wrist/);
  // Sneaker: light sole strip, toe box, laces.
  assert.match(creator, /name: "Sole"/);
  assert.match(creator,
    /size: Vec3\(x: 0\.105, y: 0\.036, z: 0\.27\)/);
  assert.match(creator, /for laceZ in \[0\.06, 0\.09, 0\.12\]/);
});

test("look: bigger face patch, thinner glasses", () => {
  assert.match(creator,
    /radii: Vec3\(x: 0\.109, y: 0\.138, z: 0\.116\),\s+bone: head, thetaSpan: 2\.35/);
  assert.match(creator, /phi0: Double = 0\.45/);
  assert.match(creator, /phi1: Double = 2\.30/);
  // Frame bars 0.0035 thick on the eye line.
  assert.match(creator, /y: 0\.0035, z: 0\.004/);
  assert.match(creator, /eye line y 1\.692/);
});

test("version 0.100.15 in every spot", () => {
  assert.ok(read("package.json")
    .includes('"version": "0.100.15"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.15"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(
    pbx.split("MARKETING_VERSION = 0.100.15;").length - 1, 8);
  assert.equal(
    read("site-facts.json").split('"0.100.15"').length - 1, 2);
});
