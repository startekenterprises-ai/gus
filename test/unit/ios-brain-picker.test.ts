/**
 * v0.56.0: the single brain surface pins.
 *
 * Glenn's field report on v0.55.0 (2026-12-04, with a
 * screenshot): the iOS brain options were a wall of text,
 * Smarter appeared TWICE (the v0.53.0 tier pick and the
 * library's Smarter card — and they could disagree), and
 * switching felt like it needed a re-download. The fix:
 *
 *  - ONE surface: Settings' Brains section is the picker
 *    cards (GUSModelManifest.pickerEntries) and nothing
 *    else. The tier pick and the duplicate library list
 *    are gone; no BrainTier layer remains anywhere.
 *  - One source of truth: the cards ARE the manifest
 *    entries — the same ids drive ModelLibrary's state,
 *    the download records, and ActiveBrain — so a card can
 *    never offer Download for a brain that is on the phone:
 *    its ready state offers Use, and only Use.
 *  - Persistence: activation (ModelLibrary.useBrain) is
 *    presence-guarded and contains no download call at
 *    all; files live in Application Support and launch
 *    reconciliation settles them back to ready — switching
 *    between downloaded brains is a defaults write.
 *  - The manager: "Manage brains" holds the on-device
 *    list with per-model sizes and the total storage, the
 *    rest of the curated library, and the same Hugging
 *    Face search sections the standalone screen hosts.
 *  - Cards stay cards: every curated description is one
 *    short line, and the card renders it exactly once.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");
const modelDownloader = read("apps/ios/Shared/ModelDownloader.swift");
const brainViews = read("apps/ios/App/BrainViews.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const managerView = read("apps/ios/App/BrainManagerView.swift");
const searchView = read("apps/ios/App/BrainSearchView.swift");

function swiftFiles(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(join(root, dir), { withFileTypes: true })) {
    const p = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...swiftFiles(p));
    else if (entry.name.endsWith(".swift")) out.push(p);
  }
  return out;
}

// The card view: from its struct to the setup sheet that
// follows it in BrainViews.swift.
const cardRegion = brainViews.slice(
  brainViews.indexOf("struct BrainRowView"),
  brainViews.indexOf("/// The first-launch brain setup"),
);

test("one surface: no tier control survives anywhere in the iOS app", () => {
  for (const file of swiftFiles("apps/ios")) {
    const source = read(file);
    assert.ok(
      !source.includes("BrainTier"),
      `${file} carries no BrainTier layer — the tier pick is gone, not hidden`,
    );
    assert.ok(
      !source.includes("BrainTierPickerView"),
      `${file} carries no tier picker view`,
    );
  }
  assert.ok(!settingsView.includes("Find a brain (advanced)"),
    "the old Advanced link is gone — the door is Manage brains");
});

test("one surface: Settings' Brains section is the Basics cards, once", () => {
  // v0.90.8: three Basics cards (Everyday, Smarter, Most
  // open) replace the five picker cards.
  assert.ok(settingsView.includes('Text("Basics")'), "the Basics lineup heads the section");
  assert.ok(settingsView.includes("BrainRowView(entry: GUSModelManifest.brainSmarterVision)"), "Smarter vision stands as its own downloadable card (v0.92.11)");
  assert.ok(
    !settingsView.includes("ForEach(GUSModelManifest.downloads"),
    "the duplicate full-library list no longer stands in Settings",
  );
  assert.ok(
    !settingsView.includes("ForEach(customBrains.entries"),
    "custom rows no longer stand in Settings — they live in the manager",
  );
  assert.ok(
    settingsView.includes("BrainRowView(entry: GUSModelManifest.brainSmarter)"),
    "Smartest (text only) is the fourth Basics card (v0.91.7)",
  );
  assert.ok(settingsView.includes('shelfHeader("Brain & Models"'), "the section is Brain & Models (v0.91.0 grouping)");
});

test("one source of truth: the Basics list is the manifest entries, in order", () => {
  const listMatch = swiftManifest.match(
    /static let basicsEntries: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(listMatch, "basicsEntries is a literal list of entries");
  const cards = listMatch[1].split(",").map((s) => s.trim());
  assert.deepEqual(
    cards,
    ["brainVision", "brainSmarterVision", "brainUncensoredVision", "brainSmarter"],
    "the four Basics brains are all downloadable entries (v0.93.0 phone-sized lineup)",
  );
  const downloadsMatch = swiftManifest.match(
    /static let downloads: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(downloadsMatch, "the downloads list exists");
  const downloads = downloadsMatch[1].split(",").map((s) => s.trim());
  for (const card of cards) {
    assert.ok(
      downloads.includes(card),
      `${card} is one of the library's downloads — the card and the record are the same entry`,
    );
  }
});

test("one source of truth: a downloaded brain's card offers Use, never Download", () => {
  const readyRegion = cardRegion.slice(
    cardRegion.indexOf("case .ready:"),
    cardRegion.indexOf("case .failed"),
  );
  assert.ok(readyRegion.length > 0, "the card has a ready state");
  assert.ok(readyRegion.includes("Downloaded · on this iPhone"), "ready says downloaded, and where");
  assert.ok(readyRegion.includes('Button("Use this brain")'), "ready offers Use");
  assert.ok(
    readyRegion.includes("library.useBrain(entry)"),
    "Use is the library's activation, the only one",
  );
  assert.ok(
    !readyRegion.includes('Button("Download")'),
    "the ready state never offers a download — the v0.55.0 contradiction cannot recur (the word Downloaded is its state, not a button)",
  );
  // And the not-downloaded state is the only one holding
  // the Download button.
  const downloadButtons = cardRegion.split('Button("Download")').length - 1;
  assert.equal(downloadButtons, 1, "exactly one Download button on the card");
  const notDownloadedRegion = cardRegion.slice(
    cardRegion.indexOf("case .notDownloaded:"),
    cardRegion.indexOf("case .downloading"),
  );
  assert.ok(notDownloadedRegion.includes('Button("Download")'));
  assert.ok(notDownloadedRegion.includes("library.download(entry)"));
});

test("persistence: activation never routes through the downloader", () => {
  const start = modelDownloader.indexOf("func useBrain(_ entry: ModelDownloadEntry)");
  assert.ok(start >= 0, "useBrain exists");
  const body = modelDownloader.slice(start, modelDownloader.indexOf("\n    }", start));
  assert.ok(
    body.includes("guard ModelStore.isPresent(entry) else { return }"),
    "activation turns away a brain that is not already on the phone",
  );
  assert.ok(body.includes("ActiveBrain.select(entry)"), "activation is the pick write");
  assert.ok(
    !body.includes("download"),
    "the activation path contains no download call — switching is instant and offline",
  );
  assert.ok(
    modelDownloader.includes("func download(_ entry: ModelDownloadEntry)"),
    "the downloader still exists — for downloads, not for switching",
  );
});

test("persistence: downloaded brains stay on device across restarts", () => {
  assert.ok(
    swiftManifest.includes(".applicationSupportDirectory"),
    "brains live in Application Support — not Caches, which iOS may purge",
  );
  assert.ok(
    modelDownloader.includes("refresh()\n        reconcileAfterLaunch()"),
    "launch settles on-disk brains back to ready before anything offers a download",
  );
  const refreshRegion = modelDownloader.slice(
    modelDownloader.indexOf("func refresh()"),
    modelDownloader.indexOf("/// Any brain ready"),
  );
  assert.ok(
    refreshRegion.includes("ModelStore.isPresent(entry)")
      || refreshRegion.includes("ModelStore.filePresent"),
    "refresh reads presence from the disk record — the same record the cards read",
  );
});

test("cards stay cards: every curated description is one short line", () => {
  const entries = [...swiftManifest.matchAll(
    /plainName: "([^"]*)",\s*plainDescription: "([^"]*)"/g,
  )].map((m) => ({ name: m[1], line: m[2] })).filter((e) => e.line.length > 0);
  assert.equal(entries.length, 13, "the 13 curated descriptions are found (v0.93.0)");
  const basics = ["Everyday vision", "Smarter vision",
    "Smarter uncensored vision", "Smartest (text only)"];
  for (const { name, line } of entries) {
    // Basics cards stay one short line; Advanced entries
    // may carry their warning (slower, warmer, not
    // recommended) in the same single line (v0.93.0).
    const cap = basics.includes(name) ? 115 : 180;
    assert.ok(
      line.length <= cap,
      `one line, not a paragraph (${line.length} chars): ${line.slice(0, 40)}…`,
    );
  }
  const renders = cardRegion.split("entry.plainDescription").length - 1;
  assert.equal(renders, 1, "the card renders the one line exactly once — no wall of text");
});

test("the manager: on-device list, storage total, the rest of the library, the search", () => {
  assert.ok(settingsView.includes('NavigationLink("Advanced — download other models")'));
  assert.ok(settingsView.includes("BrainManagerView()"));
  assert.ok(managerView.includes('Text("Downloaded brains")'), "the manager leads with Downloaded brains (v0.92.11)");
  assert.ok(
    managerView.includes("library.downloadedEntries"),
    "the on-device list is the library's presence-checked inventory",
  );
  assert.ok(managerView.includes("BrainRowView(entry: entry)"),
    "manager rows are the same card — Use / Verify / Delete included");
  assert.ok(
    managerView.includes("library.downloadedSizeText"),
    "the total storage brains use is shown",
  );
  assert.ok(
    modelDownloader.includes("var downloadedEntries: [ModelDownloadEntry]"),
    "the inventory is the library's own — one count every surface agrees on",
  );
  assert.ok(
    modelDownloader.includes("var downloadedBytes: Int64"),
    "the storage total derives from the same inventory",
  );
  assert.ok(brainViews.includes('Section("Downloaded, from Advanced")'),
    "the brain pull-down offers downloaded Advanced brains (v0.93.0)");
  assert.ok(
    managerView.includes("GUSModelManifest.advancedEntries"),
    "the older curated library has its home here under Advanced, not duplicated in Settings",
  );
  assert.ok(managerView.includes("BrainSearchSections()"),
    "the manager hosts the Hugging Face search");
  assert.ok(searchView.includes("struct BrainSearchSections"),
    "the search is one sections view, hosted by both doors");
  assert.ok(searchView.includes("BrainSearchSections()"),
    "the standalone Find a brain screen hosts the same sections");
});

test("the manager: the fit gate and the Vision badge survive the move", () => {
  assert.ok(
    cardRegion.includes("BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)"),
    "the card keeps the 40%-of-memory fit gate, judged on total bytes",
  );
  assert.ok(
    !cardRegion.includes("entry.id != GUSModelManifest.brain.id"),
    "no exemption since v0.90.8 — Everyday is a pair, gated like every brain; small phones start on the older Standard",
  );
  assert.ok(searchView.includes('Text("Vision")'),
    "searched repos still carry the Vision badge");
  assert.ok(searchView.includes("hasVisionFiles"),
    "the badge still derives from the repo's vision files");
});
