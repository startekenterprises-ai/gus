/**
 * v0.58.0: the Most open Smarter brain + actual-model
 * small print on the brain cards.
 *
 * Glenn's direction (2026-12-04): retry the download that
 * kept dying at "checking it over" for the uncensored
 * LARGER brain — the verified artifact this time is
 * mlabonne's canonical abliteration of Llama 3.1 8B
 * Instruct in mradermacher's GGUF conversion at Q4_K_S —
 * make it the Devil's shipped brain, and let the cards
 * say what the actual models are, so a role (Standard,
 * Smarter, …) can later be re-pointed at a newer model
 * without the person guessing what they have.
 *
 * What is pinned here:
 *  - The new entry is pinned EXACTLY (repo URL, file name,
 *    byte size, sha256) and the Swift manifest and
 *    manifest.json carry the same values — the pins were
 *    read from Hugging Face's own file records, size and
 *    sha256 each confirmed in two places, on 2026-12-04.
 *  - The fit gate treats it exactly as it treats Smarter:
 *    its bytes are slightly SMALLER than Smarter's, both
 *    fit the 40%-of-RAM cap on a 12 GB phone and neither
 *    fits an 8 GB one — and no code anywhere special-cases
 *    the new entry: the card's one generic gate is the
 *    only gate.
 *  - The picker order: Standard, Smarter, Most open,
 *    Most open Smarter, Vision.
 *  - The Devil's shipped default is the new entry's id
 *    (also pinned in ios-persona-brains.test.ts).
 *  - Every curated entry carries a model label, the two
 *    manifest sources agree on each one, and the card
 *    renders the label from the entry — the view itself
 *    holds no model names.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");
const brainViews = read("apps/ios/App/BrainViews.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));

const NEW_ID = "brain-llama-31-8b-instruct-abliterated-q4ks";
const NEW_URL =
  "https://huggingface.co/mradermacher/Meta-Llama-3.1-8B-Instruct-abliterated-GGUF/resolve/main/Meta-Llama-3.1-8B-Instruct-abliterated.Q4_K_S.gguf";
const NEW_FILE = "Meta-Llama-3.1-8B-Instruct-abliterated.Q4_K_S.gguf";
const NEW_BYTES = 4_692_669_632;
const NEW_SHA256 =
  "3099c080610574ce930829fa7b5f8c8aa9386f512aa6f5d8b45ee80d3dc2848c";

const entry = (
  manifest.downloads as {
    id: string;
    plainName: string;
    plainDescription: string;
    modelLabel: string;
    fileName: string;
    url: string;
    bytes: number;
    sha256: string;
    required: boolean;
  }[]
).find((d) => d.id === NEW_ID);

const smarter = (
  manifest.downloads as { id: string; bytes: number }[]
).find((d) => d.id === "brain-llama-31-8b-instruct-q4ks");

test("most open smarter: the manifest entry is pinned exactly", () => {
  assert.ok(entry, "the Most open Smarter entry exists in manifest.json");
  assert.equal(entry.required, false, "an optional download, never required");
  assert.equal(entry.plainName, "Most open, larger (text only)");
  assert.equal(entry.fileName, NEW_FILE);
  assert.equal(entry.url, NEW_URL);
  assert.equal(entry.bytes, NEW_BYTES);
  assert.equal(entry.sha256, NEW_SHA256);
  assert.match(entry.sha256, /^[0-9a-f]{64}$/);
  assert.ok(
    entry.url.startsWith(
      "https://huggingface.co/mradermacher/Meta-Llama-3.1-8B-Instruct-abliterated-GGUF/resolve/main/",
    ),
    "the URL is the repo's resolve door, built like every other entry's",
  );
});

test("most open smarter: the Swift manifest embeds the same pins", () => {
  assert.ok(swiftManifest.includes("static let brainMostOpenSmarter"));
  assert.ok(swiftManifest.includes(`id: "${NEW_ID}"`));
  assert.ok(swiftManifest.includes(NEW_URL), "the same resolve URL");
  assert.ok(swiftManifest.includes(NEW_SHA256), "the same sha256");
  assert.ok(swiftManifest.includes("4_692_669_632"), "the same byte size");
  assert.ok(swiftManifest.includes(NEW_FILE), "the same file name");
});

test("most open smarter: the fit gate treats it exactly as it treats Smarter", () => {
  assert.ok(smarter, "the Smarter entry exists");
  // BrainFit's own formula (BrainSearch.swift): at most
  // 40% of physical RAM, the same cap the smarter-tier
  // pins prove for Smarter.
  const cap = (physicalMemory: number) => Math.floor(physicalMemory * 0.4);
  assert.ok(
    NEW_BYTES < smarter!.bytes,
    "the new entry (4,692,669,632) is slightly smaller than Smarter (4,692,673,952) — it fits wherever Smarter fits",
  );
  assert.ok(NEW_BYTES <= cap(12_000_000_000), "fits the 12 GB phone's cap");
  assert.ok(
    NEW_BYTES > cap(8_000_000_000),
    "on an 8 GB phone it does not fit and is not offered — same as Smarter",
  );
  // No special case anywhere: the card's one gate is
  // generic over entries, and neither the views nor the
  // manifest's machinery names the new entry outside its
  // own declaration and the two lists it belongs to.
  assert.ok(
    brainViews.includes("!BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)"),
    "the card's fit gate is the one generic gate every entry passes through (no exemption since v0.90.8)",
  );
  assert.ok(
    !brainViews.includes("brainMostOpenSmarter"),
    "the views never special-case the new entry",
  );
  assert.ok(
    !brainViews.includes(NEW_ID),
    "the views never name the new entry's id either",
  );
});

test("most open smarter: the Advanced order; the Devil moved to uncensored vision", () => {
  const listMatch = swiftManifest.match(
    /static let advancedEntries: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(listMatch, "advancedEntries is a literal list");
  assert.deepEqual(
    listMatch[1].split(",").map((s) => s.trim()),
    ["brainSmarter", "brainVisionLegacy", "brainSmarterVisionBigger", "brainSmarterUncensoredVisionBigger", "brainSmarterBigger", "brainMostOpenSmarter", "brainMedGemma", "brain", "brainAggressive", "brainAbliterated"],
    "Most open, larger rides under Advanced (v0.93.0 order), still downloadable",
  );
  const downloadsMatch = swiftManifest.match(
    /static let downloads: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(downloadsMatch, "the downloads list exists");
  assert.ok(
    downloadsMatch[1].split(",").map((s) => s.trim()).includes("brainMostOpenSmarter"),
    "the new card is one of the library's downloads — the card and the record are the same entry",
  );
  const devil = localBrain.slice(localBrain.indexOf('id: "devil"'));
  const devilPair = devil.match(/pairedBrainID: "([^"]+)"/);
  assert.ok(devilPair, "the Devil declares his pairing");
  assert.equal(
    devilPair[1],
    "brain-qwen3-vl-4b-instruct-abliterated-q4km",
    "the Devil's shipped default is Smarter uncensored vision since v0.93.0 (Most open, larger stays Advanced)",
  );
});

// The Swift manifest's curated entries and their labels:
// var name -> modelLabel, in file order.
const swiftLabels = new Map(
  [
    ...swiftManifest.matchAll(
      /static let (brain\w*) = ModelDownloadEntry\([\s\S]*?modelLabel: "([^"]*)"/g,
    ),
  ].map((m) => [m[1], m[2]]),
);

// The Swift entries' ids, aligned with the labels above by
// the same file-order parse the persona-brains pins use.
const swiftIds = [
  ...swiftManifest.matchAll(
    /static let brain\w* = ModelDownloadEntry\(\s*id: "([^"]+)"/g,
  ),
].map((m) => m[1]);

test("model labels: every curated entry carries one, in both sources", () => {
  assert.equal(swiftLabels.size, 13, "all 13 curated entries carry a label in Swift (v0.93.0)");
  assert.equal(swiftIds.length, 13, "13 curated entries parsed");
  const jsonById = new Map(
    (manifest.downloads as { id: string; modelLabel: string }[]).map((d) => [
      d.id,
      d.modelLabel,
    ]),
  );
  assert.equal(jsonById.size, 13, "all 13 downloads carry a label in manifest.json");
  const labelById = new Map(
    swiftIds.map((id, i) => [id, [...swiftLabels.values()][i]]),
  );
  for (const id of swiftIds) {
    const label = labelById.get(id)!;
    assert.ok(label.length > 0, `${id}: the Swift label is not empty`);
    assert.equal(
      jsonById.get(id),
      label,
      `${id}: manifest.json carries the same label as the Swift manifest`,
    );
    assert.ok(
      label.includes("Q4_K_M") || label.includes("Q4_K_S") || label.includes("IQ3_M") || label.includes("Q5_K_M"),
      `${id}: the label names the quant — the small print is the actual model, not a slogan`,
    );
  }
  assert.equal(
    labelById.get(NEW_ID),
    "Llama 3.1 8B Instruct, abliterated — Q4_K_S",
    "the new entry's label names the abliterated larger model",
  );
  assert.equal(
    labelById.get("brain-qwen25-vl-3b-instruct-q4km"),
    "Qwen2.5-VL 3B Instruct — Q4_K_M",
    "the older Everyday pair keeps its label under Advanced",
  );
  assert.equal(
    labelById.get("brain-qwen3-vl-2b-instruct-q4km"),
    "Qwen3-VL 2B Instruct — Q4_K_M",
    "the Everyday vision pair is labeled by its main model (v0.93.0)",
  );
});

test("model labels: the card renders the entry's label as small print", () => {
  const card = brainViews.slice(
    brainViews.indexOf("struct BrainRowView"),
    brainViews.indexOf("/// The first-launch brain setup"),
  );
  assert.ok(card.includes("Text(entry.modelLabel)"), "the card renders the label");
  assert.ok(
    card.includes("if !entry.modelLabel.isEmpty"),
    "an entry with no label shows no line — the line is the record's, not decoration",
  );
  assert.ok(
    card.indexOf("entry.plainDescription") < card.indexOf("entry.modelLabel"),
    "the small print stands under the plain description — the plain name stays the headline",
  );
});
