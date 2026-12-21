/**
 * v0.67.0: the app icon — the Didone G.
 * v0.93.8: squared ring G, curved corners, 90% of
 * the icon, brushed champagne gold, thicker gunmetal outline — v0.93.5 art restored (Glenn 2026-12-18: liked it better than the v0.93.8 satin refinement; gold leaf retired).
 * v0.68.0: per-platform geometry.
 *
 * The "Pure Spark" brush G is retired on both surfaces.
 * The shipped artwork is an elegant high-contrast
 * Didone serif G, gold on deep navy, riding as base64
 * text the two build scripts decode.
 *
 * The v0.67.0 masters were byte-identical — and wrong:
 * the source was a photograph of a rounded icon, white
 * in its corners, filling its tile edge to edge. On the
 * Mac Dock it rendered as an oversized white-cornered
 * square among properly inset icons. So the surfaces
 * now carry DIFFERENT masters, each recovered from the
 * same clean navy artwork cropped out of that photo:
 *
 * - iOS: the navy artwork full-bleed over the whole
 *   1024×1024 canvas, fully opaque (color type 2, no
 *   alpha) — iOS applies its own corner mask and must
 *   receive a square with no white and no transparency.
 * - Mac: the same artwork inside Apple's standard
 *   geometry — an 824×824 rounded rect (radius ≈185)
 *   centered on a transparent 1024×1024 canvas (color
 *   type 6), ≈100px of clear margin on every side, so
 *   it sits the same size as every other Dock icon.
 *
 * The checksum pins are each artwork's identity: any
 * future icon change updates them deliberately, in the
 * open, in one place. The hashes pin every byte, so the
 * verified geometry (navy iOS corners; transparent Mac
 * corners and margins) is pinned with them.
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

/** The squared-G masters, zoomed +9% in v0.96.6 (prior art in apps/ios/IconMasters-pre-v0963). */
const IOS_ICON_SHA256 =
  "7a503b602fbb46e2b5bade7b67fdad99d0b42d0c297bde1f7268be3e834b1560";
const MAC_ICON_SHA256 =
  "05676d16ad294b4dcd0957f8d02be81680e62bd5153197995c82bb3b6bbf0de2";

function decode(p: string): Buffer {
  return Buffer.from(read(p).trim(), "base64");
}

function assertPng(buf: Buffer, width: number, height: number, colorType: number) {
  // PNG signature + IHDR width/height (big-endian at 16/20), color type at 25.
  assert.deepEqual(
    [...buf.subarray(0, 8)],
    [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a],
    "the master decodes to a PNG",
  );
  assert.equal(buf.readUInt32BE(16), width, "icon width");
  assert.equal(buf.readUInt32BE(20), height, "icon height");
  assert.equal(buf[25], colorType, "icon color type");
}

test("app icon: each surface carries its own squared-G master, built for its platform", () => {
  const ios = decode(IOS_ICON);
  const mac = decode(MAC_ICON);
  assert.ok(
    !ios.equals(mac),
    "the masters differ on purpose since v0.68.0 — one geometry does not fit both platforms",
  );
  // iOS: full-bleed opaque square — color type 2 (RGB, no alpha channel),
  // so there is no transparency and no white corner to show.
  assertPng(ios, 1024, 1024, 2);
  assert.equal(
    createHash("sha256").update(ios).digest("hex"),
    IOS_ICON_SHA256,
    "the shipped iOS icon is the full-bleed squared-G champagne/gunmetal artwork",
  );
  // Mac: color type 6 (RGBA) — the alpha channel is what carries the
  // transparent margin and corners of the standard Dock geometry.
  assertPng(mac, 1024, 1024, 6);
  assert.equal(
    createHash("sha256").update(mac).digest("hex"),
    MAC_ICON_SHA256,
    "the shipped Mac icon is the inset rounded-rect squared-G artwork",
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
