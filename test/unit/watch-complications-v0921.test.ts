/**
 * v0.92.1: centered watch faces + GUS watch complications
 * + a real Watch app icon.
 *
 * Glenn's field report: the face subjects sat off-center,
 * GUS was missing from the complication picker (other
 * apps like MyQ were there), the Photos face offers top
 * and bottom slots, and the Watch app icon was the gray
 * placeholder target. This build recenters all four
 * faces, adds a WidgetKit complication extension embedded
 * in the Watch app (Talk to Gus + GUS status, rectangular
 * for the top/bottom slots plus circular and inline),
 * shares the last phone snapshot with it through the app
 * group, and ships the Didone G as the Watch app icon at
 * every watch size.
 *
 * Swift and pbxproj are text-pinned (the local suite does
 * not compile Swift or archive; Glenn's archive is that
 * gate — a new extension target also needs provisioning,
 * which automatic signing handles, possibly after one
 * GUI archive).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const sha256 = (p: string) =>
  createHash("sha256").update(readFileSync(join(root, p))).digest("hex");

/** JPEG frame size from the SOF0/SOF2 marker. */
function jpegSize(bytes: Buffer): { width: number; height: number } {
  let i = 2;
  while (i < bytes.length - 9) {
    assert.equal(bytes[i], 0xff, "JPEG marker");
    const marker = bytes[i + 1];
    const length = bytes.readUInt16BE(i + 2);
    if (marker === 0xc0 || marker === 0xc2) {
      return { height: bytes.readUInt16BE(i + 5), width: bytes.readUInt16BE(i + 7) };
    }
    i += 2 + length;
  }
  throw new Error("no JPEG SOF marker");
}

/** PNG size from the IHDR chunk. */
function pngSize(bytes: Buffer): { width: number; height: number } {
  assert.deepEqual([...bytes.subarray(0, 8)], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20) };
}

test("watch faces v0.92.1: recentered masters, 800x1000, both platforms", () => {
  // The regenerated centered masters, pinned by hash so
  // the off-center v0.91.9 art cannot quietly return.
  // G hash updated v0.93.8: v0.93.5 brushed champagne restored.
  // G hash updated v0.96.6: regenerated from v0.96.3 zoomed icon master.
  const hashes: Record<string, string> = {
    Gus: "b9a493421014ce3d1525e9c3971d555ea4b94d0abae29de676c9a62797aa46e3",
    Shield: "b81a44385d243cbf05b09c3fa64e8ce02c541d3963f5e6e4b7344e7330b9c121",
    G: "679d54d47a4479992fc0c1447e30cb34250736a11a1a9b2dbe5021afafe7b51b",
    Dog: "9591db5a80d376e499cd22027923f35cb0e4701bb944deb516cac88657b209f6",
  };
  for (const [face, hash] of Object.entries(hashes)) {
    const iosB64 = `apps/ios/App/Assets.xcassets/WatchFace${face}.imageset/WatchFace${face}.jpg.b64`;
    const macB64 = `hosts/mac-app/Resources/WatchFace${face}.jpg.b64`;
    assert.equal(sha256(iosB64), hash, `${face}: centered master`);
    assert.equal(read(iosB64), read(macB64), `${face}: iOS and Mac masters identical`);
    const size = jpegSize(Buffer.from(read(iosB64), "base64"));
    assert.deepEqual(size, { width: 800, height: 1000 }, `${face}: 800x1000`);
  }
  // Copy says centered, and the old off-center rationale is gone.
  const view = read("apps/ios/App/WatchFaceView.swift");
  assert.match(view, /subject dead-center/);
  assert.doesNotMatch(view, /time-safe|room for the time/);
});

