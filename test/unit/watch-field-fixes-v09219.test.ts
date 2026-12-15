/**
 * v0.92.20: Glenn's field report — watch icon still
 * placeholder (unassigned children), X close dead,
 * crown volume backwards, call tones spec, Talk
 * complication landed on text, watch-face export
 * crash, vision popup on a seeing brain, iPhone
 * Settings search/shelves, board tap gestures.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const watchApp = read("apps/ios/Watch/GUSWatchApp.swift");

test("watch icon: every entry has role, subtypes where required", () => {
  const contents = JSON.parse(read(
    "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"));
  const watch = contents.images.filter((i: any) => i.idiom === "watch");
  assert.equal(watch.length, 15);
  for (const img of watch) {
    assert.ok(img.filename, JSON.stringify(img));
    assert.ok(img.role, `no role: ${JSON.stringify(img)}`);
    if (img.role !== "companionSettings") {
      assert.ok(img.subtype, `no subtype: ${JSON.stringify(img)}`);
    }
  }
  const roles = new Set(watch.map((i: any) => i.role));
  for (const r of ["notificationCenter", "companionSettings",
                   "appLauncher", "quickLook"]) {
    assert.ok(roles.has(r), r);
  }
  const build = read("hosts/ios-app/build-ipa.sh");
  assert.match(build, /WATCH_ICON_ROLES/);
  assert.match(build, /assetutil --info/);
  assert.match(build, /no AppIcon renditions/);
});

test("X close is topmost, scrim ignores hits", () => {
  const xAt = watchView.indexOf("Close — end everything");
  const buttonsAt = watchView.indexOf("                buttons\n");
  assert.ok(xAt > buttonsAt, "X must render after (above) the button stack");
  assert.match(watchView, /\.allowsHitTesting\(false\)/);
  assert.match(watchView, /frame\(width: 44, height: 44\)/);
});

test("crown volume direct: scroll up = louder, bar fills up", () => {
  assert.match(watchView, /model\.setCallVolume\(Float\(value\)\)/);
  assert.ok(!watchView.includes("Float(1 - value)"));
  assert.match(watchView, /ZStack\(alignment: \.bottom\)/);
  assert.match(watchView, /height: 22 \* CGFloat\(model\.callVolume\)/);
  assert.match(watchModel, /callVolume = min\(1, max\(0, volume\)\)/);
});

test("call tones 1500/2200 open, 700 close, all platforms", () => {
  assert.match(watchModel, /playTones\(\[1_500, 2_200\]\)/);
  assert.match(watchModel, /playTones\(\[700\]\)/);
  const tones = read("apps/ios/Shared/CallTones.swift");
  assert.match(tones, /play\(\[1_500, 2_200\]\)/);
  assert.match(tones, /play\(\[700\]\)/);
  assert.match(tones, /gus\.call\.tones/);
  const session = read("apps/ios/Shared/CallSession.swift");
  assert.match(session, /CallTones\.playOpen\(\)/);
  assert.match(session, /CallTones\.playClose\(\)/);
  const mac = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
  assert.match(mac, /playCallTones\(\[1_500, 2_200\]\)/);
  assert.match(mac, /playCallTones\(\[700\]\)/);
  assert.match(read("apps/ios/App/SettingsView.swift"),
    /Toggle\("Call tones"/);
  assert.match(watchView, /Toggle\("Call tones"/);
});

test("Talk complication: voice call screen, autostart if enabled", () => {
  const talk = watchApp.slice(watchApp.indexOf('case "talk":'));
  assert.ok(!talk.slice(0, 600).includes("needsDictation"));
  assert.match(talk, /launchIntoCall/);
  assert.match(talk, /startCall\(/);
});

test("watch face export: bounded render, honest no-auto-add copy", () => {
  const face = read("apps/ios/App/WatchFaceView.swift");
  assert.match(face, /renderedFace/);
  assert.match(face, /CGSize\(width: 800, height: 1000\)/);
  assert.match(face, /No app can add a watch face or its complications automatically/);
  assert.match(read("apps/ios/Info.plist"),
    /NSPhotoLibraryAddUsageDescription/);
});

test("vision popup only when sight is actually lost", () => {
  const picker = read("apps/ios/App/PersonaPickerView.swift");
  assert.match(picker, /let currentSees =/);
  assert.match(picker, /let targetSees =/);
  assert.match(picker, /if currentSees, !targetSees/);
  assert.ok(!picker.includes("landsOn != vision.id"));
});

test("iPhone Settings search + Mac shelves", () => {
  const settings = read("apps/ios/App/SettingsView.swift");
  assert.match(settings, /\.searchable\(text: \$settingsQuery/);
  for (const shelf of ["Protection", "Brain & Models",
                       "Communications — connection & mode", "Voice",
                       "General — persona starters"]) {
    assert.ok(settings.includes(`shelfHeader("${shelf}"`), shelf);
  }
  assert.match(read("apps/ios/App/WatchFaceView.swift"),
    /Devices & Data — watch face/);
  assert.match(settings, /struct ShelfFilter: ViewModifier/);
});

test("board: single tap switches mode, double tap calls/ends", () => {
  // v0.92.20: single tap is full screen again, not mode switch.
  assert.match(watchView, /boardSingleTap \{ fullScreen = true \}/);
  assert.match(watchView, /pendingSingleTap\?\.cancel\(\)/);
  assert.match(watchView, /Tap for full screen · double-tap to call/);
  // Double-tap avatar ends a live call (safer than
  // single-tap-to-end, which is barge-in).
  assert.match(watchView, /Double-tap ends \(v0\.92\.19\)/);
});

test("version 0.92.20 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.92\.20"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.92\.20/);
  const facts = read("site-facts.json");
  assert.equal((facts.match(/0\.92\.20/g) ?? []).length, 2);
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.92\.20;/g) ?? []).length, 8);
});
