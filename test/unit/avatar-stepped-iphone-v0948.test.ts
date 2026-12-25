/**
 * v0.94.18: the iPhone avatar creator gets the same
 * Avaturn-style stepped tabs the Mac sheet got in
 * v0.94.7 — Photos → Body → Head → Outfit → Glasses
 * → Shoes → Action, starting on Photos — instead of
 * one long scroll. The live preview stage and the
 * framing picker stay pinned above the tabs (the
 * full-body preview is the iPhone's advantage), and
 * Preview / Use / Export stay below them. The Action
 * step picks options.action (stored in the file
 * extras since v0.94.7) and "Try it" plays it on the
 * preview stage. Everything else is the v0.94.0–
 * v0.94.6 behavior, unmoved: crash-safe deferred
 * init, either/or photos, library save on Use,
 * describe box, export ShareLink, cancel restore.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const view = read("apps/ios/App/AvatarCreatorView.swift");
const macView = read(
  "hosts/mac-app/Sources/GusApp/MacAvatarCreatorView.swift");
const creator = read("apps/ios/App/AvatarCreator.swift");

test("step tabs mirror the Mac labels, icons, order", () => {
  const labels = ["Photos", "Body", "Head", "Outfit",
    "Glasses", "Shoes", "Action"];
  const cases = ["photos", "body", "head", "outfit",
    "glasses", "shoes", "action"];
  let last = -1;
  for (let i = 0; i < labels.length; i++) {
    const needle = `case ${cases[i]} = "${labels[i]}"`;
    assert.ok(view.includes(needle), needle);
    // Same declaration on the Mac sheet.
    assert.ok(macView.includes(needle), `mac ${needle}`);
    const at = view.indexOf(needle);
    assert.ok(at > last, `order ${labels[i]}`);
    last = at;
  }
  for (const icon of ["camera", "figure.stand",
    "person.crop.circle", "tshirt", "eyeglasses",
    "shoeprints.fill", "hand.wave"]) {
    assert.ok(view.includes(`"${icon}"`), icon);
    assert.ok(macView.includes(`"${icon}"`), `mac ${icon}`);
  }
  assert.match(view,
    /enum AvatarCreatorTab: String, CaseIterable,/);
  // Opens on Photos, like the Mac sheet.
  assert.match(view,
    /@State private var tab: AvatarCreatorTab = \.photos/);
});

test("tab bar: scroll chips, selected, accessible", () => {
  assert.match(view,
    /ScrollView\(\.horizontal, showsIndicators: false\)/);
  assert.match(view, /ForEach\(AvatarCreatorTab\.allCases\)/);
  assert.match(view, /Image\(systemName: step\.icon\)/);
  assert.match(view, /Text\(step\.rawValue\)/);
  assert.match(view, /tab == step\s*\? Color\.accentColor/);
  assert.match(view,
    /\.accessibilityLabel\("Step: \\\(step\.rawValue\)"\)/);
  assert.match(view, /\.isSelected/);
});

test("preview + framing pinned above tabs, actions below", () => {
  const body = view.slice(view.indexOf("var body: some View"),
    view.indexOf(".photosPicker"));
  const order = ["introText", "previewStage",
    "framingPicker", "tabBar", "tabContent",
    "actionButtons"];
  let last = -1;
  for (const name of order) {
    const at = body.indexOf(name);
    assert.ok(at > last, name);
    last = at;
  }
  // The old long scroll is gone from the body.
  for (const gone of ["presetPicker", "describeBox",
    "photoSlots", "appearanceControls", "outfitControls",
    "buildControls"]) {
    assert.ok(!body.includes(gone), gone);
  }
  // Preview / Use / Export still always visible below.
  assert.match(view, /Label\("Preview", systemImage: "eye"\)/);
  assert.match(view, /Use this avatar/);
  assert.match(view, /ShareLink\(item: exportURL\)/);
  assert.match(view, /Export \.vrm/);
});

test("each step is its own split view (type-check lesson)", () => {
  for (const step of ["photosTab", "bodyTab", "headTab",
    "outfitTab", "glassesTab", "shoesTab", "actionTab"]) {
    assert.match(view,
      new RegExp(`private var ${step}: some View`), step);
  }
  assert.match(view, /@ViewBuilder\s+private var tabContent/);
  assert.match(view, /switch tab \{/);
});

test("photos step: either/or, slots, remove, skip to Body", () => {
  assert.match(view,
    /Text\("Take selfies"\)\.tag\("selfies"\)/);
  assert.match(view,
    /Text\("Upload photos"\)\.tag\("upload"\)/);
  assert.match(view, /Start guided selfies/);
  assert.match(view, /photoSlotView\("Front"/);
  assert.match(view, /photoSlotView\("Left side"/);
  assert.match(view, /photoSlotView\("Right side"/);
  assert.match(view, /Button\("Remove photos"/);
  assert.match(view,
    /Button\("Skip photos \(preset only\)"\)/);
  assert.match(view, /func skipPhotos\(\)/);
  assert.match(view, /tab = \.body/);
  // Honest likeness copy retained.
  assert.match(view, /photos stay on this iPhone/);
  assert.match(view, /not a cloud-generated scan/);
  assert.match(view, /Your choice; nothing is forced/);
  assert.match(view, /front is required, sides are optional/);
});

test("body/head/outfit/glasses/shoes slices", () => {
  // Body: preset + build/height sliders + skin tone.
  const bodyTab = view.slice(view.indexOf("private var bodyTab"),
    view.indexOf("private var headTab"));
  assert.match(bodyTab, /presetPicker/);
  assert.match(bodyTab, /buildControls/);
  assert.match(bodyTab, /"Skin tone"/);
  assert.match(view, /Slider\(value: \$options\.build/);
  assert.match(view, /Slider\(value: \$options\.height/);
  // Head: hair style/color, facial hair, describe box.
  const headTab = view.slice(view.indexOf("private var headTab"),
    view.indexOf("private var outfitTab"));
  assert.match(headTab, /headControls/);
  assert.match(headTab, /describeBox/);
  assert.match(view, /Picker\("Hair", selection: \$options\.hairStyle\)/);
  assert.match(view, /"Hair color"/);
  assert.match(view,
    /Picker\("Facial hair",\s+selection: \$options\.facialHair\)/);
  assert.match(view, /Describe what you want/);
  assert.match(view, /AvatarDescribeParser\.apply/);
  // Outfit: picker + color, no shoe row anymore.
  const outfit = view.slice(
    view.indexOf("private var outfitControls"),
    view.indexOf("private var buildControls"));
  assert.match(outfit,
    /Picker\("Outfit", selection: \$options\.outfit\)/);
  assert.match(outfit, /"Outfit color"/);
  assert.doesNotMatch(outfit, /Shoe color/);
  // Glasses: toggle + plain copy.
  assert.match(view, /Toggle\("Glasses", isOn: \$options\.glasses\)/);
  assert.match(view, /leaving this off avoids doubling them/);
  // Shoes: shoe color swatches.
  const shoesTab = view.slice(view.indexOf("private var shoesTab"),
    view.indexOf("private var actionTab"));
  assert.match(shoesTab, /"Shoe color"/);
  assert.match(shoesTab, /\$options\.shoeColorIndex/);
});

test("action step: picker, stored copy, Try it wiring", () => {
  assert.match(view,
    /Picker\("Action", selection: \$options\.action\)/);
  assert.match(view, /ForEach\(AvatarAction\.allCases\)/);
  for (const label of ["Idle", "Wave", "Bow", "Nod",
    "Spin"]) {
    assert.ok(view.includes(`return "${label}"`), label);
  }
  assert.match(view, /stored inside the avatar file/);
  assert.match(creator,
    /"extras": \["gusAction": o\.action\.rawValue\]/);
  // Picking regenerates so the stored file matches.
  assert.match(view,
    /\.onChange\(of: options\.action\) \{ _, _ in\s+regenerate\(\)/);
  // Try it bumps the sequence; idle plays nothing.
  assert.match(view, /Label\("Try it", systemImage: "hand\.wave"\)/);
  assert.match(view, /actionSeq \+= 1/);
  assert.match(view, /@State private var actionSeq = 0/);
  assert.match(view,
    /actionName: options\.action == \.idle\s+\? nil : options\.action\.rawValue/);
  assert.match(view, /actionSeq: actionSeq,/);
  assert.doesNotMatch(view, /actionName: nil,/);
  assert.match(view, /options\.action == \.idle\)/);
});

test("preset pick preserves photos and action", () => {
  assert.match(view, /let action = options\.action/);
  assert.match(view, /options\.action = action/);
  assert.match(view, /options\.facePhotoJPEG = photo/);
  assert.match(view, /options\.leftPhotoJPEG = left/);
  assert.match(view, /options\.rightPhotoJPEG = right/);
  assert.match(view,
    /keeps your photos and your chosen action/);
});

test("deferred init + crash hardening pins intact", () => {
  // Placeholder first; stage only after preview.
  assert.match(view, /if previewed \{\s+stageView/);
  assert.match(view, /Your avatar will appear here/);
  assert.match(view, /Making your avatar…/);
  // No store in init, generation deferred + off main.
  assert.doesNotMatch(view,
    /@ObservedObject[^\n]*\n[^\n]*CustomAvatarStore/);
  assert.doesNotMatch(view, /@StateObject/);
  assert.match(view, /Deferred past first frame/);
  assert.match(view, /Task\.sleep/);
  assert.match(view, /generationToken/);
  assert.match(view, /guard token == generationToken/);
  assert.match(view, /Task\.detached/);
  assert.match(view, /AvatarCreator\.makeVRM\(snapshot\)/);
  // Photo codec + Vision face texture untouched.
  assert.match(view, /enum AvatarPhotoCodec/);
  assert.match(view, /maxRawBytes = 25_000_000/);
  assert.match(view, /VNDetectFaceRectanglesRequest/);
  assert.match(view, /faceTexturePNG\(from: image\)/);
});

test("library save, cancel restore, export retained", () => {
  assert.match(view, /AvatarLibraryStore\.shared\.add/);
  assert.match(view, /setDefault\(entry\.id\)/);
  assert.match(view, /func cancel\(\)/);
  assert.match(view, /restoreBackup\(\)/);
  assert.match(view, /importModel\(data: backup\)/);
  assert.match(view, /my-gus-avatar\.vrm/);
  assert.match(view, /Made on this iPhone/);
  assert.match(view, /fully original StarTek meshes/);
});

test("version 0.100.16 in every spot", () => {
  assert.ok(read("package.json")
    .includes('"version": "0.100.16"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.16"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(
    pbx.split("MARKETING_VERSION = 0.100.16;").length - 1, 8);
  assert.equal(
    read("site-facts.json").split('"0.100.16"').length - 1, 2);
});
