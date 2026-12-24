/**
 * v0.94.5 (Glenn 2026-12-18): "Create avatar on the
 * phone is crashing." Likely culprits hardened: full-
 * resolution photo decode on the main actor (the
 * 48 MP jetsam pattern fixed for board images in
 * v0.93.1/v0.93.6 but not here), state mutation from
 * unstructured tasks, synchronous generation on
 * appear, unchecked camera availability.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const creator = read("apps/ios/App/AvatarCreator.swift");
const macCreator = read("hosts/mac-app/Sources/GusApp/AvatarCreator.swift");
const view = read("apps/ios/App/AvatarCreatorView.swift");
const library = read("apps/ios/App/AvatarLibrary.swift");
const store = read("apps/ios/App/CustomAvatarStore.swift");

test("no force unwraps or unchecked indexing in creator files", () => {
  for (const [name, src] of [
    ["creator", creator],
    ["view", view],
    ["library", library],
    ["store", store],
  ] as const) {
    assert.doesNotMatch(src, /try!|as!|fatalError/, name);
    assert.doesNotMatch(src, /\)!|\]!/, name);
    assert.doesNotMatch(src, /presets\[0\]|urls\(.*\)\[0\]/, name);
  }
  assert.match(creator, /guard ids\.count == 4/);
  assert.match(view, /presets\.first/);
});

test("photo decode is bounded: raw cap + ImageIO thumbnail off main", () => {
  assert.match(view, /enum AvatarPhotoCodec/);
  assert.match(view, /maxRawBytes = 25_000_000/);
  assert.match(view, /CGImageSourceCreateThumbnailAtIndex/);
  assert.match(view, /kCGImageSourceThumbnailMaxPixelSize/);
  assert.doesNotMatch(view, /UIImage\(data: data\)/);
  assert.match(view, /Task\.detached/);
  assert.match(view, /MainActor\.run/);
});

test("generation off main actor with progress and stale-drop", () => {
  assert.match(view, /generationToken/);
  assert.match(view, /Making your avatar/);
  assert.match(view, /guard token == generationToken/);
  assert.match(view, /\.disabled\(generating\)/);
  assert.match(creator, /AvatarCreatorOptions: Equatable, Sendable/);
  assert.equal(macCreator, creator);
});

test("camera availability checked, single main-actor callback", () => {
  assert.match(view, /isSourceTypeAvailable\(\.camera\)/);
  assert.match(view, /camera isn't available/);
  assert.match(view, /guard !finished else \{ return \}/);
  assert.match(view, /DispatchQueue\.main\.async/);
});

test("preview failure is plain words, stage falls back to stock", () => {
  assert.match(view, /customActive: previewed/);
  assert.match(view, /preview couldn't be made/);
  assert.match(view, /FileManager\.default\.fileExists/);
});

test("library ids are path-safe", () => {
  assert.match(library, /let safe = id\.filter/);
});

test("sheet init does no work: deferred past first frame (Glenn: crash on tap)", () => {
  // No observed store in the sheet initializer path.
  assert.doesNotMatch(view, /@ObservedObject[^\n]*\n[^\n]*CustomAvatarStore/);
  assert.doesNotMatch(view, /@StateObject/);
  // Placeholder first; stage web view only after preview.
  assert.match(view, /if previewed \{\s+stageView/);
  assert.match(view, /Your avatar will appear here/);
  // onAppear defers backup IO + generation.
  assert.match(view, /Task\.sleep/);
  assert.match(view, /Deferred past first frame/);
});

test("version 0.100.10 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.10"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.10"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.10;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.10"').length - 1, 2);
});
