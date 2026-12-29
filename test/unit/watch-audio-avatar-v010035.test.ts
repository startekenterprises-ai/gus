/**
 * v0.100.36 watch audio deep fix + imported avatar
 * presentation (Glenn field .34: Speaking, crown
 * 100%, no voice; chirps faint; layered text;
 * imported face large/cropped).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
const root = read("apps/ios/Watch/WatchRootView.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const store = read("apps/ios/App/CustomAvatarStore.swift");
const face = read("apps/ios/App/VRMFaceView.swift");
const settings = read("apps/ios/App/SettingsView.swift");

test("system volume named, crown is app volume only", () => {
  assert.ok(model.includes("outputVolume < 0.15"));
  assert.ok(model.includes("Watch system volume is low"));
  assert.ok(model.includes("sysVol="));
  assert.ok(model.includes("route="));
});

test("silent persona file falls back to loud watch voice", () => {
  assert.ok(model.includes("audio-silent peak="));
  assert.ok(model.includes("meterPeak < -40")); // .36 earlier guard
  assert.ok(model.includes("max(callVolume, 0.9)"));
  assert.ok(model.includes("audio-file bytes="));
});

test("chirps audible, close tone last, mic waits", () => {
  assert.ok(model.includes("envelope * 0.9 * 32_767"));
  assert.ok(model.includes("max(callVolume, 0.85)"));
  assert.ok(model.indexOf("recorder.stop()") < model.indexOf("playCloseTone() }"));
  assert.ok(model.includes("deadline: .now() + 0.6"));
});

test("play test sound diagnostic on status page", () => {
  assert.ok(model.includes("func playTestSound()"));
  assert.ok(root.includes("Play test sound"));
  assert.ok(root.includes("testSoundNote"));
});

test("one solid speaking card, layers suppressed", () => {
  assert.ok(view.includes("speakingCard"));
  assert.ok(view.includes("model.phase != .speaking"));
  assert.ok(view.includes("Color.black.opacity(0.94)"));
});

test("imported avatar head+shoulders fit, sharp", () => {
  assert.ok(store.includes("let side: CGFloat = 512"));
  assert.ok(store.includes("cropSide")); // .36 square crop supersedes .35 fit
  assert.ok(store.includes("compressionQuality: 0.92"));
  assert.ok(face.includes("config.snapshotWidth = 1024"));
  assert.ok(settings.includes("re-import a higher-resolution .vrm"));
  assert.ok(handler.includes("min(4, 0.97 / peak)"));
});

test("version 0.100.36 build 112 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.36"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.36;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 113;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.36"').length - 1, 2);
});
