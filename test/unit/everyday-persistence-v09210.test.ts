/** v0.92.10: Everyday downloads once and persists (Glenn ruling);
 * damaged/half-pair state said plainly; watch polish.
 * v0.93.0: Everyday is the new 1.55 GB Apache-2.0 Qwen3-VL-2B;
 * the older Qwen2.5-VL-3B (Qwen Research License) is a legacy
 * Advanced entry — not required, deletable, and still resolving
 * in migration until the new Everyday is downloaded. */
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
const chat = read("apps/ios/App/ChatView.swift");
const manifestJson = JSON.parse(read("apps/ios/Models/manifest.json"));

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

test("Everyday v0.93.0: new 1.55 GB Apache-2.0 required default, about 1.6 GB copy", () => {
  const everyday = manifestJson.downloads.find(
    (d: { id: string }) => d.id === "brain-qwen3-vl-2b-instruct-q4km");
  assert.ok(everyday, "new Everyday entry in manifest.json");
  assert.equal(everyday.plainName, "Everyday vision");
  assert.equal(everyday.required, true);
  assert.match(everyday.license, /Apache-2\.0/);
  assert.equal(everyday.bytes + everyday.projector.bytes, 1_552_463_168,
    "about 1.55 GB combined");
  assert.ok(manifest.includes('id: "brain-qwen3-vl-2b-instruct-q4km"'),
    "Swift brainVision is the new Everyday");
  assert.ok(chat.includes("about 1.6 GB"),
    "ChatView download copy matches the new size");
});

test("legacy Everyday: Qwen Research License, not required, deletable, resolves in migration", () => {
  const legacy = manifestJson.downloads.find(
    (d: { id: string }) => d.id === "brain-qwen25-vl-3b-instruct-q4km");
  assert.ok(legacy, "legacy Everyday entry kept in manifest.json");
  assert.equal(legacy.plainName, "Everyday vision — older (3B)");
  assert.equal(legacy.required, false);
  assert.match(legacy.license, /Qwen Research License/);
  assert.ok(legacy.plainDescription.includes("can be deleted"),
    "copy says the older brain can be deleted");
  // Deletable: the only undeletable guard is the new
  // Everyday (brainVision); the legacy entry is not it.
  assert.ok(!downloader.includes("brainVisionLegacy.id else { return }"));
  assert.ok(manifest.includes("static let brainVisionLegacy"));
  assert.ok(manifest.includes(
    "advancedEntries: [ModelDownloadEntry] = [brainSmarter, brainVisionLegacy,"),
    "legacy Everyday sits in Advanced, not Basics");
  // Migration: a phone holding only the older Everyday
  // keeps resolving to it until the new one lands.
  assert.ok(manifest.includes("v0.93.0 migration"));
  assert.ok(manifest.includes(
    "if ModelStore.isPresent(GUSModelManifest.brainVisionLegacy)"));
  assert.ok(manifest.includes("return GUSModelManifest.brainVisionLegacy"));
});
