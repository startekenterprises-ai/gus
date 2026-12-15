/**
 * v0.92.20: Glenn's field report — board fullscreen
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
  assert.match(watchView, /\.system\(size: size, weight: weight, design: design\)/);
});

test("X: maximum close + honest crown truth", () => {
  assert.match(watchModel, /watchOS gives no app a way to quit/);
  assert.match(watchModel, /Press the Digital Crown to leave GUS/);
  assert.match(watchModel, /chirpPlayer\?\.stop\(\)/);
  assert.match(watchModel, /stopBoardSession\(\)/);
  assert.match(watchView, /\.frame\(width: 44, height: 44\)/);
  assert.match(watchView, /\.zIndex\(10\)/);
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

test("Settings: search top, version pinned, Save not Edit, shelves", () => {
  assert.match(settings, /placement: \.navigationBarDrawer\(displayMode: \.always\)/);
  assert.match(settings, /\.safeAreaInset\(edge: \.top\)/);
  assert.match(settings, /GUS v\\\(bundleVersion\)/);
  assert.doesNotMatch(settings, /EditButton\(\)/);
  assert.match(settings, /Button\("Save"\)/);
  assert.match(settings, /Changes save as you make them/);
  assert.match(settings, /func shelfHeader/);
  // Exactly one version display in SettingsView.
  assert.equal((settings.match(/GUS v\\\(bundleVersion\)/g) ?? []).length, 1);
});

test("version 0.92.20 in every spot", () => {
  for (const p of ["package.json", "site-facts.json", "packages/shared/src/version.ts"]) {
    assert.match(read(p), /0\.92\.20/, p);
  }
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.92\.20;/g) ?? []).length, 8);
});
