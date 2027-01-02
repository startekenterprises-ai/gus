/**
 * v0.93.8 (watch theme, Glenn 2026-12-17): the X is
 * gone from the watch call screen (it was in the way
 * and only dropped him on the board; the Digital
 * Crown is the exit), and the board-image pick can
 * no longer jetsam the phone — ImageIO thumbnail
 * decode to 800 px off the main actor, raw pick
 * capped at 25 MB with a plain-words note. Pins:
 * no shared-library photo picker anywhere in the
 * iOS tree, both photo usage strings in Info.plist,
 * and the field-proved watch controls do not regress.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const watchFace = read("apps/ios/App/WatchFaceView.swift");

function swiftFiles(dir: string): string[] {
  const out: string[] = [];
  for (const e of readdirSync(join(root, dir), { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isDirectory()) out.push(...swiftFiles(p));
    else if (e.name.endsWith(".swift")) out.push(p);
  }
  return out;
}

test("no X on the watch call screen; crown is the exit", () => {
  assert.doesNotMatch(watchView, /xmark/);
  assert.doesNotMatch(watchView, /closeToBoard/);
  assert.doesNotMatch(watchModel, /resetSession|closedNote/);
  assert.doesNotMatch(read("apps/ios/Watch/GUSWatchApp.swift"),
    /closeToBoard/);
  assert.match(watchView,
    /To leave GUS, press the Digital Crown — watchOS doesn't let apps quit themselves, so there is no X to hunt for/);
});

test("board image: ImageIO thumbnail decode, capped, off main", () => {
  assert.match(watchFace, /import ImageIO/);
  assert.match(watchFace, /CGImageSourceCreateThumbnailAtIndex/);
  assert.match(watchFace, /kCGImageSourceThumbnailMaxPixelSize: 512/);
  assert.match(watchFace, /kCGImageSourceCreateThumbnailWithTransform/);
  assert.match(watchFace, /maxRawBytes = 25_000_000/);
  assert.match(watchFace, /too large to put on the Watch \(over 25 MB\)/);
  assert.match(watchFace, /Task\.detached\(priority: \.userInitiated\)/);
  // The old full-size main-actor decode is gone.
  assert.doesNotMatch(watchFace, /UIImage\(data: raw\)/);
});

test("no shared-library picker anywhere; usage strings present", () => {
  for (const f of swiftFiles("apps/ios")) {
    assert.doesNotMatch(read(f), /photoLibrary:\s*\.shared\(\)/, f);
  }
  const plist = read("apps/ios/Info.plist");
  assert.match(plist, /<key>NSPhotoLibraryUsageDescription<\/key>/);
  assert.match(plist, /<key>NSPhotoLibraryAddUsageDescription<\/key>/);
});

test("do-not-regress: board, taps, crown, tones, mute, icon", () => {
  assert.match(watchView, /ScrollView\(\.horizontal, showsIndicators: false\)/);
  assert.match(watchView, /boardSingleTap \{ fullScreen = true \}/);
  assert.match(watchView, /TapGesture\(count: 2\)/);
  assert.match(watchView, /setCallVolume\(Float\(value\)\)/);
  assert.match(watchView, /crownRaw = Double\(model\.callVolume\)/);
  assert.match(watchModel, /playTones\(\[\(2_093, 1_760/);
  assert.match(watchView, /communicator chirp/);
  assert.match(watchView, /Text\("Muted"\)/);
  const contents = JSON.parse(read(
    "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"));
  assert.equal(contents.images.length, 16);
  assert.ok(contents.images.filter(
    (i: any) => i.role && i.subtype).length >= 13,
    "icon entries keep role/subtype assignments");
  // watchOS-unavailable APIs stay out of the watch target.
  for (const f of swiftFiles("apps/ios/Watch")) {
    assert.doesNotMatch(read(f), /\.segmented|overrideOutputAudioPort\(\.speaker\)$|^import Speech/m, f);
  }
});

test("version 0.100.21 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.60"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.60/);
  assert.equal((read("site-facts.json").match(/0\.100\.60/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.60;/g) ?? []).length, 8);
});
