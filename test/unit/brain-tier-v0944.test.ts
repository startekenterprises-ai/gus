/**
 * v0.94.4 (Glenn 2026-12-18): move up a notch for
 * iPhone Pro Max — 4B standard, 7B smarter; 7B soft
 * limit, heavy brains Advanced not-recommended.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const manifest = read("apps/ios/Shared/ModelManifest.swift");
const brainViews = read("apps/ios/App/BrainViews.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");

test("tier read off physical memory, 12GB class separated", () => {
  assert.match(manifest, /isHighMemoryTier/);
  assert.match(manifest, /10_500_000_000/);
  assert.match(manifest, /ProcessInfo\.processInfo\.physicalMemory/);
});

test("high tier: 4B is Everyday, basics follow, names follow", () => {
  assert.match(manifest,
    /isHighMemoryTier\(physicalMemory: physicalMemory\)\s*\n?\s*\? brainSmarterVision : brainVision/);
  assert.match(manifest,
    /\[brainSmarterVision, brainSmarterVisionBigger,\s*\n?\s*brainUncensoredVision\]/);
  assert.match(manifest, /"Everyday vision — smaller \(2B\)"/);
  assert.match(settings, /basicsEntriesOnThisDevice/);
  assert.match(brainViews, /basicsEntriesOnThisDevice/);
  assert.match(localBrain, /everydayEntryOnThisDevice\.id/);
});

test("7B gap honest; high-tier Smarter is the 8B seeing brain (v0.94.20)", () => {
  assert.match(manifest, /no verified 7B iPhone entry/);
  assert.match(settings, /Smarter is the bigger 8B seeing brain/);
  assert.match(manifest, /Not recommended for most people/);
  // No invented 7B download entry.
  assert.doesNotMatch(manifest, /brain-qwen[^\"]*7b[^\"]*-q4/i);
});

test("nobody forced into a download by the tier change", () => {
  assert.match(manifest, /tierEveryday/);
  assert.match(manifest,
    /if ModelStore\.isPresent\(GUSModelManifest\.brainVision\)/);
});

test("version 0.94.20 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.94.20"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.94.20"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.94.20;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.94.20"').length - 1, 2);
});
