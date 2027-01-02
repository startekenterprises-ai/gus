/**
 * v0.100.21 iPhone board is a mobile view (Glenn field
 * direction): vertical highlight cards tap-to-filter, row
 * tap opens detail, Claim/Release only inside detail with
 * confirmation naming the row, prominent Safari full board,
 * embedded page mobile UA default + persisted Desktop
 * toggle. Mac unchanged full board.
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const board = () => read("apps/ios/App/BoardView.swift");

test("version 0.100.21 build 90 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.56"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.56"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.56;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 133;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.56"').length - 1, 2);
});

test("vertical highlight cards tap to filter, tap again clears", () => {
  const s = board();
  assert.ok(s.includes("enum BoardFilter"));
  for (const c of [".p1", ".waiting", ".overdue", ".done",
                   ".revenuePotential", ".revenueActual"])
    assert.ok(s.includes(c), c);
  assert.ok(s.includes("filter = filter == card.0 ? nil : card.0"));
  assert.ok(s.includes("private var filteredRows"));
  assert.ok(!s.includes("ScrollView(.horizontal"));
});

test("row tap opens detail; no inline Claim/Release in list", () => {
  const s = board();
  assert.ok(s.includes(".sheet(item: $selectedRow)"));
  assert.ok(s.includes("struct BoardRowDetail"));
  assert.ok(!s.includes('Button("Claim")'));
  assert.ok(!s.includes('Button("Release")'));
  // detail shows full fields before any action
  for (const f of ['detailRow("Next todo"', 'detailRow("Owners"',
                   'detailRow("Due"', 'detailRow("Todo owner / waiting on"'])
    assert.ok(s.includes(f), f);
});

test("Claim/Release only in detail, confirmation names the row", () => {
  const s = board();
  const detail = s.slice(s.indexOf("struct BoardRowDetail"));
  assert.ok(detail.includes('Button("Claim this row")'));
  assert.ok(detail.includes('Button("Release this row")'));
  assert.ok(detail.includes(".confirmationDialog("));
  assert.ok(detail.includes('Text("\\(row.title) (#\\(row.id))")'));
});

test("prominent Safari full board; mobile UA default, desktop persisted", () => {
  const s = board();
  assert.ok(s.includes('Label("Open full board in Safari"'));
  assert.ok(s.includes(".buttonStyle(.borderedProminent)"));
  assert.ok(s.includes("mobileUserAgent"));
  assert.ok(s.includes("desktopUserAgent"));
  assert.ok(s.includes('@AppStorage("gus.board.desktopSite")'));
  assert.ok(s.includes('Toggle("Desktop site", isOn: $desktopSite)'));
  assert.ok(s.includes("preferredContentMode"));
});

test("help documents the mobile board", () => {
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes("vertical highlight cards tap to filter"));
  assert.ok(help.includes("Open full board in Safari"));
  assert.ok(help.includes("Desktop site toggle"));
});
