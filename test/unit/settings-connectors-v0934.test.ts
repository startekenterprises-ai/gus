/**
 * v0.93.8 (Glenn 2026-12-18): Settings in Muse's shape —
 * curved popup corners + generous margins, Browser /
 * Connectors / Computer use / File system access /
 * Wallet / Secure credentials store / Data controls
 * ordering on both platforms, Connectors room with
 * search + Available/Connected + sections, AI Agents
 * Orchestration with Shield-by-default switches and
 * saved workflows (runner honestly coming), and the
 * Mac DEFCON + Protection merged into one button.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const macRoot = read("hosts/mac-app/Sources/GusApp/RootView.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const macConnectors = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
const ios = read("apps/ios/App/SettingsView.swift");

test("Mac popup: curved corners and generous margins", () => {
  assert.match(macRoot, /RoundedRectangle\(cornerRadius: 28, style: \.continuous\)/);
  assert.match(macSettings, /\.padding\(\.horizontal, 28\)/);
  assert.match(macSettings, /\.frame\(width: 248\)/);
});

test("Mac: Muse-shaped sections exist and are shelved", () => {
  for (const title of ["Browser", "Computer use", "File system access",
                       "Wallet", "Secure credentials store", "Connectors",
                       "AI Agents Orchestration", "Data controls"]) {
    assert.ok(macSettings.includes(`return "${title}"`), title);
  }
  for (const view of ["SettingsBrowserView", "SettingsComputerUseView",
                      "SettingsFileSystemView", "SettingsWalletView",
                      "SettingsSecureStoreView", "SettingsConnectorsView",
                      "SettingsOrchestrationView"]) {
    assert.ok(macConnectors.includes(`struct ${view}`), view);
    assert.ok(macSettings.includes(view), `${view} wired in pane switch`);
  }
});

test("Connectors: search, Available/Connected, sections, honest states", () => {
  assert.match(macConnectors, /Search connectors/);
  assert.match(ios, /Search in \\\(title\)…/);
  for (const src of [macConnectors, ios]) {
    assert.match(src, /"Available"/);
    assert.match(src, /"Connected"/);
    for (const section of ["Featured", "Productivity", "Messaging", "AI agents"]) {
      assert.ok(src.includes(section), section);
    }
    assert.match(src, /Agent-Shield protected by default/);
  }
  assert.match(macConnectors, /telegramConfigured/);
  assert.match(macConnectors, /Coming/);
});

test("Orchestration: roster, Shield on by default persisted, workflows saved not run", () => {
  for (const src of [macConnectors, ios]) {
    for (const name of ["Muse", "Dots", "Grokbot", "Hermes", "OpenClaw", "Cowork"]) {
      assert.ok(src.includes(name), name);
    }
    assert.match(src, /gus\.orchestration\.shield\./);
    assert.match(src, /gus\.orchestration\.workflows/);
    assert.match(src, /runner.*coming|coming.*runner/i);
    assert.match(src, /Save workflow/);
  }
});

test("Mac top bar: DEFCON + Protection are one button", () => {
  assert.match(macRoot, /DEFCON \\\(level\.level\) · \\\(level\.label\)/);
  assert.doesNotMatch(macRoot, /ProtectionStatusBadge\(status: status\)\n            \}\n            Button/);
  assert.match(macRoot, /accessibilityLabel\("Protection status, opens Protection settings"\)/);
});

test("iOS: Muse-ordered rooms, rounded grouped cards, X stays", () => {
  for (const room of ["Connectors", "AI Agents Orchestration", "Browser",
                      "Computer use", "File system access", "Wallet",
                      "Secure credentials store", "Data controls",
                      "Communications", "Personas", "Voice & Avatar",
                      "Brains", "Protection", "Watch", "General"]) {
    assert.ok(ios.includes(`title: "${room}"`), room);
  }
  assert.match(ios, /\.listStyle\(\.insetGrouped\)/);
  assert.doesNotMatch(ios, /Button\("Save"\)/);
});

test("honest wallet/secure-store/browser copy, no fake surfaces", () => {
  assert.match(macConnectors, /GUS holds no card and no balance/);
  assert.match(macConnectors, /never shown back/);
  assert.match(macConnectors, /no separate built-in browser/);
  assert.match(ios, /GUS holds no card and no balance/);
});

test("version 0.100.14 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.14"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.14"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.14;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.14"').length - 1, 2);
});
