/**
 * v0.92.10: Smarter uncensored vision — Glenn's label
 * verbatim replaces the text-only Most open Basics card
 * with huihui-ai's abliterated Qwen3-VL-4B (mradermacher
 * GGUF, Q4_K_M + Q8_0 projector, Apache-2.0). Pins read
 * from the Hugging Face API 2026-12-14. The old HauhauCS
 * text brain stays under Advanced by its stable id, so
 * existing downloads/assignments never break. Vision
 * routing asks canSeePhotos (projector pair), never a
 * hard-coded entry: a persona on this brain sees with
 * its own pair. Pinned llama.cpp b10068 >> b6907 (where
 * Qwen3-VL support landed); on-device load is the field
 * gate, not claimed here.
 *
 * v0.93.0 streamline: this 4B pair is back in Basics
 * as "Smarter uncensored vision" (the v0.92.11 8B that
 * took the slot is now the Advanced "bigger (8B)"
 * option, same stable id) — assertions below track the
 * current lineup.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const swift = read("apps/ios/Shared/ModelManifest.swift");
const vision = read("apps/ios/Shared/VisionEngine.swift");
const call = read("apps/ios/Shared/CallSession.swift");
const chat = read("apps/ios/App/ChatView.swift");
const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));

const MODEL_SHA = "20d58872549c13f5476622d2385027e1b346298558822eca8aa33cb8846d5765";
const PROJ_SHA = "cd4503cef5b48c55da5f04edd06e88f3c10344129f19bd9ebffdab32d0590a02";

test("label: 4B is Basics Smarter uncensored vision again (v0.93.0), 8B is bigger", () => {
  assert.ok(swift.includes('plainName: "Smarter uncensored vision"'));
  assert.ok(swift.includes('plainName: "Smarter uncensored vision — bigger (8B)"'),
    "the 8B keeps Glenn's label with the bigger suffix, under Advanced");
  assert.ok(!swift.includes('plainName: "Uncensored vision — smaller, faster"'),
    "the v0.92.11 demoted-4B name is gone (a doc comment still mentions it)");
  assert.ok(swift.includes(
    "Uncensored brain — almost never refuses, chats and sees photos. Requires download."));
  assert.ok(swift.includes('modelLabel: "Qwen3-VL 4B Instruct, abliterated — Q4_K_M"'));
  assert.ok(!swift.includes("Most open — uncensored (text only, requires download)"),
    "the old Basics label is gone");
});

test("manifest: exact HF pins, pair, BrainFit", () => {
  const e = manifest.downloads.find(
    (d: { id: string }) => d.id === "brain-qwen3-vl-4b-instruct-abliterated-q4km");
  assert.ok(e, "entry in manifest.json");
  assert.equal(e.bytes, 2497282496);
  assert.equal(e.sha256, MODEL_SHA);
  assert.equal(e.projector.bytes, 453974624);
  assert.equal(e.projector.sha256, PROJ_SHA);
  assert.ok(e.url.includes("mradermacher/Huihui-Qwen3-VL-4B-Instruct-abliterated-GGUF"));
  assert.ok(e.license.includes("Apache-2.0"));
  const total = e.bytes + e.projector.bytes;
  assert.equal(total, 2951257120);
  assert.ok(total < 0.4 * 8_000_000_000, "pair fits BrainFit cap on an 8 GB phone");
  // Swift embeds the same pins.
  assert.ok(swift.includes("2_497_282_496") && swift.includes(MODEL_SHA));
  assert.ok(swift.includes("453_974_624") && swift.includes(PROJ_SHA));
});

test("lineup: 4B in Basics, 8B bigger + old brain under Advanced by stable id (v0.93.0)", () => {
  assert.ok(swift.includes(
    "basicsEntries: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision]"));
  assert.ok(swift.includes(
    "advancedEntries: [ModelDownloadEntry] = [brainSmarter, brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]"));
  assert.ok(swift.includes('id: "brain-qwen3-vl-4b-instruct-abliterated-q4km"'),
    "the Basics entry keeps its stable id");
  assert.ok(swift.includes('id: "brain-qwen3-vl-8b-instruct-abliterated-iq3m"'),
    "existing 8B downloads/assignments keep resolving");
  assert.ok(swift.includes('id: "brain-qwen3-4b-instruct-2507-hauhaucs-aggressive-q4km"'),
    "existing downloads/assignments keep resolving");
  assert.ok(swift.includes('plainName: "Most open (text only)"'));
});

test("vision routing: projector pair decides, photo turns use the seeing brain in use", () => {
  assert.ok(swift.includes("var canSeePhotos: Bool { projector != nil }"));
  assert.ok(vision.includes("static func activeVisionEntry()"));
  assert.ok(vision.includes("entry.canSeePhotos, ModelStore.isPresent(entry)"));
  assert.ok(chat.includes("VisionRouting.activeVisionEntry() ?? GUSModelManifest.brainVision"),
    "chat photo turn looks through the active seeing pair");
  assert.ok(call.includes("activeBrain.canSeePhotos"),
    "call photo/Watching gates accept any seeing brain");
  assert.ok(call.includes("VisionRouting.activeVisionEntry() ?? GUSModelManifest.brainVision"),
    "Watching/photo look uses the active seeing pair");
});

test("arch evidence recorded honestly, no load claim", () => {
  assert.ok(swift.includes("qwen3vl"));
  assert.ok(swift.includes("b10068") && swift.includes("b6907"));
  assert.ok(swift.includes("field-test gate"));
});

test("version 0.100.10 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.10"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.10/);
  assert.equal((read("site-facts.json").match(/0\.100\.10/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.10/g) ?? []).length, 8);
});
