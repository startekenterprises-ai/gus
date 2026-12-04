/**
 * v0.53.0 (roadmap item 30): the Smarter brain tier pins.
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
 *  - BrainTier defines exactly two novice choices, Standard
 *    and Smarter, mapped onto the existing manifest entries
 *    — a name over the library, never a second library.
 *  - The novice surface hides model names: the tier picker
 *    and the tier definitions carry no model, repo, or file
 *    names, and Smarter's cost (slower answers, more
 *    battery) is stated in the tier's own words.
 *  - The pick rides the existing machinery: the picker
 *    downloads and selects through ModelLibrary
 *    (download / useBrain), gates on BrainFit, and leads
 *    Settings' Brain & Models section.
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

// The tier definitions in the Swift manifest: from the enum
// to the ModelStore section that follows it.
const tierRegion = swiftManifest.slice(
  swiftManifest.indexOf("enum BrainTier"),
  swiftManifest.indexOf("/// Where downloaded models live"),
);
// The picker view: from its struct to the setup sheet that
// follows it in BrainViews.swift.
const pickerRegion = brainViews.slice(
  brainViews.indexOf("struct BrainTierPickerView"),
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
    "still exactly one required download: the standard brain",
  );
});

test("smarter tier: the Swift manifest embeds the same pins", () => {
  assert.ok(swiftManifest.includes("static let brainSmarter"));
  assert.ok(swiftManifest.includes(smarter.url));
  assert.ok(swiftManifest.includes(smarter.sha256));
  assert.ok(swiftManifest.includes("4_692_673_952"));
  assert.ok(swiftManifest.includes(smarter.fileName));
  assert.ok(
    swiftManifest.includes("brainVision, brainSmarter]"),
    "brainSmarter joins the downloads list",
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

test("smarter tier: BrainTier defines exactly the two novice choices", () => {
  assert.ok(tierRegion.length > 0, "the BrainTier enum exists");
  assert.ok(tierRegion.includes("case standard"));
  assert.ok(tierRegion.includes("case smarter"));
  assert.ok(
    tierRegion.includes("case .standard: return GUSModelManifest.brain"),
    "Standard is the existing standard brain entry",
  );
  assert.ok(
    tierRegion.includes("case .smarter: return GUSModelManifest.brainSmarter"),
    "Smarter is the new manifest entry — a name over the library, not a second library",
  );
  assert.ok(tierRegion.includes('return "Standard"'));
  assert.ok(tierRegion.includes('return "Smarter"'));
  assert.ok(
    tierRegion.includes("static func tier(forEntryID id: String) -> BrainTier?"),
    "entries resolve back to their tier",
  );
});

test("smarter tier: the novice surface hides model names", () => {
  assert.ok(pickerRegion.length > 0, "the tier picker view exists");
  for (const region of [tierRegion, pickerRegion]) {
    for (const token of ["Llama", "Qwen", "GGUF", ".gguf", "bartowski"]) {
      assert.ok(
        !region.includes(token),
        `the novice surface never names the model (${token})`,
      );
    }
  }
});

test("smarter tier: the trade is stated plainly at the pick", () => {
  assert.ok(
    tierRegion.includes("slower answers, and more battery"),
    "Smarter's cost is in the tier's own words, where the pick is made",
  );
  assert.ok(tierRegion.includes("Fast answers, easy on the battery"));
  assert.ok(pickerRegion.includes("tier.tradeoffLine"));
});

test("smarter tier: the pick rides the existing library machinery", () => {
  assert.ok(pickerRegion.includes("ModelLibrary.shared"));
  assert.ok(pickerRegion.includes("library.download(entry)"));
  assert.ok(pickerRegion.includes("library.useBrain(entry)"));
  assert.ok(pickerRegion.includes("library.state(of: entry)"));
  assert.ok(
    pickerRegion.includes("BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)"),
    "the fit gate stands at the pick, judged on total bytes",
  );
  assert.ok(pickerRegion.includes("Too big for this iPhone"));
});

test("smarter tier: the pick leads Settings' Brain & Models section", () => {
  const pickAt = settingsView.indexOf("BrainTierPickerView()");
  const listAt = settingsView.indexOf("ForEach(GUSModelManifest.downloads");
  assert.ok(pickAt >= 0, "Settings hosts the tier picker");
  assert.ok(listAt >= 0, "the full library list is still there, one level down");
  assert.ok(pickAt < listAt, "the two plain choices come before the full list");
});
