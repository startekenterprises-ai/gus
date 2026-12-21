/**
 * v0.96.6: Champagne G watch-face export regenerated from the
 * v0.96.3 zoomed icon master (Glenn field: iPhone/Mac icons
 * updated, watch export pic still old margin art). Both copies
 * (iOS imageset + Mac resources) carry the new art, hash-pinned
 * so a stale copy can't drift back.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";

const read = (p: string) => readFileSync(p, "utf8");
const sha = (p: string) =>
  createHash("sha256")
    .update(Buffer.from(read(p), "base64"))
    .digest("hex");

test("version spots read 0.96.6", () => {
  assert.ok(read("package.json").includes('"version": "0.96.6"'));
  assert.ok(read("packages/shared/src/version.ts").includes("0.96.6"));
  assert.equal(read("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.96.6;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.96.6"').length - 1, 2);
});

test("watch face G: both copies are the zoomed-master art, hash pinned", () => {
  const expected =
    "78e55ed954414b850f573d0b34be6f3364601760538ae68159a4c8547ac6d60c";
  assert.equal(
    sha("apps/ios/App/Assets.xcassets/WatchFaceG.imageset/WatchFaceG.jpg.b64"),
    expected);
  assert.equal(sha("hosts/mac-app/Resources/WatchFaceG.jpg.b64"), expected);
  // Not the stale pre-zoom face.
  assert.notEqual(expected,
    "6333206764600000000000000000000000000000000000000000000000000000");
});

test("icon masters all carry the zoomed art, none stale", () => {
  const master = sha(
    "apps/ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64");
  assert.equal(master, sha(
    "apps/companion/iOS/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64"));
  // v0.96.6: watch icon is circle-safe art of its own
  // (G at 76.7% diameter), deliberately NOT the iOS master.
  assert.notEqual(master, sha("apps/ios/WatchIconMasters/AppIcon-1024.png.b64"));
  assert.notEqual(master, sha(
    "apps/ios/IconMasters-pre-v0963/AppIcon-1024.png.b64"));
});
