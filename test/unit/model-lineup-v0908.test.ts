/**
 * v0.90.8: the simple model lineup — Basics + Advanced,
 * iPhone and Mac.
 *
 * The complaint: which models are loaded, how, and where
 * was a kluge on both platforms. The fix pinned here:
 *
 *  - Three Basics cards: Everyday (the vision brain,
 *    Qwen2.5-VL 3B — it chats AND sees, so it replaces
 *    the text-only Standard as the shipped default),
 *    Smarter (the bigger vision model, Qwen2.5-VL 7B),
 *    Most open (the uncensored Qwen3 4B, kept).
 *  - Smarter's iPhone card is honest: repo/file names are
 *    verified, but exact pins are not, and the ~5.5 GB
 *    pair exceeds the BrainFit cap on a 12 GB phone — so
 *    no download entry exists and the card says why. On
 *    the Mac it runs through Ollama today.
 *  - Older brains move to Advanced / techies, still
 *    downloadable and usable; Hugging Face search (any
 *    GGUF) is preserved. Nothing downloaded breaks.
 *  - Migration: a saved pick and per-persona assignments
 *    are untouched; with no pick, Everyday is the
 *    default when present, an older brain still resolves
 *    when it is all the phone holds.
 *  - Every card states Downloaded / Not downloaded, size,
 *    and In use by whom, from the one library record.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));
const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const brainViews = read("apps/ios/App/BrainViews.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const managerView = read("apps/ios/App/BrainManagerView.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const help = read("packages/panel/src/help.ts");

test("lineup: the four Basics brains are downloadable entries (v0.92.11)", () => {
  const basics = swiftManifest.match(
    /static let basicsEntries: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(basics, "basicsEntries is a literal list");
  assert.deepEqual(
    basics[1].split(",").map((s) => s.trim()),
    ["brainVision", "brainSmarterVision", "brainUncensoredVision", "brainSmarter"],
    "Everyday, Smarter vision, Smarter uncensored vision, Smartest (v0.93.0 phone-sized Basics)",
  );
  const advanced = swiftManifest.match(
    /static let advancedEntries: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(advanced, "advancedEntries is a literal list");
  assert.deepEqual(
    advanced[1].split(",").map((s) => s.trim()),
    ["brainVisionLegacy", "brainSmarterVisionBigger", "brainSmarterUncensoredVisionBigger", "brainSmarterBigger", "brainMostOpenSmarter", "brainMedGemma", "brain", "brainAggressive", "brainAbliterated"],
    "the other nine curated brains live under Advanced, still in the library (v0.93.0: 13 curated entries)",
  );
  assert.ok(!swiftManifest.includes("static let pickerEntries"),
    "the five-card picker list is gone, not hidden");
  // Settings shows the three Basics cards in order.
  const everyday = settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainVision)");
  const smarter = settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainSmarterVision)");
  const mostOpen = settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainUncensoredVision)");
  assert.ok(everyday >= 0 && smarter > everyday && mostOpen > smarter,
    "Basics cards stand Everyday, Smarter, Smarter uncensored vision");
  assert.ok(settingsView.includes('Text("Basics")'));
  assert.ok(settingsView.includes('NavigationLink("Advanced — download other models")'));
});

test("lineup: Everyday is the required default; older brains are not required", () => {
  assert.equal(manifest.downloads[0].id, "brain-qwen3-vl-2b-instruct-q4km",
    "the Everyday vision brain (Qwen3-VL 2B since v0.93.0) leads the manifest");
  assert.equal(
    manifest.downloads[0].bytes + manifest.downloads[0].projector.bytes,
    1_552_463_168, "Everyday's combined pair size");
  assert.deepEqual(
    manifest.downloads.slice(0, 4).map((d: { id: string }) => d.id),
    ["brain-qwen3-vl-2b-instruct-q4km", "brain-qwen3-vl-4b-instruct-q4km",
     "brain-qwen3-vl-4b-instruct-abliterated-q4km", "brain-qwen3-4b-instruct-2507-q5km"],
    "the four Basics ids lead, in lineup order");
  assert.equal(manifest.downloads.length, 13, "13 curated entries (v0.93.0)");
  assert.equal(manifest.downloads[0].required, true);
  assert.equal(manifest.downloads[0].plainName, "Everyday vision");
  assert.equal(
    manifest.downloads.filter((d: { required: boolean }) => d.required).length,
    1, "exactly one required download");
  const names = Object.fromEntries(
    manifest.downloads.map((d: { id: string; plainName: string }) => [d.id, d.plainName]));
  assert.equal(names["brain-qwen3-vl-2b-instruct-q4km"], "Everyday vision");
  assert.equal(names["brain-qwen3-vl-4b-instruct-q4km"], "Smarter vision");
  assert.equal(names["brain-qwen3-vl-4b-instruct-abliterated-q4km"], "Smarter uncensored vision");
  assert.equal(names["brain-qwen3-4b-instruct-2507-q5km"], "Smartest (text only)");
  assert.equal(names["brain-qwen25-vl-3b-instruct-q4km"], "Everyday vision — older (3B)");
  assert.equal(names["brain-qwen3-vl-8b-instruct-iq3m"], "Smarter vision — bigger (8B)");
  assert.equal(names["brain-qwen3-vl-8b-instruct-abliterated-iq3m"], "Smarter uncensored vision — bigger (8B)");
  assert.equal(names["brain-llama-31-8b-instruct-q4ks"], "Smartest — bigger (8B, text only)");
  assert.equal(names["brain-llama-31-8b-instruct-abliterated-q4ks"], "Most open, larger (text only)");
  assert.equal(names["brain-medgemma-15-4b-it-q4km"], "Medical knowledge (Doctor)");
  assert.equal(names["brain-qwen3-4b-instruct-2507-q4km"], "Standard");
  assert.equal(names["brain-qwen3-4b-instruct-2507-hauhaucs-aggressive-q4km"], "Most open (text only)");
  // Swift plain names match the record.
  for (const name of ["Everyday vision", "Smarter vision", "Smarter uncensored vision", "Smartest (text only)", "Everyday vision — older (3B)", "Smarter vision — bigger (8B)", "Smartest — bigger (8B, text only)", "Medical knowledge (Doctor)", "Most open (text only)", "Standard"]) {
    assert.ok(swiftManifest.includes(`plainName: "${name}"`), `Swift carries ${name}`);
  }
});

test("lineup: Mac Smarter 7B record kept, pins honestly pending, no fake download", () => {
  assert.equal(manifest.lineup.smarterVision.repository, "ggml-org/Qwen2.5-VL-7B-Instruct-GGUF");
  assert.equal(manifest.lineup.smarterVision.fileName, "Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf");
  assert.equal(manifest.lineup.smarterVision.projectorFileName, "mmproj-Qwen2.5-VL-7B-Instruct-Q8_0.gguf");
  assert.equal(manifest.lineup.smarterVision.pinsVerified, false,
    "the record says the pins are not verified yet");
  assert.ok(
    !manifest.downloads.some((d: { id: string }) => d.id.includes("7b")),
    "no unpinned 7B weight joins the downloads list");
  // The fit math that keeps it off iPhone: pair > 40% of 12 GB.
  assert.ok(manifest.lineup.smarterVision.approxBytes > 0.4 * 12_000_000_000,
    "the 7B pair exceeds the BrainFit cap on a 12 GB phone");
  assert.ok(!brainViews.includes("struct SmarterVisionCard"),
    "the not-offered card is gone — Smarter vision is a real entry (v0.92.11)");
  assert.ok(swiftManifest.includes('plainName: "Smarter vision"'));
});

test("defaults + migration: Everyday default, saved picks and older brains preserved", () => {
  assert.ok(
    localBrain.includes("pairedBrainID ?? GUSModelManifest.brainVision.id"),
    "an unpaired persona ships on Everyday — it chats and sees",
  );
  // ActiveBrain: saved pick first, then Everyday, then the older Standard.
  const resolved = swiftManifest.slice(swiftManifest.indexOf("static func resolved()"));
  const pick = resolved.indexOf("let picked = GUSModelManifest.entry(id: id)");
  const everyday = resolved.indexOf("ModelStore.isPresent(GUSModelManifest.brainVision)");
  const legacy = resolved.indexOf("ModelStore.isPresent(GUSModelManifest.brain)");
  assert.ok(pick >= 0 && everyday > pick && legacy > everyday,
    "migration order: saved pick, Everyday, older brain, then the library");
  // Shipped pairings that cannot move yet stay put.
  assert.ok(localBrain.includes('pairedBrainID: "brain-qwen3-4b-instruct-2507-q5km"'),
    "the thinkers ship on Smartest (text only) since v0.93.0");
  assert.ok(localBrain.includes('pairedBrainID: "brain-qwen3-vl-4b-instruct-abliterated-q4km"'),
    "Nicole and the Devil ship on Smarter uncensored vision since v0.93.0");
  assert.ok(!localBrain.includes('pairedBrainID: "brain-llama-31-8b-instruct-q4ks"'),
    "no persona ships on an 8B Advanced brain anymore");
});

test("cards: state, size, and in-use-by on every brain card", () => {
  assert.ok(brainViews.includes('"Downloaded · on this iPhone · \\(entry.sizeText) on disk"'));
  assert.ok(brainViews.includes('"Not downloaded · \\(entry.sizeText) download'));
  assert.ok(brainViews.includes('Text("In use by \\(inUseByNames.joined(separator: ", "))")'),
    "the card names the personas who think with this brain");
  assert.ok(brainViews.includes("$0.assignedBrainID == entry.id"),
    "in-use-by reads the same assignment resolution the call uses");
  assert.ok(brainViews.includes('Text("In use now")'));
});

test("advanced: older brains, on-device inventory, and any-model search preserved", () => {
  assert.ok(managerView.includes("GUSModelManifest.advancedEntries"),
    "Advanced lists the older brains");
  assert.ok(managerView.includes('Text("Not downloaded")'),
    "not-downloaded brains listed separately (v0.92.11)");
  assert.ok(managerView.includes("BrainSearchSections()"),
    "Hugging Face search — any GGUF — survives under Advanced");
  assert.ok(managerView.includes("library.downloadedEntries"),
    "the on-this-iPhone inventory survives");
  assert.ok(managerView.includes('Text("Downloaded brains")'));
});

test("mac: the same Basics lineup over Advanced, Ollama underneath", () => {
  for (const name of ['"Everyday vision"', '"Smarter vision (requires download)"', '"Smarter uncensored vision"', '"Smartest (text only)"']) {
    assert.ok(macSettings.includes(name), `Mac Basics card ${name}`);
  }
  assert.ok(macSettings.includes('ollamaModel: "qwen2.5vl:3b"'), "Everyday on Mac");
  assert.ok(macSettings.includes('ollamaModel: "qwen2.5vl:7b"'), "Smarter runs on Mac today");
  assert.ok(macSettings.includes('ollamaModel: "dolphin3"'), "Mac uncensored slot unchanged (v0.93.0)");
  assert.ok(macSettings.includes('ollamaModel: "llama3.1:8b"'), "Mac Smartest unchanged (v0.93.0)");
  assert.ok(macSettings.includes(
    "The larger brain on this Mac — thinks harder, slower. Text only, cannot see photos. Requires download."),
    "the Mac Smartest line says larger-on-this-Mac, not the iPhone line");
  assert.ok(macSettings.includes("Advanced — download other models"),
    "the provider fields are the Advanced door, still whole");
  assert.ok(macSettings.includes("ollama pull"), "the honest download story is on the card");
  assert.ok(read("packages/control-plane/src/providers.ts").includes('ollama: "qwen2.5vl:3b"'),
    "the suggested local model is Everyday");
});

test("help: the brains entry teaches Basics + Advanced", () => {
  assert.ok(help.includes("Four Basics brains"));
  assert.ok(help.includes("Everyday vision on the iPhone is Qwen3-VL 2B"));
  assert.ok(help.includes("Smarter uncensored vision is the abliterated Qwen3-VL 4B"));
  assert.ok(help.includes("on this Mac it runs Qwen2.5-VL 7B"));
  assert.ok(help.includes("Medical knowledge (Doctor), under Advanced, is MedGemma 1.5"));
  assert.ok(help.includes("Advanced — download other models"));
  assert.ok(!help.includes("rides along in Manage brains"),
    "the old lineup copy is gone");
});
