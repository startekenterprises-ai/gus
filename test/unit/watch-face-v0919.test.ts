/**
 * v0.91.9: GUS watch face pack.
 *
 * Apple allows no true third-party watch faces; face apps
 * ship wallpaper for Apple's Photos face. GUS does the same
 * properly: four time-safe images (Gus, Shield & spear,
 * Didone G, Dog Companion) riding the repo as base64 text
 * like every binary asset, decoded by both build scripts;
 * iPhone Settings saves one to Photos (add-only), Mac
 * Settings exports one. Honest copy everywhere: Photos-face
 * route, tap-time-opens-Calendar is Apple's behavior, GUS
 * complication comes with the communicator.
 *
 * Swift is text-pinned (local suite does not compile Swift;
 * the app build/archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const FACES = ["Gus", "Shield", "G", "Dog"];

test("watch face: four assets ride as base64 text on both platforms", () => {
  for (const face of FACES) {
    const iosB64 = `apps/ios/App/Assets.xcassets/WatchFace${face}.imageset/WatchFace${face}.jpg.b64`;
    const macB64 = `hosts/mac-app/Resources/WatchFace${face}.jpg.b64`;
    assert.ok(existsSync(join(root, iosB64)), iosB64);
    assert.ok(existsSync(join(root, macB64)), macB64);
    // Same master both sides, and it decodes to a real JPEG.
    const ios = read(iosB64);
    assert.equal(ios, read(macB64), `${face}: iOS and Mac masters identical`);
    const bytes = Buffer.from(ios, "base64");
    assert.equal(bytes[0], 0xff, `${face}: JPEG SOI`);
    assert.equal(bytes[1], 0xd8, `${face}: JPEG SOI`);
    const contents = JSON.parse(
      read(`apps/ios/App/Assets.xcassets/WatchFace${face}.imageset/Contents.json`),
    );
    assert.equal(contents.images[0].filename, `WatchFace${face}.jpg`);
  }
  // Both build scripts decode them (the icon pattern).
  const ipa = read("hosts/ios-app/build-ipa.sh");
  assert.match(ipa, /for WATCH_FACE in Gus Shield G Dog/);
  assert.match(ipa, /WatchFace\$WATCH_FACE\.jpg\.b64/);
  const dmg = read("hosts/mac-app/build-dmg.sh");
  assert.match(dmg, /for face in Gus Shield G Dog/);
  assert.match(dmg, /WatchFace\$face\.jpg\.b64/);
  // Decoded JPGs are build artifacts, never sources.
  assert.match(read(".gitignore"), /WatchFace\*\.imageset\/WatchFace\*\.jpg/);
});

test("watch face: iPhone gallery saves to Photos add-only, honest copy", () => {
  const view = read("apps/ios/App/WatchFaceView.swift");
  for (const face of FACES) {
    assert.ok(view.includes(`"WatchFace${face}"`), `gallery names WatchFace${face}`);
  }
  assert.match(view, /PHPhotoLibrary\.requestAuthorization\(for: \.addOnly\)/);
  assert.match(view, /PHAssetChangeRequest\.creationRequestForAsset\(from: image\)/);
  assert.match(view, /Save to Photos/);
  // The honest shape, in the user's words on the surface.
  assert.match(view, /Apple doesn't allow true third-party watch faces/);
  assert.match(view, /Face Gallery → Photos/);
  assert.match(view, /Tapping the time opening Calendar is Apple's Photos-face behavior/);
  assert.match(view, /GUS complication comes with the Watch communicator/);
  // Section wired into Settings, plist key present.
  assert.match(read("apps/ios/App/SettingsView.swift"), /WatchFaceSection\(\)/);
  const plist = read("apps/ios/Info.plist");
  assert.match(plist, /NSPhotoLibraryAddUsageDescription/);
  assert.match(plist, /never reads your photo library/);
});

test("watch face: Mac section shelved, searchable, exports the image", () => {
  const win = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
  assert.match(win, /case \.devicesAndData: return \[\.devices, \.watchFace, \.macBridge, \.dataControls\]/);
  assert.match(win, /case \.watchFace: return "Watch face"/);
  assert.match(win, /case \.watchFace: return "applewatch"/);
  assert.match(win, /case \.watchFace: return "watch face apple watch wallpaper/);
  assert.match(win, /case \.watchFace: SettingsWatchFaceView\(model: model\)/);
  const sections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  assert.match(sections, /struct SettingsWatchFaceView: View/);
  assert.match(sections, /Export image…/);
  assert.match(sections, /NSSavePanel\(\)/);
  assert.match(sections, /UTType\.jpeg/);
  assert.match(sections, /Apple doesn't allow true third-party watch faces/);
  assert.match(sections, /model\.help\("watch-face"\)/);
});

test("watch face: help registry entry carries the honest route", () => {
  const entry = HELP_ENTRIES.find((e) => e.id === "watch-face");
  assert.ok(entry, "watch-face help entry");
  assert.match(entry!.body, /Apple doesn't allow true third-party watch faces/);
  assert.match(entry!.body, /Face Gallery → Photos/);
  assert.match(entry!.body, /add-only/);
  assert.match(entry!.body, /GUS complication comes with the Watch communicator/);
});
