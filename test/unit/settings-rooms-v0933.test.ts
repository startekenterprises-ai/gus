/**
 * v0.93.4 (Settings redesign, Glenn 2026-12-17):
 * Settings is a popup on both platforms with an X to
 * close (no Save button), 100% collapsed rooms,
 * search on the main list and inside each room.
 * Pins: iOS rooms + X + no Save, every prior section
 * still reachable, Brains Available/Downloaded
 * toggle + storage bar, Mac popup sheet + X +
 * per-pane search.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const ios = read("apps/ios/App/SettingsView.swift");
const brains = read("apps/ios/App/BrainManagerView.swift");
const macRoot = read("hosts/mac-app/Sources/GusApp/RootView.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");

test("iOS: collapsed rooms, X closes, no Save button", () => {
  for (const room of ["Communications", "Personas", "Voice & Avatar",
                      "Brains", "Protection", "Watch", "General"]) {
    assert.match(ios, new RegExp(`title: "${room.replace("&", "&")}"`));
  }
  assert.match(ios, /xmark\.circle\.fill/);
  assert.match(ios, /Close settings/);
  assert.doesNotMatch(ios, /Button\("Save"\)/);
  assert.doesNotMatch(ios, /Button\("Save connection"\)/);
  assert.match(ios, /struct SettingsRoom/);
  assert.match(ios, /Search in \\\(title\)/);
  assert.match(ios, /Search settings — brain, voice, watch/);
});

test("iOS: every prior setting still reachable in a room", () => {
  for (const needle of [
    "Core address", "Panel token", "Call brain", "Gmail demo pitch",
    "Start in a voice call", "Input mode", "Auto hang-up",
    "personaStarters", "Restore default personas", "Call tones",
    "Voice source", "All voices", "Stock avatar",
    "Use my own avatar", "Hide avatar in calls",
    "Hide transcript in calls", "Basics", "Advanced — download other models",
    "On-device vision", "Vision quality", "Agent Shield",
    "Delete chat history", "Sign out", "Restore all settings",
    "WatchFaceSection()", "AboutSection()",
  ]) {
    assert.ok(ios.includes(needle), `missing setting: ${needle}`);
  }
});

test("Brains room: Available/Downloaded toggle + storage bar", () => {
  assert.match(brains, /case available = "Available"/);
  assert.match(brains, /case downloaded = "Downloaded"/);
  assert.match(brains, /ProgressView\(value: usedFraction\)/);
  assert.match(brains, /Space is tight/);
});

test("Mac: Settings is a popup sheet with X and per-pane search", () => {
  assert.match(macRoot, /settingsPresentedBinding/);
  assert.match(macRoot, /onClose: \{ model\.section = \.chat \}/);
  assert.match(macSettings, /var onClose/);
  assert.match(macSettings, /Close settings/);
  assert.match(macSettings, /paneQuery/);
  assert.match(macSettings, /Search in/);
});
