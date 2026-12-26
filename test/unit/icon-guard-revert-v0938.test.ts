/**
 * v0.93.8: Glenn's v0.93.7 archive SUCCEEDED (watch
 * type-check fix worked) but build-ipa.sh refused the
 * export: AppIcon60x60@3x.png was 14,642 bytes and the
 * old >=20,480 byte guard called it a placeholder.
 * Flat/satin art compresses legitimately small, so the
 * guard now demands the real properties: exact 180x180
 * dimensions via sips, a low sanity byte floor, and
 * >=32 distinct decoded colors (blank/single-color
 * placeholder fails). Also pins Glenn's icon revert to
 * the v0.93.5 brushed champagne art (hash pins live in
 * app-icon.test.ts) and the version spots.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const buildIpa = read("hosts/ios-app/build-ipa.sh");

test("icon guard checks dimensions + pixel variety, not byte size alone", () => {
  assert.ok(!buildIpa.includes("20480"), "old byte-size guard is gone");
  assert.match(buildIpa, /sips -g pixelWidth/);
  assert.match(buildIpa, /sips -g pixelHeight/);
  assert.match(buildIpa, /"\$ICON_W" = "180"/);
  assert.match(buildIpa, /"\$ICON_H" = "180"/);
  assert.match(buildIpa, /ICON_BYTES" -ge 4096/);
  assert.match(buildIpa, /sips -s format bmp/);
  assert.match(buildIpa, /ICON_COLORS" -ge 32/);
  assert.match(buildIpa, /14,642 bytes/);
});

test("icon art is the v0.93.5 brushed champagne master", () => {
  const appIcon = read("test/unit/app-icon.test.ts");
  assert.match(appIcon, /7a503b602fbb46e2b5bade7b67fdad99d0b42d0c297bde1f7268be3e834b1560/);
  assert.match(appIcon, /05676d16ad294b4dcd0957f8d02be81680e62bd5153197995c82bb3b6bbf0de2/);
  assert.match(appIcon, /v0\.93\.5 art restored/);
});

test("version 0.100.18 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.18"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.18/);
  assert.equal((read("site-facts.json").match(/0\.100\.18/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.18/g) ?? []).length, 8);
});
