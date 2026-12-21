/**
 * v0.96.6: watch installability — Glenn 2026-12-20:
 * GUS would not install on the watch, complications
 * missing from the photo face editor. Audit: catalog
 * assignments, embed phases, entitlements, bundle ids
 * and MARKETING_VERSION parity all sound; the frozen
 * CURRENT_PROJECT_VERSION = 69 (unchanged since
 * v0.92.1) meant watchOS saw no new build. Pins:
 * build number bumped + uniform, version parity,
 * catalog roles, embed phases, IPA gate in build-ipa.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const pbx = readFileSync(join(root, "apps/ios/GUS.xcodeproj/project.pbxproj"), "utf8");
const version = JSON.parse(readFileSync(join(root, "package.json"), "utf8")).version;

test("v0.96.6 watch install: build number bumped and uniform", () => {
  const builds = [...pbx.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => m[1]);
  assert.equal(builds.length, 8);
  assert.ok(builds.every((b) => b === builds[0]), `build mismatch: ${builds}`);
  assert.ok(Number(builds[0]) >= 70, "frozen build 69 blocks watch reinstall recognition");
});

test("v0.96.6 watch install: marketing version parity all targets", () => {
  const versions = [...pbx.matchAll(/MARKETING_VERSION = ([\d.]+);/g)].map((m) => m[1]);
  assert.equal(versions.length, 8);
  assert.ok(versions.every((v) => v === version), `${versions} vs ${version}`);
});

test("v0.96.6 watch install: catalog roles + embed phases", () => {
  const contents = JSON.parse(
    readFileSync(join(root, "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"), "utf8"),
  );
  assert.ok(contents.images.filter((i: any) => i.role).length >= 15);
  assert.ok(contents.images.every((i: any) => i.filename && i.size && i.scale));
  assert.match(pbx, /Embed Watch Content/);
  assert.match(pbx, /GUSComplications\.appex in Embed App Extensions/);
  assert.match(pbx, /WKCompanionAppBundleIdentifier = com\.startekenterprises\.gus/);
});

test("v0.96.6 watch install: build-ipa exported-bundle gate", () => {
  const script = readFileSync(join(root, "hosts/ios-app/build-ipa.sh"), "utf8");
  assert.match(script, /PlugIns\/GUSComplications\.appex/);
  assert.match(script, /WKCompanionAppBundleIdentifier/);
  assert.match(script, /version\/build parity/);
});
