/**
 * v0.94.0 (Glenn 2026-12-18, "make it so, engage"):
 * Avatar Creator Tier 1 — presets + sliders in
 * Settings → Voice, procedural VRM 1.0 writer in
 * pure Swift, live preview on the real stage,
 * "Use this avatar" + "Export .vrm". Founder preset
 * is Glenn's look: bald, glasses, light stubble,
 * navy suit + tie + pocket square, white sneakers.
 * Made on the iPhone, fully original StarTek meshes,
 * no cloud, no license strings.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const creator = read("apps/ios/App/AvatarCreator.swift");
const view = read("apps/ios/App/AvatarCreatorView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const store = read("apps/ios/App/CustomAvatarStore.swift");

test("writer: binary glTF with VRMC_vrm 1.0 extension", () => {
  assert.match(creator, /"VRMC_vrm"/);
  assert.match(creator, /"specVersion": "1\.0"/);
  assert.match(creator, /Data\("glTF"\.utf8\)/);
  assert.match(creator, /"JSON"\.utf8/);
  assert.match(creator, /"BIN\\0"\.utf8/);
  assert.match(creator, /extensionsUsed/);
});

test("writer: full humanoid bone list, T-pose rig", () => {
  for (const bone of [
    "hips", "spine", "chest", "neck", "head",
    "leftEye", "rightEye",
    "leftShoulder", "leftUpperArm", "leftLowerArm", "leftHand",
    "rightShoulder", "rightUpperArm", "rightLowerArm", "rightHand",
    "leftUpperLeg", "leftLowerLeg", "leftFoot",
    "rightUpperLeg", "rightLowerLeg", "rightFoot",
  ]) {
    assert.ok(creator.includes(`name: "${bone}"`), bone);
  }
  assert.match(creator, /"humanBones": humanBones/);
  assert.match(creator, /inverseBindMatrices/);
  assert.match(creator, /JOINTS_0/);
  assert.match(creator, /WEIGHTS_0/);
});

test("writer: expression morphs aa/ih/ou/ee/oh/blink/happy bound", () => {
  assert.match(
    creator,
    /expressionNames = \[\s*"aa", "ih", "ou", "ee", "oh", "blink", "happy",\s*\]/);
  assert.match(creator, /morphTargetBinds/);
  assert.match(creator, /"expressions": \["preset": preset\]/);
  assert.match(creator, /targetNames/);
});

test("writer: permissive meta — yours commercially, no strings", () => {
  assert.match(creator, /"authors": \["StarTek"\]/);
  assert.match(creator, /"avatarPermission": "everyone"/);
  assert.match(creator, /"commercialUsage": "corporation"/);
  assert.match(creator, /"creditNotation": "unnecessary"/);
  assert.match(creator, /"allowRedistribution": true/);
  assert.match(creator, /allowModificationRedistribution/);
});

test("presets: Founder is Glenn's look, plus Casual and Executive", () => {
  assert.match(creator, /presetName: "Founder"/);
  assert.match(creator, /presetName: "Casual"/);
  assert.match(creator, /presetName: "Executive"/);
  // Founder: bald + glasses + stubble + suit.
  const founder = creator.slice(
    creator.indexOf('presetName: "Founder"'),
    creator.indexOf('presetName: "Casual"'));
  assert.match(founder, /hairStyle: \.bald/);
  assert.match(founder, /glasses: true/);
  assert.match(founder, /facialHair: \.stubble/);
  assert.match(founder, /outfit: \.suit/);
  // Navy outfit (index 0) and white shoes (index 0).
  assert.match(founder, /outfitColorIndex: 0/);
  assert.match(founder, /shoeColorIndex: 0/);
  assert.match(creator, /name: "Navy", r: 0\.07, g: 0\.13, b: 0\.34/);
  assert.match(creator, /name: "White", r: 0\.96/);
  // Suit parts: shirt, tie, pocket square.
  assert.match(creator, /pocket square/i);
});

test("controls: skin, hair+color, glasses, facial hair, outfit+color, shoes, build, height", () => {
  assert.match(view, /Skin tone/);
  assert.match(view, /Picker\("Hair"/);
  assert.match(view, /Hair color/);
  assert.match(view, /Toggle\("Glasses"/);
  assert.match(view, /Picker\("Facial hair"/);
  assert.match(view, /Picker\("Outfit"/);
  assert.match(view, /Outfit color/);
  assert.match(view, /Shoe color/);
  assert.match(view, /Slider\(value: \$options\.build/);
  assert.match(view, /Slider\(value: \$options\.height/);
  for (const style of ["Bald", "Short", "Long",
                       "None", "Stubble", "Beard",
                       "Suit", "Casual"]) {
    assert.ok(creator.includes(`= "${style}"`), style);
  }
});

test("preview on the real stage; Use saves; Export shares .vrm", () => {
  assert.match(view, /VRMFaceView\(/);
  assert.match(view, /framing: framing/);
  assert.match(view, /Button\("Preview"|Label\("Preview"/);
  assert.match(view, /Use this avatar/);
  assert.match(view, /Export \.vrm/);
  assert.match(view, /ShareLink\(item: exportURL\)/);
  assert.match(view, /importModel\(data: data\)/);
  // Cancel restores whatever custom avatar was there.
  assert.match(view, /restoreBackup/);
});

test("copy: made on this iPhone, original meshes, yours commercially", () => {
  assert.match(view, /Made on this iPhone/);
  assert.match(view, /fully original StarTek meshes/);
  assert.match(view, /no cloud, no account, no license strings/);
  assert.match(view, /yours to use commercially/);
  assert.match(settings, /Create my avatar…/);
  assert.match(settings, /AvatarCreatorView\(\)/);
});

test("store: importModel(data:) reuses validation", () => {
  assert.match(store, /func importModel\(data: Data\) -> String\?/);
  assert.match(store, /return importModel\(data: data\)/);
  assert.match(store, /validationProblem\(in: data\)/);
});

test("creator files make no network calls", () => {
  for (const src of [creator, view]) {
    assert.doesNotMatch(src, /URLSession/);
    assert.doesNotMatch(src, /https?:\/\/(?!vrm\.dev\/licenses)/);
    assert.doesNotMatch(src, /import Network/);
  }
});

test("version 0.100.11 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.11"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.11"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.11;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.11"').length - 1, 2);
});
