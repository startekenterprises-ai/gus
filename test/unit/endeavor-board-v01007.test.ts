/**
 * v0.100.7 (Glenn field, 2026-12-24): Endeavor board UX.
 * Pins: consistent name Mac/iOS/Watch; Mac Settings→General
 * always carries the show toggle (off never strands — the
 * toggle used to live only inside the board pane); side-panel
 * placement + rail navigation; stats banner full/mini/hidden
 * persisted; embedded full web board back/reload/browser;
 * iOS Gmail row reads real core status via device-safe
 * /api/status connectors (labels only); Connectors inner
 * search field gone (room search is the one search, no
 * header overlap); Moves toggle also in iOS Settings.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");

test("version 0.100.21 build 87 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.30"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.30"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.30;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 107;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.30"').length - 1, 2);
});

test("Endeavor board name on Mac, iOS, Watch", () => {
  assert.ok(read("hosts/mac-app/Sources/GusApp/RootView.swift").includes('label: "Endeavor board"'));
  assert.ok(read("apps/ios/App/RootView.swift").includes('Label("Endeavor board"'));
  assert.ok(read("apps/ios/App/BoardView.swift").includes('.navigationTitle("Endeavor board")'));
  assert.ok(read("apps/ios/Watch/WatchRootView.swift").includes("Endeavor board —"));
});

test("Mac board toggle always findable in Settings General", () => {
  const sections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  assert.ok(sections.includes('Toggle("Show Endeavor board", isOn: $boardEnabled)'));
  assert.ok(sections.includes("turning the board off never strands you"));
  assert.ok(sections.includes('Picker("Endeavor board placement"'));
  const window_ = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
  assert.ok(window_.includes("endeavor board portal intake show hide"));
});

test("side panel placement + stats banner persisted", () => {
  const root = read("hosts/mac-app/Sources/GusApp/RootView.swift");
  assert.ok(root.includes("gus.board.placement"));
  assert.ok(root.includes("compact: true"));
  for (const f of ["hosts/mac-app/Sources/GusApp/BoardView.swift", "apps/ios/App/BoardView.swift"]) {
    const src = read(f);
    assert.ok(src.includes("gus.board.statsBanner"), f);
    assert.ok(src.includes("P1 OPEN") && src.includes("WAITING / BLOCKED"), f);
    assert.ok(src.includes("OVERDUE") && src.includes("REVENUE POTENTIAL"), f);
    assert.ok(src.includes("REVENUE ACTUAL"), f);
    assert.ok(src.includes('"Minimize"') && src.includes('"Hide"'), f);
    assert.ok(src.includes("allRows()"), f);
  }
  const mac = read("hosts/mac-app/Sources/GusApp/BoardView.swift");
  assert.ok(mac.includes("Pop to side panel"));
  assert.ok(mac.includes("reloadToken"));
  assert.ok(mac.includes("Open in browser"));
  assert.ok(mac.includes("websiteDataStore = .default()"));
});

test("iOS Gmail row reads real core status, no inner search overlap", () => {
  const settings = read("apps/ios/App/SettingsView.swift");
  assert.ok(settings.includes("GUSClient.shared.status()"));
  assert.ok(settings.includes("connected: gmailConnected"));
  assert.ok(!settings.includes('TextField("Search connectors"'));
  assert.ok(settings.includes("roomQuery: query"));
  assert.ok(settings.includes('Toggle("Show the Moves button on calls"'));
  const client = read("apps/ios/Shared/GUSClient.swift");
  assert.ok(client.includes("struct Connectors: Decodable"));
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("connectors: (() => {"));
  assert.ok(main.includes("vault.has(a.vaultName)"));
  // labels only: status connectors block carries no secret names
  const block = main.slice(main.indexOf("connectors: (() => {"));
  assert.ok(!block.slice(0, 700).includes("refreshToken"));
});
