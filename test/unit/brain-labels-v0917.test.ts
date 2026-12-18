/**
 * v0.91.7: honest brain labels + the four-card lineup.
 *
 * Field screenshots showed "Everyday", "Standard (older)",
 * and "Most open Smarter" in the persona brain picker, and
 * "Advanced / techies — all models" in Settings. The fix:
 * Everyday vision / Smarter vision / Most open — uncensored
 * (text only, requires download) / Smartest (text only),
 * with the vision trade-off said out loud. There is no
 * uncensored vision brain catalogued, so the open card is
 * never labelled as vision. Standard leaves the main
 * surfaces for Advanced — download other models.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));
const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const personaPicker = read("apps/ios/App/PersonaPickerView.swift");
const managerView = read("apps/ios/App/BrainManagerView.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const help = read("packages/panel/src/help.ts");
const localModels = read("packages/control-plane/src/local-models.ts");

test("labels: the four Basics names, honest about vision", () => {
  const names = manifest.downloads.map((d: { plainName: string }) => d.plainName);
  assert.ok(names.includes("Everyday vision"));
  assert.ok(names.includes("Smarter uncensored vision"));
  assert.ok(names.includes("Most open (text only)"), "old text brain kept under Advanced");
  assert.ok(names.includes("Smartest (text only)"));
  assert.ok(swiftManifest.includes('plainName: "Smarter vision"'),
    "the bigger vision brain is Smarter vision (a real download since v0.92.11)");
  // v0.92.10: the uncensored vision brain IS catalogued —
  // its card may say vision because it carries a projector;
  // text-only uncensored entries still say text only.
  for (const d of manifest.downloads) {
    if (/uncensored|abliterated/i.test(d.plainDescription) && !d.projector) {
      assert.ok(!/vision/i.test(d.plainName) || /text only/i.test(d.plainName),
        `${d.plainName} does not pretend to see`);
    }
  }
  assert.ok(help.includes("Smarter uncensored vision is the abliterated Qwen3-VL 4B"),
    "the help names the uncensored vision brain");
});

test("labels: Smartest carries the vision trade-off disclaimer", () => {
  // v0.93.0: the iPhone Smartest is Qwen3 4B Q5_K_M and
  // says where its memory goes; the Mac card keeps its
  // larger Llama brain and says so (Mac lineup unchanged).
  assert.ok(swiftManifest.includes(
    "All its memory goes to thinking — text only, cannot see photos. Requires download."));
  assert.ok(macSettings.includes(
    "The larger brain on this Mac — thinks harder, slower. Text only, cannot see photos. Requires download."));
  assert.ok(help.includes("all its memory goes to thinking"));
});

test("labels: no older/techies naming on main surfaces", () => {
  for (const [name, src] of [
    ["Settings", settingsView], ["PersonaPicker", personaPicker],
    ["BrainManager", managerView], ["MacSettings", macSettings],
    ["help", help], ["manifest", swiftManifest],
  ] as const) {
    assert.ok(!src.includes("Standard (older)"), `${name}: no Standard (older)`);
    assert.ok(!src.includes("Smarter (older)"), `${name}: no Smarter (older)`);
    assert.ok(!src.includes("/ techies"), `${name}: no / techies`);
    assert.ok(!src.includes("Advanced / techies"), `${name}: Advanced renamed`);
  }
  assert.ok(settingsView.includes('NavigationLink("Advanced — download other models")'));
  assert.ok(managerView.includes('.navigationTitle("Advanced — download other models")'));
  assert.ok(macSettings.includes('Text("Advanced — download other models")'));
});

test("lineup: four Basics cards in order on iPhone and Mac", () => {
  const order = [
    settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainVision)"),
    settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainSmarterVision)"),
    settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainUncensoredVision)"),
    settingsView.indexOf("BrainRowView(entry: GUSModelManifest.brainSmarter)"),
  ];
  assert.ok(order.every((i) => i >= 0), "all four cards stand in Settings");
  assert.deepEqual([...order].sort((a, b) => a - b), order,
    "Everyday vision, Smarter vision, Smarter uncensored vision, Smartest");
  for (const name of [
    '"Everyday vision"', '"Smarter vision (requires download)"',
    '"Smarter uncensored vision"',
    '"Smartest (text only)"',
  ]) {
    assert.ok(macSettings.includes(name), `Mac card ${name}`);
  }
  assert.ok(localModels.includes('"Smartest (text only)"'),
    "the core catalog carries the fourth card too");
});

test("persona picker: the four lineup brains, not just downloaded ones", () => {
  const card = personaPicker.slice(
    personaPicker.indexOf("private func brainCard"),
    personaPicker.indexOf("private func pickBrain"));
  assert.ok(card.includes("GUSModelManifest.brainVision"), "Everyday vision row");
  assert.ok(card.includes("brainSmarterVision"),
    "Smarter vision row, pickable since v0.92.11");
  assert.ok(card.includes("brainUncensoredVision"), "Smarter uncensored vision row (v0.93.0: the 4B brain is Basics again)");
  assert.ok(card.includes('Section("Downloaded, from Advanced")'),
    "downloaded Advanced brains are selectable in the persona menu (v0.93.0)");
  assert.ok(card.includes("brainSmarter"), "Smartest row");
  assert.ok(!card.includes("library.downloadedEntries"),
    "the picker no longer lists only downloaded brains");
  assert.ok(personaPicker.includes('"Requires download · \\(entry.sizeText)"'),
    "each row states downloaded or requires-download");
  assert.ok(personaPicker.includes("downloadOffer = entry"),
    "picking a not-downloaded lineup brain raises the download offer");
});
