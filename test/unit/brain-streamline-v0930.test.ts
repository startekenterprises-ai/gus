/**
 * v0.93.0: brain streamline. Basics are phone-sized
 * (<= 3.0 GB combined), Everyday is Apache-2.0, the 8B
 * brains are Advanced "bigger" options, downloaded
 * Advanced brains are selectable in both brain menus,
 * Find-a-brain size filter gains under-4/under-8 and
 * never shows over 8 GB, MedGemma ships Advanced with
 * its HAI-DEF notice, Doctor is a second opinion.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));
const swift = read("apps/ios/Shared/ModelManifest.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const brainViews = read("apps/ios/App/BrainViews.swift");
const search = read("apps/ios/Shared/BrainSearch.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");

const basicsIds = [
  "brain-qwen3-vl-2b-instruct-q4km",
  "brain-qwen3-vl-4b-instruct-q4km",
  "brain-qwen3-vl-4b-instruct-abliterated-q4km",
  "brain-qwen3-4b-instruct-2507-q5km",
];

test("streamline: Basics are the four phone-sized brains, each <= 3.0 GB", () => {
  assert.deepEqual(
    manifest.downloads.slice(0, 4).map((d: { id: string }) => d.id),
    basicsIds);
  for (const d of manifest.downloads.slice(0, 4)) {
    const total = d.bytes + (d.projector?.bytes ?? 0);
    assert.ok(total <= 3_000_000_000, `${d.plainName} ${total} <= 3.0 GB`);
  }
  assert.ok(swift.includes(
    "basicsEntries: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision]"));
});

test("streamline: Everyday is Apache-2.0; older Everyday license corrected", () => {
  const everyday = manifest.downloads[0];
  assert.match(everyday.license, /Apache-2\.0/);
  const legacy = manifest.downloads.find(
    (d: { id: string }) => d.id === "brain-qwen25-vl-3b-instruct-q4km");
  assert.match(legacy.license, /Qwen Research License/);
  assert.equal(legacy.required, false);
  assert.ok(swift.includes("brainVisionLegacy"),
    "legacy Everyday keeps resolving for existing downloads");
});

test("streamline: 8B brains are Advanced bigger options with warning", () => {
  for (const name of [
    "Smarter vision — bigger (8B)",
    "Smarter uncensored vision — bigger (8B)",
    "Smartest — bigger (8B, text only)",
  ]) {
    const d = manifest.downloads.find(
      (x: { plainName: string }) => x.plainName === name);
    assert.ok(d, name);
    // The two vision 8Bs say "slower, warmer"; the
    // text-only Smartest bigger says "slower and
    // warmer" — same warning, either phrasing.
    assert.match(d.plainDescription, /slower(,| and) warmer/);
    assert.match(d.plainDescription, /Not recommended/);
  }
  assert.equal(manifest.downloads.length, 13, "4 Basics + 9 Advanced");
  assert.ok(swift.includes(
    "advancedEntries: [ModelDownloadEntry] = [brainSmarter, brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]"));
});

test("streamline: both brain menus offer downloaded Advanced brains", () => {
  for (const src of [picker, brainViews]) {
    assert.ok(src.includes('Section("Downloaded, from Advanced")') || src.includes('Section("Advanced, downloaded")'));
    assert.ok(src.includes("advancedEntries.filter"));
    assert.ok(src.includes("ModelStore.isPresent($0)"));
  }
});

test("streamline: size filter under 4 / under 8, never over 8 GB", () => {
  assert.ok(search.includes('case under4'));
  assert.ok(search.includes('case under8'));
  assert.ok(search.includes('"Under 4 GB"'));
  assert.ok(search.includes('"Under 8 GB"'));
  assert.ok(search.includes("file.bytes <= 8_000_000_000"));
});

test("streamline: MedGemma Advanced with HAI-DEF notice; Doctor second opinion", () => {
  const med = manifest.downloads.find(
    (d: { id: string }) => d.id === "brain-medgemma-15-4b-it-q4km");
  assert.ok(med);
  assert.match(med.license, /Health AI Developer Foundations/);
  assert.ok(settings.includes(
    "HAI-DEF is provided under and subject to the Health AI Developer Foundations Terms of Use"));
  assert.ok(localBrain.includes("A second opinion in plain words"));
  assert.ok(localBrain.includes("not a real doctor"));
});

test("streamline: persona pairings point at the new lineup", () => {
  assert.ok(!localBrain.includes(
    'pairedBrainID: "brain-llama-31-8b-instruct-q4ks"'));
  assert.ok(!localBrain.includes(
    'pairedBrainID: "brain-llama-31-8b-instruct-abliterated-q4ks"'));
  assert.ok(localBrain.includes(
    'pairedBrainID: "brain-qwen3-4b-instruct-2507-q5km"'));
  assert.ok(localBrain.includes(
    'pairedBrainID: "brain-qwen3-vl-4b-instruct-abliterated-q4km"'));
});

test("version 0.100.10 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.10"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.10"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.10;").length - 1, 8);
  const facts = read("site-facts.json");
  assert.equal(facts.split('"0.100.10"').length - 1, 2);
});
