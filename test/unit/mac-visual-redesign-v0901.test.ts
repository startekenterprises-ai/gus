/**
 * v0.90.1: the Mac visual redesign — warm paper, deep
 * navy, the icon's gold, rounded everything. The
 * direction: a side-by-side against a warm, spacious
 * chat app made GUS's flat gray read dated, so the
 * Mac window takes the brand palette and the rounded
 * shapes while every action, label, and record stays
 * exactly where it was.
 *
 * What is pinned here:
 *  - GusTheme carries the palette as ADAPTIVE colors
 *    (dynamic provider, light/dark pairs) — no
 *    light-only hardcoding that breaks dark mode.
 *  - The composer is one rounded card with the +
 *    menu INSIDE on the left (pin a task, new chat —
 *    real doors, no pretend attach), a borderless
 *    field, the mic, and the circular navy send;
 *    Enter still sends, Esc still resigns.
 *  - Bubbles round to the theme radius; the
 *    operator's are navy, GUS's are surface cards.
 *  - Shield receipts render as a chip (verdict +
 *    monospaced receipt id, full record under a
 *    disclosure) and blocked messages as an amber
 *    card — the core's words preserved verbatim.
 *  - DEFCON is a tinted status pill, not red text;
 *    the top bar carries avatar + name + status dot
 *    + persona; Call/Invite/Protection/Chats are
 *    pills; exactly one Call button still.
 *  - The rail's selected state and the persona
 *    strip's selected ring are gold; the sidebar
 *    tabs ride a segmented pill container.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const theme = read("hosts/mac-app/Sources/GusApp/GusTheme.swift");
const chat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const rootView = read("hosts/mac-app/Sources/GusApp/RootView.swift");
const sidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");
const personas = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
const protection = read("hosts/mac-app/Sources/GusApp/ProtectionStatus.swift");

test("theme: warm paper, navy, gold — adaptive in both modes", () => {
  for (const token of ["paper", "surface", "surfaceMuted", "navy", "gold"]) {
    assert.ok(theme.includes(`static let ${token}`), `GusTheme.${token} exists`);
  }
  assert.ok(
    theme.includes("NSColor(name: nil)"),
    "colors resolve through the dynamic provider",
  );
  assert.ok(theme.includes(".darkAqua"), "dark appearance is a first-class pair");
  assert.ok(theme.includes("bubbleRadius: CGFloat = 18"), "bubbles round to 18");
  assert.ok(theme.includes("composerRadius: CGFloat = 24"), "composer rounds to 24");
});

test("composer: one rounded card, + inside, circular navy send, same keys", () => {
  const composer = chat.slice(
    chat.indexOf("private var composer: some View"),
    chat.indexOf("private var canSend"),
  );
  assert.ok(composer.includes("composerPlusMenu"), "+ menu inside the composer");
  assert.ok(
    composer.indexOf("composerPlusMenu") < composer.indexOf("TextField"),
    "the + sits left of the field, inside the card",
  );
  assert.ok(composer.includes(".textFieldStyle(.plain)"), "borderless field in the card");
  assert.ok(composer.includes("GusTheme.composerRadius"), "the card rounds to the theme");
  // v0.91.4: Enter still sends — and force-scrolls the
  // transcript to the operator's own message (the jump
  // arrow's unseen badge never counts your own send).
  assert.ok(composer.includes(".onSubmit {"), "Enter still sends");
  assert.ok(composer.includes("chatForceScroll = true"), "own send lands in view");
  assert.ok(composer.includes("model.sendComposer()"), "Enter still sends");
  assert.ok(composer.includes("onExitCommand"), "Esc still resigns");
  assert.ok(chat.includes('Label("Pin a task", systemImage: "pin.fill")'), "+ opens the real pin sheet");
  assert.ok(chat.includes("model.newChat()"), "+ carries the real new-chat action");
  assert.ok(
    chat.includes("Circle().fill(canSend ? GusTheme.navy"),
    "circular send fills navy when sendable",
  );
});

test("bubbles: navy for the operator, surface card for GUS, theme radius", () => {
  assert.ok(chat.includes("fill(mine ? GusTheme.navy : GusTheme.surface)"));
  assert.ok(chat.includes("cornerRadius: GusTheme.bubbleRadius"));
  assert.ok(chat.includes(".lineSpacing(3)"), "comfortable line spacing");
});

test("shield records: receipt chip and blocked card, words preserved", () => {
  assert.ok(chat.includes("shieldReceiptChip"), "receipts render as a chip");
  assert.ok(
    chat.includes("Shield scan — no known-bad patterns detected"),
    "verdict in plain words on the chip",
  );
  assert.ok(
    chat.includes("design: .monospaced"),
    "receipt id in small monospaced type",
  );
  assert.ok(
    chat.includes('DisclosureGroup("Full receipt")'),
    "the full record stays one disclosure away",
  );
  assert.ok(chat.includes("shieldBlockedCard"), "blocked messages render as a card");
  assert.ok(
    chat.includes("Blocked by the Shield gate — nothing ran"),
    "the blocked card leads with the outcome",
  );
  assert.ok(
    chat.includes("Color.orange.opacity(0.12)"),
    "the blocked card is amber-tinted",
  );
});

test("header: avatar, name, status dot, persona; DEFCON as a pill", () => {
  assert.ok(rootView.includes("model.displayAvatarImage"), "avatar in the top bar");
  assert.ok(rootView.includes("model.activePersona.map"), "active persona named in the header");
  assert.ok(
    rootView.includes("model.reachable ? Color.green : Color.secondary"),
    "status dot rides the header",
  );
  assert.ok(
    protection.includes("Capsule().fill(level.color.opacity(0.16))"),
    "DEFCON is a tinted capsule pill",
  );
  assert.ok(
    !protection.includes(".foregroundColor(level.color)"),
    "DEFCON words no longer shout in the level color",
  );
  // Exactly one Call button still: one VoiceCallButton
  // definition, one use in the top bar.
  assert.equal(chat.split("struct VoiceCallButton").length - 1, 1);
  assert.equal(rootView.split("VoiceCallButton(model: model)").length - 1, 1);
});

test("rail and persona strip: gold selected states", () => {
  assert.ok(rootView.includes("GusTheme.gold.opacity(0.28)"), "rail selection is a gold pill");
  assert.ok(personas.includes("selected ? GusTheme.gold : Color.clear"), "persona ring is gold");
  assert.ok(
    personas.includes("selected ? GusTheme.gold.opacity(0.16) : Color.clear"),
    "selected persona cell carries a gold wash",
  );
});

test("sidebar: centered avatar header, segmented pill tabs", () => {
  assert.ok(sidebar.includes("size: 88"), "avatar leads the sidebar at 88pt");
  assert.ok(
    sidebar.includes("Capsule().fill(GusTheme.surfaceMuted)"),
    "tabs ride a segmented pill container",
  );
  assert.ok(
    sidebar.includes("tab == target ? GusTheme.surface : Color.clear"),
    "the selected tab is a raised surface pill",
  );
});
