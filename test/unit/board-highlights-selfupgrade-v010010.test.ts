/**
 * v0.100.21 (Glenn screenshots 2026-12-24): Endeavor board
 * main pane defaults to the embedded FULL Portal board (the
 * glance is the side-panel summary, pop beside Chat, expand
 * back); top highlights strip below the chat header (stats
 * cards, always-at-top pin, pull-down to full board,
 * minimize/hide, persisted hidden/minimized/expanded/full);
 * rail buttons toggleable in Settings (Menu/Settings way
 * back never hides, Chat never stranded); self-upgrade seam
 * (remote tag check, off/ask/auto persisted with auto =
 * check+prepare only, one-click ff-only pull + test gate +
 * existing build scripts + verify + backup/swap/relaunch,
 * rollback, outcome log, never push/publish).
 * Pin tests do not typecheck Swift — the Mac archive is
 * that gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const board = () => read("hosts/mac-app/Sources/GusApp/BoardView.swift");
const root = () => read("hosts/mac-app/Sources/GusApp/RootView.swift");
const sections = () =>
  read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const upgrade = () => read("hosts/mac-app/Sources/GusApp/SelfUpgrade.swift");

test("version 0.100.21 build 87 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.50"'));
  assert.ok(
    read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.50"'),
  );
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.50;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 127;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.50"').length - 1, 2);
});

test("board main pane defaults to full Portal web view, glance is side panel", () => {
  const b = board();
  // Main surface persisted, default portal (full board).
  assert.ok(b.includes('@AppStorage("gus.board.mainSurface")'));
  assert.ok(b.includes('mainSurface = "portal"'));
  assert.ok(b.includes("private var mainWebSurface"));
  assert.ok(b.includes("BoardPortalWebView(urlString: mainURL"));
  // Glance only in compact (side) mode; pop/expand both ways.
  assert.ok(b.includes("Pop to side panel"));
  assert.ok(b.includes("Expand to main pane"));
  assert.ok(b.includes('placement = "side"'));
  assert.ok(b.includes('placement = "main"'));
  const compactBlock = b.slice(b.indexOf("if compact {"), b.indexOf("mainWebSurface"));
  assert.ok(compactBlock.includes("glanceList"));
  // Full-features affordances stay: reload, browser, intake.
  assert.ok(b.includes("Open in browser"));
  assert.ok(b.includes('"Intake portal"'));
  assert.ok(b.includes("websiteDataStore = .default()"));
  // Token gates glance/highlights, not the web board itself.
  assert.ok(b.includes("the web board above carries its own sign-in"));
});

test("highlights strip: cards, pin, pull-down, persisted states", () => {
  const b = board();
  assert.ok(b.includes("struct BoardHighlightsStrip"));
  assert.ok(b.includes('@AppStorage("gus.board.highlightsState")'));
  assert.ok(b.includes('highlightsState") private var state = "expanded"'));
  assert.ok(b.includes('@AppStorage("gus.board.highlightsAlwaysTop")'));
  for (const label of [
    "P1 OPEN",
    "WAITING / BLOCKED",
    "OVERDUE",
    "DONE",
    "REVENUE POTENTIAL",
    "REVENUE ACTUAL",
  ]) {
    assert.ok(b.includes(label), label);
  }
  // Pull-down steps minimized -> expanded -> full, drag + chevron.
  assert.ok(b.includes("DragGesture(minimumDistance: 24)"));
  assert.ok(b.includes('state = state == "minimized" ? "expanded" : "full"'));
  assert.ok(b.includes('state = state == "full" ? "expanded" : "minimized"'));
  assert.ok(b.includes('state = "hidden"'));
  assert.ok(b.includes("Pull down: expand to the full Endeavor board"));
  // Strip sits below the top bar in RootView, gated by pin/chat.
  const r = root();
  const stripAt = r.indexOf("BoardHighlightsStrip(");
  assert.ok(stripAt > r.indexOf("TopBarView(model: model)"));
  assert.ok(r.includes("highlightsAlwaysTop || model.section == .chat"));
  assert.ok(r.includes("model.section != .board"));
  // Settings carries state + pin (hidden never strands).
  const s = sections();
  assert.ok(s.includes('Picker("Board highlights strip"'));
  for (const tag of ['"hidden"', '"minimized"', '"expanded"', '"full"']) {
    assert.ok(s.includes(`.tag(${tag})`), tag);
  }
  assert.ok(s.includes("Highlights always at the top"));
});

test("rail buttons toggleable, Menu and Chat never stranded", () => {
  const r = root();
  for (const key of [
    "gus.rail.chat",
    "gus.rail.search",
    "gus.rail.jobs",
    "gus.rail.approvals",
    "gus.rail.gateways",
    "gus.rail.shield",
    "gus.rail.newChat",
  ]) {
    assert.ok(r.includes(`@AppStorage("${key}")`), key);
    assert.ok(sections().includes(`@AppStorage("${key}")`), key);
  }
  // No toggle exists for the Menu (Settings way back).
  assert.ok(!r.includes("gus.rail.menu"));
  assert.ok(!sections().includes("gus.rail.menu"));
  assert.ok(r.includes('Button("Settings")'));
  // Chat reappears if New chat is hidden too.
  assert.ok(r.includes("chatVisible: Bool { showChat || !showNewChat }"));
  // Settings surface: toggles + presets + board shares its key.
  const s = sections();
  assert.ok(s.includes("struct SettingsRailButtonsView"));
  assert.ok(s.includes("Focused (Chat, board, New chat)"));
  assert.ok(s.includes('Button("Show all")'));
  assert.ok(s.includes("the way back here"));
});

test("self-upgrade seam: check, modes, one-click, rollback, log, never publish", () => {
  const u = upgrade();
  // Remote tag check against the same releases endpoint.
  assert.ok(u.includes("api.github.com/repos/startekenterprises-ai/gus/releases/latest"));
  assert.ok(u.includes('@AppStorage("gus.selfUpgrade.mode")'));
  for (const tag of ['"off"', '"ask"', '"auto"']) {
    assert.ok(u.includes(`.tag(${tag})`), tag);
  }
  // Auto = check + prepare only, stated in code and UI.
  assert.ok(u.includes("It never pulls, builds or installs unattended"));
  assert.ok(u.includes('check(prepare: mode == "auto")'));
  assert.ok(u.includes('"prepared"'));
  // One click: clean-tree refusal, ff-only pull, test gate,
  // existing build scripts, checksum verify, backup, swap.
  assert.ok(u.includes('"refused-dirty"'));
  assert.ok(u.includes('["pull", "--ff-only"]'));
  assert.ok(u.includes('shell(repo, "npm test")'));
  assert.ok(u.includes("sh hosts/mac-app/build-dmg.sh"));
  assert.ok(u.includes("sh hosts/ios-app/build-ipa.sh"));
  assert.ok(u.includes("verifyDMG"));
  assert.ok(u.includes('"rolled-back"'));
  assert.ok(u.includes("rollbackSource"));
  // Outcome log (RSI record), capped.
  assert.ok(u.includes("outcomes.jsonl"));
  assert.ok(u.includes("appendOutcome"));
  // Never publish: no push/tag/release-upload invocation.
  assert.ok(!u.includes('"push"'));
  assert.ok(!u.includes("gh release"));
  assert.ok(u.includes("never pushes or publishes"));
  // Launch hook + Settings section wired.
  assert.ok(root().includes("SelfUpgradeModel.shared.checkOnLaunchIfEnabled()"));
  assert.ok(sections().includes("SettingsSelfUpgradeView()"));
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes('id: "self-upgrade"'));
  assert.ok(help.includes("auto only checks and prepares"));
});
