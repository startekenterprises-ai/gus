/**
 * v0.91.0: Mac Settings regrouped under plain shelves.
 *
 * Search (v0.90.6) helps, but sections had grown one at a
 * time and felt scattered — Twilio and Telegram in separate
 * places, spend caps nowhere near the other guardrails.
 * Now: Protection / Brain & Models / Communications (phone,
 * Telegram, Delegates) / Voice / Devices & Data / General.
 * No section dropped or renamed; search matches group names
 * and results show their shelf. iPhone section headers that
 * name the same shelves were aligned (Brain & Models,
 * Protection).
 *
 * Swift is text-pinned (local suite does not compile Swift;
 * the app build/archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const settingsWindow = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const iosSettings = read("apps/ios/App/SettingsView.swift");

const EXPECTED_SECTIONS = [
  "general", "browser", "computerUse", "fileSystem", "utilities", "wallet",
  "secureStore", "connectors", "orchestration", "protection",
  "shield", "governor", "caps", "provider", "train", "phone", "telegram",
  "delegates", "voice", "devices", "watchFace", "macBridge",
  "dataControls", "advanced", "selfTest", "help",
];

function sectionCases(): string[] {
  const m = settingsWindow.match(/enum SettingsSection[^{]*\{[^}]*?case ([^\n]+)/);
  assert.ok(m, "SettingsSection enum with its case list");
  return m[1].split(",").map((c) => c.trim()).filter(Boolean);
}

function groupShelves(): Map<string, string[]> {
  const shelves = new Map<string, string[]>();
  const re = /case \.(\w+Group|brainAndModels|communications|devicesAndData): return \[([^\]]+)\]/g;
  for (const m of settingsWindow.matchAll(re)) {
    shelves.set(m[1], m[2].split(",").map((c) => c.trim().replace(/^\./, "")).filter(Boolean));
  }
  return shelves;
}

test("settings groups: every pre-existing section present exactly once, shelved exactly once", () => {
  assert.deepEqual(sectionCases(), EXPECTED_SECTIONS);
  const shelved = [...groupShelves().values()].flat();
  assert.equal(shelved.length, EXPECTED_SECTIONS.length, "no section dropped or double-shelved");
  assert.deepEqual([...shelved].sort(), [...EXPECTED_SECTIONS].sort());
});

test("settings groups: Twilio, Telegram, Delegates share Communications; guardrails share Protection", () => {
  const shelves = groupShelves();
  assert.deepEqual(shelves.get("communications"), ["connectors", "orchestration", "phone", "telegram", "delegates"]);
  assert.deepEqual(shelves.get("protectionGroup"), ["protection", "shield", "governor", "caps"]);
  assert.deepEqual(shelves.get("brainAndModels"), ["provider", "train"]); // train added v0.99.0
  assert.deepEqual(shelves.get("voiceGroup"), ["voice"]);
  assert.deepEqual(shelves.get("devicesAndData"), ["devices", "watchFace", "macBridge", "dataControls"]);
  assert.deepEqual(shelves.get("generalGroup"), ["general", "browser", "computerUse", "fileSystem", "utilities", "wallet", "secureStore", "advanced", "selfTest", "help"]);
  for (const title of ["Protection", "Brain & Models", "Communications", "Voice", "Devices & Data", "General"]) {
    assert.ok(settingsWindow.includes(`return "${title}"`), `shelf header "${title}"`);
  }
});

test("settings groups: sidebar shows shelf headers; search matches group and shows it", () => {
  assert.match(settingsWindow, /ForEach\(SettingsGroup\.allCases\)/);
  assert.match(settingsWindow, /Section\(header: Text\(group\.title\)\)/);
  // Search haystack carries the group name, so "communications"
  // finds the phone line and Telegram alike.
  assert.match(settingsWindow, /section\.group\.title \+ " " \+ section\.title/);
  // A search result row shows its shelf as context.
  assert.match(settingsWindow, /if !searchQuery\.isEmpty \{[\s\S]*?Text\(group\.title\)/);
  // Communications keywords on the channel sections.
  for (const c of ["phone", "telegram", "delegates"]) {
    const lines = settingsWindow.match(new RegExp(`case \\.${c}: return "[^"]*"`, "g")) ?? [];
    assert.ok(lines.join(" ").includes("communications"), `${c} answers to communications`);
  }
});

test("settings groups: iPhone headers aligned where they name the same shelves", () => {
  assert.ok(iosSettings.includes('shelfHeader("Brain & Models"'));
  assert.ok(iosSettings.includes('shelfHeader("Protection"'));
  assert.ok(!iosSettings.includes('Text("Brains")'));
  assert.ok(!iosSettings.includes('Text("Shield & Privacy")'));
});

test("help registry: grouping and Communications path documented", () => {
  const search = HELP_ENTRIES.find((e) => e.id === "settings-search");
  assert.ok(search, "settings-search help entry");
  assert.match(search.body, /Communications \(the phone line, Telegram, and Delegates together\)/);
  const phone = HELP_ENTRIES.find((e) => e.id === "phone-bridge");
  assert.ok(phone, "phone-bridge help entry");
  assert.match(phone.body, /Communications/);
  assert.match(phone.body, /Phone line \(Twilio\)/);
});
