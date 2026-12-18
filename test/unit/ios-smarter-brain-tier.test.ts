/**
 * v0.53.0 (roadmap item 30): the Smarter brain tier pins.
 * v0.56.0: the tier PICK is gone — the Smarter card in
 * Settings' picker list IS the Smarter entry, one surface
 * with one state (see ios-brain-picker.test.ts for the
 * single-surface pins). What stays pinned here is the
 * Smarter entry itself and the fit math behind it.
 *
 * What is pinned here:
 *  - The Smarter entry in apps/ios/Models/manifest.json is
 *    pinned exactly (https URL, sha256, byte size) and the
 *    Swift manifest embeds the same pins — the JSON is the
 *    record, the Swift is the runtime copy (the same sync
 *    discipline as ios-ondevice-models.test.ts).
 *  - The quant choice is the fit gate's, proven in numbers:
 *    at the BrainFit formula (40% of physical RAM), Q4_K_S
 *    fits a 12 GB phone and Q4_K_M does not — that is why
 *    the tier ships Q4_K_S. On an 8 GB phone the tier does
 *    not fit at all and is not offered.
 *  - The Smarter brain is one of the picker cards
 *    (GUSModelManifest.pickerEntries) — the same manifest
 *    entry the library downloads and ActiveBrain selects,
 *    never a second record. No BrainTier layer remains.
 *  - Model names on the surface are the manifest's record,
 *    never literals in the views: the picker list and the
 *    card source carry no model, repo, or file names. (At
 *    v0.53.0 the surface hid model names outright; v0.58.0
 *    — Glenn's ask — shows the actual model as small print
 *    on the card, rendered from the entry's own modelLabel,
 *    so the card and the record still cannot disagree.)
 *    Smarter's cost (slower answers, more battery) is
 *    stated in the entry's own one-line description, which
 *    the card renders.
 *  - The card rides the existing machinery: it downloads
 *    and selects through ModelLibrary (download / useBrain),
 *    gates on BrainFit, and is what Settings hosts.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const manifest = JSON.parse(
  readFileSync(join(root, "apps/ios/Models/manifest.json"), "utf8"),
);
const swiftManifest = readFileSync(
  join(root, "apps/ios/Shared/ModelManifest.swift"),
  "utf8",
);
const brainSearch = readFileSync(
  join(root, "apps/ios/Shared/BrainSearch.swift"),
  "utf8",
);
const brainViews = readFileSync(
  join(root, "apps/ios/App/BrainViews.swift"),
  "utf8",
);
const settingsView = readFileSync(
  join(root, "apps/ios/App/SettingsView.swift"),
  "utf8",
);

const smarter = manifest.downloads.find(
  (d: { id: string }) => d.id === "brain-llama-31-8b-instruct-q4ks",
);

// The picker list in the Swift manifest: the four cards,
// from the list itself to the entry(id:) door that follows.
const pickerListRegion = swiftManifest.slice(
  swiftManifest.indexOf("static let basicsEntries"),
  swiftManifest.indexOf("static func entry(id:"),
);
// The card view: from its struct to the setup sheet that
// follows it in BrainViews.swift.
const cardRegion = brainViews.slice(
  brainViews.indexOf("struct BrainRowView"),
  brainViews.indexOf("/// The first-launch brain setup"),
);

test("smarter tier: the manifest entry is pinned exactly", () => {
  assert.ok(smarter, "the Smarter entry exists in manifest.json");
  assert.equal(smarter.required, false, "an optional download, never required");
  assert.equal(
    smarter.fileName,
    "Meta-Llama-3.1-8B-Instruct-Q4_K_S.gguf",
  );
  assert.equal(
    smarter.url,
    "https://huggingface.co/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/resolve/main/Meta-Llama-3.1-8B-Instruct-Q4_K_S.gguf",
  );
  // Verified against the file's Hugging Face LFS pointer
  // (oid + size) on 2026-12-03.
  assert.equal(smarter.bytes, 4_692_673_952);
  assert.equal(
    smarter.sha256,
    "7b04439ae150b98bb52c219bcbbd6838d0e8d796d5295560d7d9c1f3fa836578",
  );
  assert.match(smarter.license, /Llama 3\.1 Community License/);
  assert.equal(
    manifest.downloads.filter((d: { required: boolean }) => d.required).length,
    1,
    "still exactly one required download: Everyday vision",
  );
});

test("smarter tier: the Swift manifest embeds the same pins", () => {
  assert.ok(swiftManifest.includes("static let brainSmarterBigger"),
    "the Llama 8B entry is Smartest — bigger since v0.93.0");
  assert.ok(swiftManifest.includes('plainName: "Smartest — bigger (8B, text only)"'));
  assert.ok(swiftManifest.includes(smarter.url));
  assert.ok(swiftManifest.includes(smarter.sha256));
  assert.ok(swiftManifest.includes("4_692_673_952"));
  assert.ok(swiftManifest.includes(smarter.fileName));
  assert.ok(
    swiftManifest.includes("brainSmarter, brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]"),
    "the downloads list is Basics then Advanced, in lineup order (v0.93.0)",
  );
});

test("smarter tier: the fit math — Q4_K_S fits a 12 GB phone, Q4_K_M does not", () => {
  // BrainFit's own formula (BrainSearch.swift): a brain may
  // occupy at most 40% of physical RAM.
  assert.ok(brainSearch.includes("static let ramFraction = 0.40"));
  const cap = (physicalMemory: number) => Math.floor(physicalMemory * 0.4);
  const phone12GB = 12_000_000_000;
  assert.equal(cap(phone12GB), 4_800_000_000);
  assert.ok(
    smarter.bytes <= cap(phone12GB),
    "Q4_K_S (4,692,673,952) fits the 12 GB cap with room to spare",
  );
  // The reason the tier is Q4_K_S and not Q4_K_M: the M
  // quant's verified size is over the same cap.
  const q4kmBytes = 4_920_739_232;
  assert.ok(
    q4kmBytes > cap(phone12GB),
    "Q4_K_M (4,920,739,232) is over the 12 GB cap — stepped down by the gate, not by taste",
  );
  assert.ok(
    smarter.bytes > cap(8_000_000_000),
    "on an 8 GB phone the tier does not fit and is not offered",
  );
});

test("smarter tier: the older Smarter is an Advanced entry over the same library — no tier layer", () => {
  assert.ok(pickerListRegion.length > 0, "the Basics list exists");
  assert.ok(
    pickerListRegion.includes("[brainVision, brainSmarterVision, brainUncensoredVision, brainSmarter]"),
    "the downloadable Basics cards are the manifest entries themselves (v0.93.0)",
  );
  assert.ok(
    pickerListRegion.includes("[brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]"),
    "the 8B brains and MedGemma stand in Advanced (v0.93.0)",
  );
  assert.ok(
    !swiftManifest.includes("enum BrainTier"),
    "the v0.53.0 tier layer is gone — the card is the entry, not a name over it",
  );
  assert.ok(
    !brainViews.includes("BrainTierPickerView"),
    "the separate tier pick is gone from the views",
  );
});

test("smarter tier: the card names the model from the record, never a literal", () => {
  assert.ok(cardRegion.length > 0, "the card view exists");
  // v0.58.0: the card DOES show the actual model now — as
  // small print rendered from the entry's own modelLabel.
  // What must never come back is a model name written in
  // the view or the list themselves: a literal would drift
  // from the manifest record the download verifies against.
  assert.ok(
    cardRegion.includes("entry.modelLabel"),
    "the card renders the entry's model label — the record speaks, not the view",
  );
  const listLines = pickerListRegion.split("\n").filter((l) => l.includes("Entries: [ModelDownloadEntry]")).join("\n");
  for (const region of [listLines, cardRegion]) {
    for (const token of ["Llama", "Qwen", "GGUF", ".gguf", "bartowski"]) {
      assert.ok(
        !region.includes(token),
        `no model name is written into the surface itself (${token})`,
      );
    }
  }
});

test("smarter tier: the trade is stated plainly on the card", () => {
  assert.ok(
    swiftManifest.includes("thinks harder, slower"),
    "the bigger Smartest's cost is in the entry's own one-line description",
  );
  assert.ok(
    cardRegion.includes("entry.plainDescription"),
    "the card renders that line — the trade is stated where the pick is made",
  );
});

test("smarter tier: the card rides the existing library machinery", () => {
  assert.ok(cardRegion.includes("ModelLibrary.shared"));
  assert.ok(cardRegion.includes("library.download(entry)"));
  assert.ok(cardRegion.includes("library.useBrain(entry)"));
  assert.ok(cardRegion.includes("library.state(of: entry)"));
  assert.ok(
    cardRegion.includes("BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)"),
    "the fit gate stands at the card, judged on total bytes",
  );
  assert.ok(cardRegion.includes("Too big for this iPhone"));
});

test("smarter tier: Settings hosts the Basics cards", () => {
  assert.ok(
    settingsView.includes("BrainRowView(entry: GUSModelManifest.brainSmarterVision)"),
    "Settings' Brains section is the Basics cards, Smarter among them",
  );
  assert.ok(
    !settingsView.includes("BrainTierPickerView()"),
    "no second, tier-shaped control stands above the cards",
  );
});