test("complications: two widgets, top/bottom rectangular plus circular/inline", () => {
  const swift = read("apps/ios/WatchComplications/GUSComplications.swift");
  assert.match(swift, /@main\nstruct GUSComplicationsBundle: WidgetBundle/);
  assert.match(swift, /TalkToGusComplication\(\)/);
  assert.match(swift, /GusStatusComplication\(\)/);
  assert.match(swift, /let kind = "GUSTalkComplication"/);
  assert.match(swift, /let kind = "GUSStatusComplication"/);
  assert.match(swift, /\.configurationDisplayName\("Talk to Gus"\)/);
  assert.match(swift, /\.configurationDisplayName\("GUS status"\)/);
  // Both widgets support the Photos face's top/bottom
  // (rectangular) slots and the other accessory families.
  const families = swift.match(
    /\.supportedFamilies\(\[\.accessoryRectangular, \.accessoryCircular, \.accessoryInline\]\)/g,
  ) ?? [];
  assert.equal(families.length, 2, "both complications, three families each");
  // Taps open the Watch app.
  assert.match(swift, /\.widgetURL\(URL\(string: "guswatch:\/\/talk"\)\)/);
  assert.match(swift, /\.widgetURL\(URL\(string: "guswatch:\/\/status"\)\)/);
  assert.match(read("apps/ios/Watch/GUSWatchApp.swift"), /\.onOpenURL/);
  // Status is the phone's last snapshot words with age —
  // honest no-snapshot fallback, no invented status.
  assert.match(swift, /UserDefaults\(suiteName: WatchLink\.appGroup\)/);
  assert.match(swift, /entry\.snapshot\?\.statusLine \?\? "GUS — Shield on"/);
  assert.match(swift, /Text\(snapshot\.generatedAt, style: \.relative\)/);
});

