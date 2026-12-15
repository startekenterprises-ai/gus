import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

// v0.92.4: Glenn's GUI archive failed on
// "'segmented' is unavailable in watchOS" and warned the
// Watch AppIcon set had 12 unassigned children (the .b64
// masters sitting inside the appiconset).

test("no segmented picker style in watch targets", () => {
  for (const dir of ["apps/ios/Watch", "apps/ios/WatchShared", "apps/ios/WatchComplications"]) {
    for (const name of readdirSync(join(root, dir))) {
      if (!name.endsWith(".swift")) continue;
      assert.doesNotMatch(
        read(`${dir}/${name}`),
        /\.pickerStyle\(\.segmented\)/,
        `${dir}/${name} must not use segmented (unavailable on watchOS)`,
      );
    }
  }
  // Display board keeps one-tap mode switching via capsules.
  const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
  // v0.92.20: pills are slideable capsules, still no segmented.
  assert.match(view, /slideable/);
  assert.doesNotMatch(view, /\.pickerStyle\(\.segmented\)/);
  assert.match(view, /Capsule\(\)\.fill\(/);
});

test("watch AppIcon: every entry assigned, no unassigned children", () => {
  const dir = "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset";
  const contents = JSON.parse(read(`${dir}/Contents.json`));
  assert.equal(contents.images.length, 16); // +46/51/54pt home sizes, v0.92.11
  for (const entry of contents.images) {
    assert.ok(entry.filename && entry.idiom && entry.size && entry.scale, JSON.stringify(entry));
    // Master lives outside the appiconset.
    assert.ok(
      existsSync(join(root, "apps/ios/WatchIconMasters", `${entry.filename}.b64`)),
      entry.filename,
    );
  }
  // Nothing but Contents.json (and decoded PNGs, gitignored)
  // may sit in the appiconset — .b64 files there are the
  // "unassigned children" Xcode warned about.
  for (const name of readdirSync(join(root, dir))) {
    assert.ok(
      name === "Contents.json" || name.endsWith(".png"),
      `unassigned child in appiconset: ${name}`,
    );
  }
  // GUI builds decode masters via the Watch run-script
  // phase; CLI builds via build-ipa.sh.
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.match(pbxproj, /Decode Watch Assets/);
  assert.match(pbxproj, /WatchIconMasters/);
  assert.match(read("hosts/ios-app/build-ipa.sh"), /WatchIconMasters\/\*\.png\.b64/);
});

test("watch + complications sign automatically like Broadcast", () => {
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  // All targets (app, Broadcast, Watch, Complications x
  // Debug/Release) use automatic signing with the team set,
  // so a GUI archive can provision the app-group profiles.
  assert.equal((pbxproj.match(/CODE_SIGN_STYLE = Automatic;/g) ?? []).length, 8);
  assert.equal((pbxproj.match(/DEVELOPMENT_TEAM = XCRAH44MU2;/g) ?? []).length, 8);
  assert.doesNotMatch(pbxproj, /CODE_SIGN_STYLE = Manual;/);
});
