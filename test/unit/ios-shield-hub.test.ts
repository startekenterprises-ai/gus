/**
 * v0.35.0: the navigation + Shield hub pins.
 *
 * What is pinned here:
 *  - The DEFCON level table (numbers, labels, glosses,
 *    colors) is the Agent-Shield posture page's own
 *    (agent-shield-connector POSTURE_LEVELS/POSTURE_COLORS),
 *    and BOTH apps carry it character-for-character — the
 *    iPhone's in ShieldKit, the Mac's mirrored in its own
 *    ProtectionStatus.swift, because the two apps share no
 *    code. A drifted label or color on either side fails
 *    here, not on a lock screen.
 *  - Each platform's mapping from its OWN local settings:
 *    iPhone — off → DARK, Permissive → DEGRADED, Standard →
 *    WATCH, Strict → STEADY (STRAIN unreachable: the
 *    on-device scanner is in-process); Mac — killed or
 *    unprovisioned → DARK, Governor permissive → DEGRADED,
 *    gate not required → STRAIN, fail-open → WATCH,
 *    enforcing + required + fail-closed → STEADY.
 *  - The hub's toggles write the SAME persisted keys
 *    ShieldSettings reads (gus.shield.enabled /
 *    gus.shield.posture) — a parallel state would let the
 *    hub and the scanner disagree about protection.
 *  - The tab bar has three roots (four through v0.49.0;
 *    v0.50.0 folded Activity into the hub and put Shield
 *    in the center — the structure pins live in
 *    ios-nav-cleanup.test.ts); Settings is gone from it
 *    and lives behind Chat's hamburger, which also carries
 *    New Chat (About rode there too until v0.58.1 moved it
 *    to the bottom of Settings — its pins live in
 *    ios-about-settings.test.ts); the Shield tab hosts the
 *    hub, and the hub hosts the same ShieldLogView
 *    (embedded).
 *  - New Chat's honesty: the model drops the cached brain
 *    (the on-device context reset) and resets the session
 *    style, and its notices never claim a new thread or a
 *    deletion — deleting is Settings → Privacy's job, and
 *    both notices say so.
 *  - The Mac's main screen carries the badge and the
 *    Protection shortcut (settingsSection = .protection).
 *
 * v0.62.0: the compact DEFCON pill leaves Chat's header
 * and the pill struct is retired — the level rides as a
 * badge on the Shield tab itself (RootView, derived from
 * the same keys through the same ShieldProtectionStatus
 * .current), and the full status lives in the hub. The
 * "hamburger" test below carries the new pins.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const iosStatus = read(
  "apps/ios/Packages/ShieldKit/Sources/ShieldKit/ProtectionStatus.swift",
);
const macStatus = read("hosts/mac-app/Sources/GusApp/ProtectionStatus.swift");
const shieldKit = read(
  "apps/ios/Packages/ShieldKit/Sources/ShieldKit/ShieldKit.swift",
);
const hub = read("apps/ios/App/ShieldHubView.swift");
const rootView = read("apps/ios/App/RootView.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const shieldLog = read("apps/ios/App/ShieldLogView.swift");
const macRoot = read("hosts/mac-app/Sources/GusApp/RootView.swift");

/** The page's level table, verbatim — every literal must
 *  appear in BOTH platform definitions. */
const LEVEL_TABLE: Array<[string, string, string]> = [
  // label, gloss, color hex
  ["STEADY", "Calm", "#137333"],
  ["WATCH", "Watchful", "#6a9a00"],
  ["STRAIN", "Strained", "#b06000"],
  ["DEGRADED", "Impaired", "#c2410c"],
  ["DARK", "Down", "#d93025"],
];

test("defcon: the page's level table, identical on both platforms", () => {
  for (const [label, gloss, hex] of LEVEL_TABLE) {
    for (const [name, src] of [
      ["iOS ShieldKit", iosStatus],
      ["Mac ProtectionStatus", macStatus],
    ] as const) {
      assert.ok(src.includes(`"${label}"`), `${name} is missing label ${label}`);
      assert.ok(src.includes(`"${gloss}"`), `${name} is missing gloss ${gloss}`);
      assert.ok(src.includes(`"${hex}"`), `${name} is missing color ${hex}`);
    }
  }
  // The level numbers themselves: dark is 1, steady is 5.
  for (const src of [iosStatus, macStatus]) {
    assert.ok(src.includes("case dark = 1"));
    assert.ok(src.includes("case steady = 5"));
  }
});

test("defcon: the iPhone mapping from its own Shield settings", () => {
  assert.ok(iosStatus.includes("guard enabled else { return .dark }"));
  assert.ok(iosStatus.includes("case .permissive: return .degraded"));
  assert.ok(iosStatus.includes("case .standard: return .watch"));
  assert.ok(iosStatus.includes("case .strict: return .steady"));
});

