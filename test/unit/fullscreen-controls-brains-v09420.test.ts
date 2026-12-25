/**
 * v0.95.1 (Glenn field report 2026-12-19): full-screen
 * avatar popup expands to all controls (glasses adjust,
 * camera, Vision quality, auto-start Vision); camera PiP
 * steps aside while glasses/eyeballs carry the picture;
 * one auto-start Vision toggle (Settings + full-screen);
 * three recommended brains, all vision (Everyday default,
 * Smarter, Open uncensored), Smartest text-only to Advanced.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const call = read("apps/ios/App/CallView.swift");
const session = read("apps/ios/Shared/CallSession.swift");
const vision = read("apps/ios/Shared/VisionEngine.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const manifest = read("apps/ios/Shared/ModelManifest.swift");
const mac = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");

test("full-screen popup expands to all controls", () => {
  assert.ok(call.includes("avatarOnlyControlsExpanded"));
  assert.ok(call.includes('"All controls"'));
  assert.ok(call.includes("avatarOnlyExpandedControls"));
  assert.ok(call.includes("eyeAdjustRow"));
  assert.ok(call.includes("watchControlsRow"));
  assert.ok(call.includes("watchQualityRow"));
  assert.match(call, /ScrollView \{[\s\S]*?avatarOnlyExpandedControls|avatarOnlyExpandedControls[\s\S]*?ScrollView/);
});

test("camera PiP hides while glasses carry the picture in full screen", () => {
  assert.ok(call.includes("if call.watchOn && !eyeReflectionActive"));
});

test("auto-start Vision: one toggle, two doors, starts at live", () => {
  assert.ok(vision.includes('"gus.vision.autoStartOnCall"'));
  assert.ok(settings.includes('Toggle("Start Vision automatically on calls"'));
  // v0.100.11: ONE home — Settings only, no call-screen copy.
  assert.ok(!call.includes('Toggle("Start Vision automatically on calls"'));
  assert.ok(session.includes("maybeAutoStartVision()"));
  assert.ok(session.includes("!dogSessionActive"));
  assert.equal(session.split("maybeAutoStartVision()").length - 1, 3);
});

test("three recommended brains, all vision; Smartest in Advanced", () => {
  assert.ok(manifest.includes(
    "basicsEntries: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision]"));
  assert.ok(manifest.includes(
    "advancedEntries: [ModelDownloadEntry] = [brainSmarter, brainVisionLegacy,"));
  assert.ok(manifest.includes('plainName: "Smarter uncensored vision"'));
  assert.ok(settings.includes("Recommended — all three can see"));
  assert.ok(!mac.includes('basicsCard(name: "Smartest (text only)"'));
});

test("version 0.100.11 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.11"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.11"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.11;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.11"').length - 1, 2);
});
