/**
 * v0.100.16: (1) Mac embedded Endeavor board columns no
 * longer squish to vertical letters — per-type minimum
 * widths, table-layout auto at max-content with
 * horizontal scroll, Excel drag handles on header edges
 * (double-click auto-fit), Compact/Readable/Wide
 * presets, reset; dragged widths persist in web-view
 * localStorage AND Settings storage via the bounded
 * gusBoardWidths handler. Host-gated script (Mac+iOS),
 * wrap/row-height/scrollbar/sticky kept, sign-in hosts
 * untouched. (2) iOS glasses popup: Show avatar toggle
 * inside the popup, glasses toggle always reopens the
 * menu, floating glasses button + Show pill outside the
 * popup, eye button never removed by a hidden avatar,
 * face overlay cannot eat the full-screen tap.
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const mac = () => read("hosts/mac-app/Sources/GusApp/BoardView.swift");
const ios = () => read("apps/ios/App/BoardView.swift");
const call = () => read("apps/ios/App/CallView.swift");

test("version 0.100.16 build 93 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.16"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.16"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.16;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 93;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.16"').length - 1, 2);
});

test("columns: min widths per type, max-content, sideways scroll", () => {
  for (const s of [mac(), ios()]) {
    for (const marker of [
      "table-layout:auto!important",
      "width:max-content!important",
      "min-width:100%!important",
      "gus-scroll-x",
      "overflow-x:auto!important",
      "function typeMin(name)",
      "base=72", "base=120", "base=140", "base=118",
      "base=300", "base=360", "base=280",
      "preset==='compact'?0.78",
      "preset==='wide'?1.45",
      "gus-board-table",
      "colgroup",
      // v0.100.13 behavior kept
      "gus-wrap-on", "gus-rows-compact", "-webkit-line-clamp:2",
      "gus-more", "gus-scrollbars", "gus-scroll-btns",
      "gus-sticky", "position:sticky",
      // host gate: sign-in pages untouched
      "location.hostname!==cfg.host",
    ]) assert.ok(s.includes(marker), marker);
    // wrap-off no longer caps cells at 340px (column width governs)
    assert.ok(!s.includes("max-width:340px"));
  }
});

test("Excel resize: drag handles, double-click auto-fit, persist, reset", () => {
  for (const s of [mac(), ios()]) {
    for (const marker of [
      "gus-resize-handle",
      "cursor:col-resize",
      "pointerdown", "pointermove", "pointerup",
      "dblclick",
      "function autoFit(table,index,key,name)",
      "gus-measuring",
      "localStorage",
      "gus.board.columnWidths.v1",
      "gusBoardWidths",
      "postMessage(text)",
      "function resetWidths()",
      "Reset column widths",
      "columnPreset", "columnReset", "savedWidths",
      "storeWidths(fromPosted",
      "savedWidthsJSON()",
      // bounded native acceptance
      "width >= 48 && width <= 900",
      "clean.count >= 64",
    ]) assert.ok(s.includes(marker), marker);
  }
  assert.ok(mac().includes('name: "gusBoardWidths"'));
  assert.ok(ios().includes('name: "gusBoardWidths"'));
  assert.ok(mac().includes("WKScriptMessageHandler"));
  assert.ok(ios().includes("WKScriptMessageHandler"));
});

test("presets + reset in Settings (Mac+iOS) and iOS board menu", () => {
  const ms = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  const is = read("apps/ios/App/SettingsView.swift");
  for (const s of [ms, is]) {
    assert.ok(s.includes('@AppStorage("gus.board.columnPreset")'));
    assert.ok(s.includes('@AppStorage("gus.board.columnReset")'));
    assert.ok(s.includes('Picker("Column widths"'));
    assert.ok(s.includes('Text("Compact").tag("compact")'));
    assert.ok(s.includes('Text("Readable").tag("readable")'));
    assert.ok(s.includes('Text("Wide").tag("wide")'));
    assert.ok(s.includes('Button("Reset column widths")'));
  }
  assert.ok(ios().includes('Picker("Column widths", selection: $columnPreset)'));
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes("drag a column header edge to resize it like Excel"));
  assert.ok(help.includes("Reset column widths"));
});

test("glasses popup carries Show avatar; toggle reopens menu", () => {
  const c = call();
  const expanded = c.slice(
    c.indexOf("private var avatarOnlyExpandedControls"),
    c.indexOf("private var headerSection"));
  assert.ok(expanded.includes('Toggle("Glasses / eyeballs"'));
  assert.ok(expanded.includes("showAvatarToggle"));
  assert.ok(c.includes('Toggle("Show avatar", isOn: Binding('));
  const toggle = c.slice(c.indexOf("private func toggleEyeReflection()"),
                         c.indexOf("private var eyeReflectionActive"));
  assert.ok(toggle.includes("openGlassesMenu()"));
  assert.ok(toggle.includes("avatarHidden = false"));
  const open = c.slice(c.indexOf("private func openGlassesMenu()"),
                       c.indexOf("private var eyeReflectionActive"));
  assert.ok(open.includes("avatarOnlyControls = true"));
  assert.ok(open.includes("avatarOnlyControlsExpanded = true"));
  assert.ok(open.includes("controlBarExpanded = true"));
});

test("no stranded state: outside door, eye button, tap ownership", () => {
  const c = call();
  const stage = c.slice(c.indexOf("private var avatarOnlyStage"),
                        c.indexOf("private var avatarOnlyGlassesButton"));
  assert.ok(stage.includes("avatarOnlyGlassesButton"));
  assert.ok(stage.includes("if stageHidden"));
  assert.ok(stage.includes("showAvatarPill"));
  assert.ok(c.includes('Image(systemName: "eyeglasses")'));
  // eye button no longer gated on a shown avatar
  const row = c.slice(c.indexOf("private var watchControlsRow"),
                      c.indexOf("private var watchQualityRow"));
  assert.ok(row.includes('title: "Eye reflection"'));
  assert.ok(!row.includes("if !stageHidden"));
  // face clear layer cannot eat the full-screen menu tap (both faces)
  assert.equal(c.split(".allowsHitTesting(!avatarOnly)").length - 1, 2);
  // AnyView seams kept (type-checker budget)
  assert.ok(c.includes("private var avatarOnlyStage: AnyView"));
  assert.ok(c.includes("private var headerSection: AnyView"));
});
