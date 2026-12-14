/** v0.92.10: Everyday downloads once and persists (Glenn ruling);
 * damaged/half-pair state said plainly; watch polish. */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const manifest = read("apps/ios/Shared/ModelManifest.swift");
const downloader = read("apps/ios/Shared/ModelDownloader.swift");
const brains = read("apps/ios/App/BrainViews.swift");
const watch = read("apps/ios/Watch/WatchCommunicatorView.swift");

test("storage: Application Support, backup-excluded, never Caches", () => {
  assert.ok(manifest.includes(".applicationSupportDirectory"));
  assert.ok(manifest.includes("isExcludedFromBackup = true"));
  assert.ok(!manifest.includes("urls(for: .cachesDirectory, in: .userDomainMask)[0]"));
});

test("migration: legacy spots adopted by name+pinned size", () => {
  assert.ok(manifest.includes("adoptLegacyDownloads()"));
  assert.ok(manifest.includes(".cachesDirectory"));
  assert.ok(downloader.includes("ModelStore.adoptLegacyDownloads()"));
});

test("state from disk: damaged/half-pair is a plain repair, not silent", () => {
  assert.ok(manifest.includes("enum Health"));
  assert.ok(manifest.includes("only the missing part downloads"));
  assert.ok(downloader.includes("ModelStore.health(of: entry)"));
});

test("Everyday undeletable, others deletable, copy present", () => {
  assert.ok(brains.includes("Downloads once, stays on this iPhone."));
  assert.ok(brains.includes("entry.id != GUSModelManifest.brainVision.id"));
  assert.ok(downloader.includes("guard entry.id != GUSModelManifest.brainVision.id else { return }"));
});

test("watch: name/status on top scrim, pills un-truncated", () => {
  assert.ok(watch.includes("off the face"));
  assert.ok(watch.includes('case nameTag = "Name"'));
  assert.ok(watch.includes('case message = "Message"'));
  assert.ok(watch.includes('case captions = "Captions"'));
  assert.ok(watch.includes(".fixedSize()"));
});

test("Smarter vision is a downloadable Basics row (v0.92.11)", () => {
  assert.ok(!brains.includes("Mac only for now; too big for iPhone memory."));
  assert.ok(!brains.includes("struct SmarterVisionCard"));
});
