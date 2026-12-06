/**
 * v0.67.0: the app icon — the Didone G.
 *
 * The "Pure Spark" brush G is retired on both surfaces.
 * The shipped artwork is an elegant high-contrast
 * Didone serif G, gold on deep navy, and both masters
 * (the iOS appiconset's and the Mac app's Resources)
 * carry the SAME 1024×1024 PNG, riding as base64 text
 * the two build scripts decode. The checksum pin is the
 * artwork's identity: any future icon change updates it
 * deliberately, in the open, in one place.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const IOS_ICON = "apps/ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64";
const MAC_ICON = "hosts/mac-app/Resources/AppIcon-1024.png.b64";

/** The Didone G master, as shipped in v0.67.0. */
const DIDONE_G_SHA256 =
  "4ba0b7a2b5dcf52f95b95aeef761c26e093fa020631ffb082057adc76e43679d";

function decode(p: string): Buffer {
  return Buffer.from(read(p).trim(), "base64");
}

test("app icon: both surfaces carry the same Didone G master", () => {
  const ios = decode(IOS_ICON);
  const mac = decode(MAC_ICON);
  assert.ok(ios.equals(mac), "the Mac and iOS icon masters are byte-identical");
  // PNG signature + IHDR width/height (big-endian at 16/20).
  assert.deepEqual(
    [...ios.subarray(0, 8)],
    [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    "the master decodes to a PNG",
  );
  assert.equal(ios.readUInt32BE(16), 1024, "icon width");
  assert.equal(ios.readUInt32BE(20), 1024, "icon height");
  // The artwork itself is pinned: this is the Didone G,
  // not whatever bytes happen to be in the file.
  assert.equal(
    createHash("sha256").update(ios).digest("hex"),
    DIDONE_G_SHA256,
    "the shipped icon is the Didone G artwork",
  );
});

test("app icon: the builds still decode the masters they always did", () => {
  const buildIpa = read("hosts/ios-app/build-ipa.sh");
  const buildDmg = read("hosts/mac-app/build-dmg.sh");
  assert.ok(buildIpa.includes("AppIcon-1024.png.b64"), "the IPA build decodes the iOS master");
  assert.ok(buildDmg.includes("AppIcon-1024.png.b64"), "the DMG build decodes the Mac master");
  // The iconset's plumbing is unchanged — only the art moved.
  const contents = JSON.parse(
    read("apps/ios/App/Assets.xcassets/AppIcon.appiconset/Contents.json"),
  );
  assert.ok(
    contents.images.every((i: { filename: string }) => i.filename === "AppIcon-1024.png"),
    "the appiconset still names AppIcon-1024.png",
  );
});