test("defcon: the Mac mapping from its own panel status", () => {
  assert.ok(macStatus.includes("if s.killed || !s.shield.provisioned { return .dark }"));
  assert.ok(macStatus.includes('if s.governorMode == "permissive" { return .degraded }'));
  assert.ok(macStatus.includes("if !s.shield.required { return .strain }"));
  assert.ok(macStatus.includes('if s.shield.onUnavailable != "closed" { return .watch }'));
  assert.ok(macStatus.includes("return .steady"));
});

test("hub: toggles write ShieldSettings' own keys — no parallel state", () => {
  for (const key of ["gus.shield.enabled", "gus.shield.posture"]) {
    assert.ok(shieldKit.includes(`"${key}"`), `ShieldKit must persist ${key}`);
    assert.ok(hub.includes(`@AppStorage("${key}")`), `the hub must bind ${key}`);
  }
  // The hub hosts the log, embedded, as its lower half.
  assert.ok(hub.includes("ShieldLogView(embedded: true)"));
  assert.ok(shieldLog.includes("var embedded = false"));
  // The hub's banner derives from the same keys, through
  // the one derivation.
  assert.ok(hub.includes("ShieldProtectionStatus.current("));
});

test("tabs: three roots, Settings gone, Shield tab is the hub", () => {
  const assertions = rootView.match(/\.toolbar\(\.visible, for: \.tabBar\)/g) ?? [];
  assert.equal(assertions.length, 3, "one visibility assertion per tab root (v0.100.16: Chat/Board/Shield)");
  assert.ok(!rootView.includes('Label("Settings", systemImage: "gearshape")'),
    "the Settings tab item must be gone");
  assert.ok(rootView.includes("ShieldHubView()"), "the Shield tab hosts the hub");
  assert.ok(rootView.includes("ChatView(session: session)"),
    "Chat receives RootView's session for its Settings door");
});

test("hamburger: New chat and Settings — and New Chat's honest reset", () => {
  assert.ok(chatView.includes("line.3.horizontal"), "the hamburger glyph");
  assert.ok(chatView.includes('Label("New chat", systemImage: "square.and.pencil")'));
  assert.ok(chatView.includes('Label("Settings", systemImage: "gearshape")'));
  assert.ok(chatView.includes("SettingsSheet(session: session)"));
  // The reset itself: drop the cached brain (its LLM
  // history is the on-device context) + reset session style.
  assert.ok(chatView.includes("func startNewChat()"));
  assert.ok(chatView.includes("PersonaSessionStyle.reset()"));
  assert.ok(chatView.includes("brain = nil"));
  // The notices tell the truth in both modes: history is
  // NOT deleted, and Core has no running context to clear.
  assert.ok(chatView.includes("Your history above is still saved; deleting it lives in Settings → Privacy."));
  assert.ok(chatView.includes("every message is already its own job, so there is no running conversation context there to clear"));
  // About is ONE view behind ONE door (v0.58.1): the
  // bottom of Settings. Chat carries no About path at
  // all — the full pins live in ios-about-settings.test.ts.
  assert.ok(settingsView.includes("struct AboutSection: View"));
  assert.ok(settingsView.includes("AboutSection()"));
  assert.ok(!chatView.includes("AboutSection()"));
  assert.ok(!chatView.includes("showAbout"));
  // v0.62.0: the pill no longer sits in Chat — the
  // DEFCON level rides as a badge on the Shield tab
  // (RootView), and the full status lives in the hub.
  assert.ok(!chatView.includes("ProtectionStatusPill()"),
    "Chat carries no DEFCON pill anymore");
  assert.ok(!hub.includes("struct ProtectionStatusPill"),
    "the pill itself is retired, not just unpinned from Chat");
  assert.ok(rootView.includes('.badge("D\\(shieldStatus.level)")'),
    "the Shield tab carries the level as its badge");
  assert.ok(rootView.includes("ShieldProtectionStatus.current("),
    "the badge derives through the one derivation, from the same keys");
});

test("mac: badge + protection shortcut on the main screen", () => {
  assert.ok(macRoot.includes("DEFCON"), "v0.93.8: DEFCON+Protection one button");
  assert.ok(!macRoot.includes("ProtectionStatusBadge(status: status)"), "badge merged into the button");
  assert.ok(macRoot.includes("model.settingsSection = .protection"));
  assert.ok(macRoot.includes("model.section = .settings"));
  assert.ok(macStatus.includes("struct ProtectionStatusBadge: View"));
});
