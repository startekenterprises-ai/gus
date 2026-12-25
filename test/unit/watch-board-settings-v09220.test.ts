/**
 * v0.93.0: Glenn's field report — board fullscreen
 * restored, slideable pills not arrows, board font
 * options, X maximum close (watchOS cannot quit),
 * Watch settings photo crash, iPhone Settings
 * search top / no Edit / version pinned top.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const watchFace = read("apps/ios/App/WatchFaceView.swift");

test("board: slideable pills, no arrows, no truncation", () => {
  assert.match(watchView, /ScrollView\(\.horizontal, showsIndicators: false\)/);
  assert.match(watchView, /ScrollViewReader/);
  assert.match(watchView, /\.fixedSize\(\)/);
  assert.doesNotMatch(watchView, /Previous board mode/);
  assert.doesNotMatch(watchView, /chevron\.left/);
});

test("board: single tap fullscreen, tap again controls, double tap call", () => {
  assert.match(watchView, /boardSingleTap \{ fullScreen = true \}/);
  assert.match(watchView, /boardSingleTap \{ fullScreen = false \}/);
  assert.match(watchView, /TapGesture\(count: 2\)/);
  assert.match(watchView, /Tap for full screen · double-tap to call/);
});

test("board font options sync phone -> snapshot -> wrist", () => {
  for (const k of ["boardFontFamily", "boardFontSize", "boardFontWeight"]) {
    assert.match(watchFace, new RegExp(k));
    assert.match(read("apps/ios/WatchShared/WatchSnapshot.swift"), new RegExp(k));
    assert.match(read("apps/ios/App/WatchSnapshotBuilder.swift"), new RegExp(k));
    assert.match(watchView, new RegExp(`snapshot\\?\\.${k}`));
  }
  assert.match(watchFace, /Display board font/);
  assert.match(watchView, /IconformFont\.board\(/);
  assert.match(read("apps/ios/Watch/IconformFont.swift"), /\.system\(size: size, weight: w, design: design\)/);
});

test("no X; honest crown truth in Watch Settings (v0.93.8)", () => {
  assert.doesNotMatch(watchView, /xmark/);
  assert.match(watchView,
    /To leave GUS, press the Digital Crown/);
  assert.match(watchView, /no X to hunt for/);
});

test("photo crash: no shared() picker anywhere, usage strings present", () => {
  for (const f of ["apps/ios/App/WatchFaceView.swift",
                   "apps/ios/App/ChatView.swift",
                   "apps/ios/App/CallView.swift"]) {
    assert.doesNotMatch(read(f), /photoLibrary: \.shared\(\)/, f);
  }
  const plist = read("apps/ios/Info.plist");
  assert.match(plist, /NSPhotoLibraryUsageDescription/);
  assert.match(plist, /NSPhotoLibraryAddUsageDescription/);
});

test("Settings: search top, version pinned, X not Save, rooms (v0.93.8)", () => {
  assert.match(settings, /placement: \.navigationBarDrawer\(displayMode: \.always\)/);
  assert.match(settings, /GUS v\\\(bundleVersion\)/);
  assert.doesNotMatch(settings, /EditButton\(\)/);
  assert.doesNotMatch(settings, /Button\("Save"\)/); assert.match(settings, /xmark\.circle\.fill/);
  assert.match(settings, /Changes apply as you make them/);
  assert.match(settings, /func shelfHeader/);
  // Exactly one version display in SettingsView.
  assert.equal((settings.match(/GUS v\\\(bundleVersion\)/g) ?? []).length, 1);
});

test("version 0.100.14 in every spot", () => {
  for (const p of ["package.json", "site-facts.json", "packages/shared/src/version.ts"]) {
    assert.match(read(p), /0\.100\.14/, p);
  }
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.14;/g) ?? []).length, 8);
});
