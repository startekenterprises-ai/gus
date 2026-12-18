/**
 * v0.94.1 (Glenn 2026-12-18 field report): creator
 * preview showed a giant face with "Full body"
 * selected; avatar did not look so good; voices all
 * visible; no describe text box on iPhone; Mac had
 * typing but fewer choices.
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
const settings = read("apps/ios/App/SettingsView.swift");
const stage = read("apps/ios/App/VRMStage/vrm-stage.js");
const stagePage = read("apps/ios/App/VRMStage/index.html");
const face = read("apps/ios/App/VRMFaceView.swift");
const macSidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");

test("framing: stage opens at the host's framing, full width capped", () => {
  assert.match(stagePage, /__gusFraming/);
  assert.match(stagePage, /URLSearchParams\(location\.search\)\.get\("framing"\)/);
  assert.match(stage, /gusInitFrame/);
  assert.match(stage, /Math\.min\(sz\.x,sz\.y\*\.58\)/);
  assert.match(face, /&framing=\\\(framing\)/);
  assert.match(face, /loadedFraming/);
});

test("proportions: human head, tapered torso, smoother mesh", () => {
  assert.match(creator, /radii: Vec3\(x: 0\.092, y: 0\.118, z: 0\.098\)/);
  assert.match(creator, /Torso taper \(v0\.94\.1\)/);
  assert.match(creator, /let lon = 28/);
  assert.match(creator, /let seg = 20/);
});

test("describe box: words set controls on-device, named back", () => {
  assert.match(view, /Describe what you want/);
  assert.match(view, /AvatarDescribeParser\.apply/);
  assert.match(creator, /enum AvatarDescribeParser/);
  for (const word of ["bald", "glasses", "stubble", "navy", "sneaker"]) {
    assert.ok(creator.includes(`"${word}`) || creator.includes(word), word);
  }
  assert.doesNotMatch(creator, /URLSession|https?:\/\/(?!vrm\.dev)/);
});

test("voices: pull-down with current + Hear, All voices stays", () => {
  assert.match(settings, /Menu \{/);
  assert.match(settings, /VoicePreviewButton\(\s*voice: kokoroVoice/);
  assert.match(settings, /DisclosureGroup\("All voices"\)/);
  assert.match(settings, /DisclosureGroup\("Personas with their own voice"\)/);
  assert.doesNotMatch(settings,
    /ForEach\(KokoroVoice\.simpleOptions\(current: kokoroVoice\)\) \{ voice in\s*VoiceChoiceRow/);
});

test("Mac parity: same creator file, choices, describe, create", () => {
  assert.equal(macCreator, creator);
  assert.match(macSidebar, /MacAvatarCreatorSection/);
  assert.match(macSidebar, /Create this avatar/);
  assert.match(macModel, /func createAvatar\(options: AvatarCreatorOptions\)/);
});

test("version 0.94.4 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.94.4"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.94.4"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.94.4;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.94.4"').length - 1, 2);
});
