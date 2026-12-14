/**
 * v0.91.6: Auto hang-up — Off / 3 minutes (default) /
 * 10 minutes of silence, on every call surface. Core
 * behavior is pinned in voice-session.test.ts; this file
 * pins the surfaces that carry the pick (iOS on-device
 * clock + Settings, Mac Settings + search keywords, the
 * wire, and the help registry) so no surface can quietly
 * drop it. Swift is text-pinned here — the local suite
 * does not compile Swift.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const config = read("packages/channels/voice/src/config.ts");
const session = read("packages/channels/voice/src/session.ts");
const panelTypes = read("packages/panel/src/types.ts");
const panelServer = read("packages/panel/src/server.ts");
const main = read("packages/control-plane/src/main.ts");
const help = read("packages/panel/src/help.ts");
const callSession = read("apps/ios/Shared/CallSession.swift");
const gusClient = read("apps/ios/Shared/GUSClient.swift");
const iosSettings = read("apps/ios/App/SettingsView.swift");
const macSettingsWindow = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const macSettingsSections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const macPanelClient = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");
const macDesktop = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");

test("core: one choice type, one number mapping, Off lifts both clocks", () => {
  assert.match(config, /export type AutoHangUp = "off" \| "3min" \| "10min";/);
  assert.match(config, /autoHangUp: "3min",/, "the shipped default is 3 minutes");
  assert.match(session, /autoHangUpIdleMs\(config\.autoHangUp\)/);
  assert.match(
    session,
    /config\.autoHangUp === "off" \? null : DEFAULT_MAX_SESSION_MS/,
    "Off lifts the sixty-minute cap too — no cap rides behind the operator's back",
  );
  assert.match(session, /if \(session\.dogCompanion\) return;/,
    "Dog Companion is exempt from both clocks in tick");
});

test("wire: the pick and the dog flag cross every hop, preserve-on-omit", () => {
  assert.match(panelTypes, /autoHangUp\?: string;/);
  assert.match(panelServer, /autoHangUp: typeof body\.autoHangUp === "string"/);
  assert.match(panelServer, /body\.dogCompanion === true \? true : undefined/);
  assert.match(main, /loadVoiceConfig\(stateDir\)\.autoHangUp/,
    "a save that doesn't mention the pick keeps the value on file");
  assert.match(main, /voiceSessions\.start\(personaContext, \{ incognito, dogCompanion \}\)/);
});

test("iOS: same three picks, persisted, on-device clock, dog never starts it", () => {
  assert.match(callSession, /enum AutoHangUp: String, CaseIterable, Identifiable \{/);
  assert.match(callSession, /case threeMinutes = "3min"/);
  assert.match(callSession, /case tenMinutes = "10min"/);
  assert.match(callSession, /"gus\.call\.autoHangUp"/, "persisted in UserDefaults");
  assert.match(callSession, /AutoHangUp\(rawValue: raw\) \?\? \.threeMinutes/,
    "an absent or unknown pick is the shipped 3-minute rule");
  assert.match(callSession, /autoHangUp = AutoHangUp\.preferred/,
    "read once per call, in startCall");
  assert.match(
    callSession,
    /guard !dogSessionActive, let idleSeconds = autoHangUp\.idleSeconds else \{ return \}/,
    "Off and Dog Companion never start the silence clock",
  );
  assert.match(callSession, /startAutoHangUpClock\(\)/);
  assert.match(callSession, /dogCompanion: dogSessionActive/,
    "a Core-mode dog session tells the core, so its clocks exempt it too");
  assert.match(gusClient, /body\["dogCompanion"\] = true/);
  assert.match(iosSettings, /Picker\("Auto hang-up", selection: \$autoHangUp\)/);
  assert.match(iosSettings, /AutoHangUp\.preferred = newValue/);
  assert.match(iosSettings, /Dog Companion sessions never auto-end/);
});

test("Mac: picker saves on select, search finds it by the plain words", () => {
  assert.match(macPanelClient, /var autoHangUp: String\?/);
  assert.match(macSettingsWindow, /@Published var voiceAutoHangUp = "3min"/);
  assert.match(macSettingsWindow, /self\.voiceAutoHangUp = v\.autoHangUp \?\? "3min"/);
  assert.match(macSettingsWindow, /"autoHangUp": voiceAutoHangUp,/);
  assert.match(macSettingsWindow, /func saveVoiceOnAutoHangUpChange\(\)/);
  assert.match(macSettingsSections, /Picker\("Auto hang-up", selection: \$model\.voiceAutoHangUp\)/);
  assert.match(macSettingsSections, /Text\("Off — keep the call open"\)\.tag\("off"\)/);
  assert.match(macSettingsSections, /Text\("After 10 minutes of silence"\)\.tag\("10min"\)/);
  assert.match(macSettingsSections, /Dog Companion sessions never auto-end/);
  // Settings search keywords (v0.90.6 index): the plain
  // words people type for this pick land on Voice.
  const voiceKeywords = macSettingsWindow.match(/case \.voice: return "voice call ([^"]+)"/)?.[1] ?? "";
  for (const word of ["auto hang up", "silence", "battery"]) {
    assert.ok(voiceKeywords.includes(word),
      `Voice search keywords carry "${word}"`);
  }
  assert.match(macDesktop, /"autoHangUp": current\.autoHangUp \?\? "3min",/,
    "the Identity voice save re-posts the pick instead of resetting it");
  assert.match(macDesktop, /dogCompanion: activePersona\?\.id == DogCompanion\.personaID/,
    "a Mac Dog Companion call tells the core at start");
});

test("help: the voice-call entry states the pick, Off, and the dog exemption", () => {
  assert.match(help, /Auto hang-up pick in Settings → Voice/);
  assert.match(help, /after 10 minutes, or Off/);
  assert.match(help, /Off lifts both endings/);
  assert.match(help, /Dog Companion sessions are exempt under every pick/);
});
