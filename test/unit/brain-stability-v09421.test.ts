/**
 * v0.94.21 (Glenn demo field report 2026-12-20): GUS kept
 * crashing/failing in a phone+watch demo after the
 * all-vision lineup move; restarting sometimes worked.
 * Stability fix: a persona/picked brain that is missing
 * or unloadable stands aside for the best downloaded
 * brain that loads, with a plain-words receipt; saved
 * assignments are never rewritten; the Vision borrow
 * knows the tier Everyday brain, not only the 2B.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const manifest = read("apps/ios/Shared/ModelManifest.swift");
const local = read("apps/ios/Shared/LocalBrain.swift");
const session = read("apps/ios/Shared/CallSession.swift");
const chat = read("apps/ios/App/ChatView.swift");
const watch = read("apps/ios/App/WatchCommunicatorHandler.swift");

test("fallback candidates: persona, pick, tier Everyday, lineup, any downloaded", () => {
  assert.ok(manifest.includes("static func fallbackCandidates("));
  assert.ok(manifest.includes("ordered.append(GUSModelManifest.everydayEntryOnThisDevice)"));
  assert.ok(manifest.includes("ordered += GUSModelManifest.basicsEntriesOnThisDevice"));
  assert.ok(manifest.includes("ordered += GUSModelManifest.downloads"));
  assert.ok(manifest.includes("ordered += CustomBrainStore.shared.entries"));
});

test("load failures remembered for the launch only, assignments preserved", () => {
  assert.ok(manifest.includes("static var sessionFailedIDs: Set<String> = []"));
  assert.ok(manifest.includes("static func noteLoadFailure("));
  // No persistence of failures, no assignment rewrite in the loader.
  assert.ok(!local.includes("PersonaBrainAssignment.setBrainID"));
  assert.ok(local.includes("Your saved brain choice is unchanged."));
});

test("loader walks candidates and receipts the fallback in plain words", () => {
  assert.ok(local.includes("static func loadWithFallback("));
  assert.ok(local.includes("ActiveBrain.fallbackCandidates(forPersonaID: personaID)"));
  assert.ok(local.includes("ActiveBrain.noteLoadFailure(entry)"));
  assert.ok(local.includes("wouldn't load just now"));
  assert.ok(local.includes("isn't downloaded"));
});

test("call, chat, watch and debate all load through the fallback", () => {
  assert.ok(session.includes("LocalBrain.loadWithFallback("));
  assert.ok(chat.includes("LocalBrain.loadWithFallback("));
  assert.ok(watch.includes("LocalBrain.loadWithFallback("));
  // The old dead-end copy is gone from every load path.
  for (const src of [session, chat, watch]) {
    assert.ok(!src.includes("wouldn't load — try deleting and re-downloading"));
  }
});

test("Vision borrow knows the best seeing brain, not only the 2B", () => {
  assert.ok(manifest.includes("static func bestVisionEntry()"));
  assert.ok(manifest.includes("if temporaryVisionOverride, let vision = bestVisionEntry()"));
  assert.ok(session.includes("needsDownload: ActiveBrain.bestVisionEntry() == nil"));
  assert.ok(chat.includes("ActiveBrain.bestVisionEntry() ?? GUSModelManifest.brainVision"));
});

test("three-vision recommended lineup kept", () => {
  assert.ok(manifest.includes(
    "basicsEntries: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision]"));
});

test("version 0.100.16 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.16"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.16"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.16;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.16"').length - 1, 2);
});
