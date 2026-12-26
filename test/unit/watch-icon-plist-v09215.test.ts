/**
 * v0.93.0: Watch icon name lands in the exported bundle.
 *
 * The archive/export succeeded and the compiled icon
 * catalog reached the Watch app, but build-ipa.sh
 * refused to ship: "the exported Watch app's
 * Info.plist does not name AppIcon in
 * CFBundleIconName". The
 * INFOPLIST_KEY_CFBundleIconName build setting is
 * silently dropped by Xcode's generated-plist list —
 * the same trap WKBackgroundModes hit in v0.92.12.
 * The merge-base WatchInfo.plist now names the icon
 * directly; the strict build-ipa verification stays.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

test("merge-base WatchInfo.plist names AppIcon", () => {
  const plist = read("apps/ios/WatchInfo.plist");
  assert.match(
    plist,
    /<key>CFBundleIconName<\/key>\s*<string>AppIcon<\/string>/);
  // The background mode that shares the merge base stays.
  assert.match(plist, /<key>WKBackgroundModes<\/key>/);
  assert.match(plist, /<string>self-care<\/string>/);
});

test("Watch target still compiles the AppIcon catalog, Debug+Release", () => {
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(
    (pbxproj.match(/ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;/g) ?? []).length, 2);
  assert.equal(
    (pbxproj.match(/INFOPLIST_FILE = WatchInfo\.plist;/g) ?? []).length, 2,
    "both configs merge the plist that names the icon");
});

test("build-ipa verification stays strict", () => {
  const buildIpa = read("hosts/ios-app/build-ipa.sh");
  assert.ok(buildIpa.includes(
    'plutil -extract CFBundleIconName raw -o - "$WATCH_IN_IPA/Info.plist"'));
  assert.ok(buildIpa.includes("does not name AppIcon in CFBundleIconName"));
});

test("version 0.100.18 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.18"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.18/);
  assert.equal((read("site-facts.json").match(/0\.100\.18/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.18/g) ?? []).length, 8);
});
