/**
 * v0.100.21 Board as a destination (Glenn field feedback):
 * iOS Full board / Intake were Done-sheet popups that
 * vanished; now they PUSH full-screen inside the Board
 * tab and stay until explicit Back. Watch shows board
 * basics (blockers/waiting counts + top titles) on its
 * status page via the phone snapshot — no token, no web
 * portal on the wrist, avatar-first page untouched.
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const board = () => read("apps/ios/App/BoardView.swift");

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.60"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.60"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.60;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 137;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.60"').length - 1, 2);
});

test("iOS board: push destinations, no vanishing sheet", () => {
  const s = board();
  assert.ok(s.includes("NavigationStack(path: $path)"));
  assert.ok(s.includes("navigationDestination(for: BoardDestination.self)"));
  assert.ok(s.includes("NavigationLink(value: BoardDestination.portal)"));
  assert.ok(s.includes("NavigationLink(value: BoardDestination.intake)"));
  assert.ok(!s.includes(".sheet(isPresented: $showPortal)"));
  assert.ok(!s.includes(".sheet(isPresented: $showIntake)"));
  assert.ok(!s.includes("BoardWebSheet"));
  assert.ok(!s.includes('Button("Done")'));
});

test("iOS board page: full-screen, reload, browser secondary, persistent session", () => {
  const s = board();
  assert.ok(s.includes("struct BoardWebPage"));
  assert.ok(s.includes('.toolbar(.hidden, for: .tabBar)'));
  assert.ok(s.includes("reloadToken += 1"));
  assert.ok(s.includes("webView.reload()"));
  assert.ok(s.includes("Open full board in Safari"));
  assert.ok(s.includes("config.websiteDataStore = .default()"));
  // glance stays home; disconnect clears the stack
  assert.ok(s.includes('Section("Blockers & decisions")'));
  assert.ok(s.includes('Section("Waiting on you")'));
  assert.ok(!s.includes("Disconnect Endeavor board")); // removed v0.100.60
});

test("watch board basics ride the snapshot, tolerant decode", () => {
  const snap = read("apps/ios/WatchShared/WatchSnapshot.swift");
  assert.ok(snap.includes("struct WatchBoardItem"));
  assert.ok(snap.includes("endeavorBlockers"));
  assert.ok(snap.includes("endeavorWaitingTotal"));
  assert.ok(snap.includes("decodeIfPresent([WatchBoardItem].self, forKey: .endeavorBlockers)"));
  assert.ok(snap.includes("static let boardLimit = 5"));
});

test("phone fetches with its token; watch holds none", () => {
  const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");
  assert.ok(builder.includes("BoardClient().activeRows()"));
  assert.ok(builder.includes('"notConnected"'));
  assert.ok(builder.includes('"gus.board.enabled"'));
  const root = read("apps/ios/Watch/WatchRootView.swift");
  assert.ok(root.includes("endeavorSection"));
  assert.ok(root.includes("blockers ·"));
  assert.ok(!root.includes("WKWebView"));
  assert.ok(!root.includes("BoardSettings.token"));
  // avatar-first page order untouched: communicator tag 0,
  // status page (board basics) tag 3
  const app = read("apps/ios/Watch/GUSWatchApp.swift");
  assert.ok(app.includes(".tag(0)"));
  assert.ok(app.indexOf("WatchCommunicatorView") < app.indexOf("WatchRootView"));
});

test("help documents board destination + watch basics", () => {
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes('id: "endeavor-board"'));
  assert.ok(help.includes("no popup that vanishes"));
  assert.ok(help.includes("no token and no web portal on the Watch"));
});
