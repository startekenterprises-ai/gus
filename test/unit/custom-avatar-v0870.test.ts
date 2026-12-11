// GUS v0.87.0 — bring your own 3D avatar. The iPhone
// gains the Mac's import door: Settings → Voice picks a
// .vrm from Files, the copy lives in the app container,
// and it overrides the stock pair on the call stage for
// every persona until removed. These pins hold the
// shape: validation before copy, override precedence
// with a cache-busting revision, stock fallback, the
// Mac door surfaced in Identity, and the help text.
// (Swift itself is compiled by the archive gate; these
// pins keep the wiring from silently unwiring.)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), "utf8");

const store = read("apps/ios/App/CustomAvatarStore.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const call = read("apps/ios/App/CallView.swift");
const stage = read("apps/ios/App/VRMFaceView.swift");
const macSidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const help = read("packages/panel/src/help.ts");

test("import validates VRM shape before copying anything", () => {
  assert.match(store, /data\.prefix\(4\) == Data\("glTF"\.utf8\)/);
  assert.match(store, /json\.contains\("\\"VRM\\""\) \|\| json\.contains\("VRMC_vrm"\)/);
  const validateAt = store.indexOf("validationProblem(in: data)");
  const writeAt = store.indexOf("data.write(to: Self.fileURL");
  assert.ok(validateAt > 0 && writeAt > validateAt,
    "validation runs before the copy is written");
  assert.match(store, /startAccessingSecurityScopedResource/);
  assert.match(store, /applicationSupportDirectory/);
});

test("settings offers the import, state, and remove", () => {
  assert.match(settings, /Use my own avatar \(\.vrm\)/);
  assert.match(settings, /\.fileImporter\(/);
  assert.match(settings, /UTType\(filenameExtension: "vrm"\) \?\? \.data/);
  assert.match(settings, /Remove my avatar/);
  assert.match(settings, /customAvatar\.importModel\(from: url\)/);
});

test("stage override wins for every persona, revision-stamped", () => {
  assert.match(store, /customActive \? "\\\(stageFileName\)\?v=\\\(revision\)" : stockModelFile/);
  assert.match(call, /CustomAvatarStore\.stageModelFile\(/);
  assert.match(call, /customActive: customAvatar\.isActive/);
  // The scheme handler serves custom.vrm from the app
  // container, never the bundle.
  assert.match(stage, /"custom\.vrm": "application\/octet-stream"/);
  assert.match(stage, /CustomAvatarStore\.fileURL/);
});

test("missing or damaged import falls back to stock with a note", () => {
  assert.match(store, /var isActive: Bool \{\s*enabled && problem == nil && fileSize != nil/);
  assert.match(store, /calls use the stock 3D pair/);
  assert.match(settings, /customAvatarError \?\? customAvatar\.problem/);
});

test("mac identity surfaces the same import door, same validation", () => {
  assert.match(macSidebar, /Use my own avatar \(\.vrm\)/);
  assert.match(macSidebar, /model\.chooseCustomModel\(\)/);
  assert.match(macSidebar, /model\.removeCustomModel\(\)/);
  assert.match(macModel, /head\.prefix\(4\) == Data\("glTF"\.utf8\)/);
  assert.match(macModel, /json\.contains\("\\"VRM\\""\) \|\| json\.contains\("VRMC_vrm"\)/);
});

test("help registry explains custom avatar import on both apps", () => {
  assert.match(help, /Bring your own 3D avatar \(v0\.87\.0\)/);
  assert.match(help, /Settings → Voice/);
  assert.match(help, /Identity tab offers the same import/);
  assert.match(help, /never a blank stage/);
});

test("no imported model binary rides the repo change", () => {
  // The feature only: the store names the container
  // copy, and nothing here bundles a third model.
  assert.doesNotMatch(store, /Bundle\.main/);
  assert.match(store, /GUS ships no/);
});
