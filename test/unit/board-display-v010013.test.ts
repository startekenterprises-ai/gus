/**
 * v0.100.21 Excel-like board display (Glenn: row 1 notes
 * made the row overly tall; horizontal slider hides too
 * fast). Host-gated user script in the embedded Portal
 * (Mac+iOS): wrap on/off, row height Compact/Normal/
 * Expanded with per-cell more/less, always-visible
 * scrollbar + scroll buttons, sticky first column.
 * Settings toggles persisted; sign-in hosts untouched.
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const mac = () => read("hosts/mac-app/Sources/GusApp/BoardView.swift");
const ios = () => read("apps/ios/App/BoardView.swift");

test("version 0.100.21 build 90 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.34"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.34"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.34;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 111;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.34"').length - 1, 2);
});

test("host-gated display script on Mac and iOS, login untouched", () => {
  for (const s of [mac(), ios()]) {
    assert.ok(s.includes("WKUserScript("));
    assert.ok(s.includes("injectionTime: .atDocumentEnd"));
    assert.ok(s.includes("location.hostname!==cfg.host"));
    assert.ok(s.includes("__gusBoardDisplay"));
    assert.ok(s.includes("evaluateJavaScript"));
  }
  assert.ok(mac().includes("MacBoardDisplay.script("));
  assert.ok(ios().includes("BoardDisplay.script("));
});

test("wrap, row height clamp with more/less, scrollbar, sticky", () => {
  for (const s of [mac(), ios()]) {
    for (const marker of ["gus-wrap-on", "gus-wrap-off",
      "gus-rows-compact", "gus-rows-normal", "gus-rows-expanded",
      "-webkit-line-clamp:2", "-webkit-line-clamp:4",
      "gus-more", "gus-scrollbars", "::-webkit-scrollbar",
      "gus-scroll-btns", "Scroll board left", "Scroll board right",
      "gus-sticky", "position:sticky"])
      assert.ok(s.includes(marker), marker);
    // cells with controls are never wrapped/clamped
    assert.ok(s.includes("button,input,select,textarea"));
  }
});

test("settings toggles persisted Mac and iOS; glance clamps too", () => {
  const ms = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  const is = read("apps/ios/App/SettingsView.swift");
  for (const s of [ms, is])
    for (const key of ["gus.board.wrapNotes", "gus.board.rowHeight",
      "gus.board.alwaysScrollbar", "gus.board.stickyFirstColumn"])
      assert.ok(s.includes(`@AppStorage("${key}")`), key);
  assert.ok(ms.includes('Toggle("Wrap notes"'));
  assert.ok(ms.includes('Picker("Row height"'));
  assert.ok(is.includes('Toggle("Wrap notes"'));
  assert.ok(is.includes('Picker("Row height"'));
  assert.ok(mac().includes('rowHeight == "compact" ? 2'));
  assert.ok(ios().includes('rowHeight == "compact" ? 2'));
});

test("help documents board display options", () => {
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes("Wrap notes on/off"));
  assert.ok(help.includes("always-visible horizontal scrollbar"));
  assert.ok(help.includes("sticky first column"));
});
