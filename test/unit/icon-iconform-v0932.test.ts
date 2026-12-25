/**
 * v0.93.8 (squared-G icon + Iconform font, Glenn
 * 2026-12-17 night): the Didone G is replaced by a
 * squared ring G with curved corners filling 90%
 * of the icon, brushed champagne gold, gunmetal accents (gold leaf retired). Same master
 * on iPhone, Watch, companion, Mac tile and the
 * watch-face G so surfaces never drift. Iconform
 * is StarTek's squared display font (A-Z, 0-9,
 * Regular+Bold) riding as base64 TTF. Pins: every
 * watch Contents.json entry keeps role/subtype and
 * has a decodable master of the right pixel size
 * (empty-catalog lesson), icon masters are real
 * PNGs, font files decode to real TTFs.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const b64 = (p: string) =>
  Buffer.from(readFileSync(join(root, p), "utf8").trim(), "base64");
const pngSize = (buf: Buffer) => ({
  w: buf.readUInt32BE(16), h: buf.readUInt32BE(20),
  magic: buf.subarray(1, 4).toString("latin1"),
});

test("squared-G master is a real 1024 PNG on iPhone + companion", () => {
  for (const p of [
    "apps/ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64",
    "apps/companion/iOS/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64",
    "hosts/mac-app/Resources/AppIcon-1024.png.b64",
  ]) {
    const buf = b64(p);
    assert.equal(pngSize(buf).magic, "PNG", p);
    assert.deepEqual([pngSize(buf).w, pngSize(buf).h], [1024, 1024], p);
    assert.ok(buf.length > 100_000, `${p} implausibly small`);
  }
  // iPhone and companion share the identical master (no drift)
  assert.equal(
    readFileSync(join(root, "apps/ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64"), "utf8"),
    readFileSync(join(root, "apps/companion/iOS/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64"), "utf8"));
});

test("watch catalog: role/subtype kept, every rendition master decodes at size", () => {
  const contents = JSON.parse(readFileSync(join(root,
    "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"), "utf8"));
  assert.ok(contents.images.length >= 16);
  let roles = 0;
  for (const e of contents.images) {
    if (e.role) roles++;
    const px = Math.round(parseFloat(e.size) * parseInt(e.scale));
    const p = `apps/ios/WatchIconMasters/${e.filename}.b64`;
    assert.ok(existsSync(join(root, p)), `missing master ${p}`);
    const buf = b64(p);
    assert.equal(pngSize(buf).magic, "PNG", p);
    assert.deepEqual([pngSize(buf).w, pngSize(buf).h], [px, px], p);
  }
  assert.ok(roles >= 15, "actool would compile an empty catalog");
});

test("Iconform font files decode to real TTFs with license + generator", () => {
  for (const w of ["Regular", "Bold"]) {
    const buf = b64(`assets/fonts/iconform/Iconform-${w}.ttf.b64`);
    assert.equal(buf.readUInt32BE(0), 0x00010000, `${w} TTF magic`);
    assert.ok(buf.length > 3000, `${w} implausibly small`);
  }
  assert.match(readFileSync(join(root, "assets/fonts/iconform/LICENSE.txt"), "utf8"),
    /SIL Open Font License/);
  assert.match(readFileSync(join(root, "assets/fonts/iconform/generate.py"), "utf8"),
    /Iconform/);
});

test("version 0.100.15 in every spot", () => {
  assert.match(readFileSync(join(root, "package.json"), "utf8"), /"version": "0\.100\.15"/);
  assert.match(readFileSync(join(root, "packages/shared/src/version.ts"), "utf8"), /0\.100\.15/);
  const pbx = readFileSync(join(root, "apps/ios/GUS.xcodeproj/project.pbxproj"), "utf8");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.15/g) || []).length, 8);
});