test("complications: extension target embedded in the Watch app", () => {
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  // Target, product, config list.
  assert.match(pbxproj, /BB0000000000000000000203 \/\* GUSComplications \*\/ = \{\n\t\t\tisa = PBXNativeTarget;/);
  assert.match(pbxproj, /productReference = BB0000000000000000000201 \/\* GUSComplications\.appex \*\//);
  assert.match(pbxproj, /buildConfigurationList = BB0000000000000000000204/);
  // In the project's target list, after GUSBroadcast.
  assert.match(
    pbxproj,
    /targets = \(\n\t\t\t\tBB0000000000000000000005 \/\* GUS \*\/,\n\t\t\t\tBB0000000000000000000014 \/\* GUSWatch \*\/,\n\t\t\t\tBB0000000000000000000103 \/\* GUSBroadcast \*\/,\n\t\t\t\tBB0000000000000000000203 \/\* GUSComplications \*\/,\n\t\t\t\);/,
  );
  // Watch target embeds it (PlugIns, dstSubfolderSpec 13)
  // and depends on it.
  assert.match(pbxproj, /BB0000000000000000000213 \/\* GUSComplications\.appex in Embed App Extensions \*\/ = \{isa = PBXBuildFile; fileRef = BB0000000000000000000201/);
  assert.match(pbxproj, /BB0000000000000000000212 \/\* Embed App Extensions \*\/ = \{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = "";\n\t\t\tdstSubfolderSpec = 13;/);
  assert.match(pbxproj, /BB0000000000000000000210 \/\* PBXTargetDependency \*\/ = \{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = BB0000000000000000000203 \/\* GUSComplications \*\/;/);
  // Bundle id under the watch app, watchOS SDK, plist and
  // entitlements wired in both configurations.
  const bundleIds = pbxproj.match(
    /PRODUCT_BUNDLE_IDENTIFIER = com\.startekenterprises\.gus\.watchapp\.complications;/g,
  ) ?? [];
  assert.equal(bundleIds.length, 2, "complication bundle id, Debug+Release");
  assert.equal(
    (pbxproj.match(/INFOPLIST_FILE = WatchComplicationsInfo\.plist;/g) ?? []).length,
    2,
  );
  assert.equal(
    (pbxproj.match(/CODE_SIGN_ENTITLEMENTS = GUSComplications\.entitlements;/g) ?? []).length,
    2,
  );
  assert.equal(
    (pbxproj.match(/CODE_SIGN_ENTITLEMENTS = GUSWatch\.entitlements;/g) ?? []).length,
    2,
    "Watch app shares the app group too",
  );
  // Synchronized groups: extension sources + shared snapshot.
  assert.match(pbxproj, /path = WatchComplications;/);
  // Info.plist lives outside the synchronized group and
  // declares the WidgetKit extension point.
  const plist = read("apps/ios/WatchComplicationsInfo.plist");
  assert.match(plist, /com\.apple\.widgetkit-extension/);
  assert.ok(!existsSync(join(root, "apps/ios/WatchComplications/Info.plist")));
  // Both entitlements carry the one app group.
  for (const file of ["apps/ios/GUSWatch.entitlements", "apps/ios/GUSComplications.entitlements"]) {
    assert.match(read(file), /group\.com\.startekenterprises\.gus/, file);
  }
  // The Watch app mirrors snapshots into the group and
  // reloads complication timelines on fresh snapshots.
  const model = read("apps/ios/Watch/WatchSnapshotModel.swift");
  assert.match(model, /mirrorToAppGroup\(data\)/);
  assert.match(model, /WidgetCenter\.shared\.reloadAllTimelines\(\)/);
  assert.match(read("apps/ios/WatchShared/WatchSnapshot.swift"), /static let appGroup = "group\.com\.startekenterprises\.gus"/);
});

test("watch app icon: Didone G at every watch size, decoded at build", () => {
  const dir = "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset";
  const contents = JSON.parse(read(`${dir}/Contents.json`));
  const expected: Array<[string, number, string]> = [
    ["24x24", 2, "watch"], ["27.5x27.5", 2, "watch"], ["29x29", 2, "watch"],
    ["29x29", 3, "watch"], ["40x40", 2, "watch"], ["44x44", 2, "watch"],
    ["46x46", 2, "watch"], ["50x50", 2, "watch"], ["51x51", 2, "watch"],
    ["54x54", 2, "watch"], ["86x86", 2, "watch"], ["98x98", 2, "watch"],
    ["108x108", 2, "watch"], ["117x117", 2, "watch"], ["129x129", 2, "watch"],
    ["1024x1024", 1, "watch-marketing"],
  ];
  assert.equal(contents.images.length, expected.length);
  for (const [size, scale, idiom] of expected) {
    const entry = contents.images.find(
      (i: { size: string; scale: string }) => i.size === size && i.scale === `${scale}x`,
    );
    assert.ok(entry, `${size}@${scale}x entry`);
    assert.equal(entry.idiom, idiom);
    const b64 = `apps/ios/WatchIconMasters/${entry.filename}.b64`;
    assert.ok(existsSync(join(root, b64)), b64);
    const px = Math.round(parseFloat(size) * scale);
    assert.deepEqual(
      pngSize(Buffer.from(read(b64), "base64")),
      { width: px, height: px },
      `${entry.filename}: ${px}px`,
    );
  }
  // v0.96.6: watch master is circle-safe art of its own,
  // NOT the edge-to-edge iPhone master (circular mask crop).
  assert.notEqual(
    read("apps/ios/WatchIconMasters/AppIcon-1024.png.b64"),
    read("apps/ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64"),
  );
  // Watch target names the icon; build script decodes the
  // .b64 masters; decoded PNGs stay out of git.
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(
    (pbxproj.match(/ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;/g) ?? []).length,
    2,
    "Watch app icon name, Debug+Release",
  );
  assert.match(read("hosts/ios-app/build-ipa.sh"), /WatchIconMasters\/\*\.png\.b64/);
  assert.match(read(".gitignore"), /apps\/ios\/Watch\/Assets\.xcassets\/AppIcon\.appiconset\/\*\.png/);
});

test("watch face copy: complications available, top/bottom steps", () => {
  const view = read("apps/ios/App/WatchFaceView.swift");
  assert.match(view, /top and bottom complication slots, choose GUS/);
  assert.match(view, /Talk to Gus opens GUS on your wrist/);
  assert.doesNotMatch(view, /comes with the Watch communicator/);
  const sections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  assert.match(sections, /top and bottom complication slots, choose GUS/);
  assert.doesNotMatch(sections, /comes with the Watch communicator/);
  const entry = HELP_ENTRIES.find((e) => e.id === "watch-face");
  assert.ok(entry, "watch-face help entry");
  assert.match(entry!.body, /Talk to Gus opens GUS on your wrist/);
  assert.match(entry!.body, /GUS status shows his last reported status with its age/);
  assert.doesNotMatch(entry!.body, /comes with the Watch communicator/);
});
