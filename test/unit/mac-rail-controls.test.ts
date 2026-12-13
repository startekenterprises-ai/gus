/**
 * v0.75.0: the Mac rail controls, from Glenn's field
 * list on the 0.74.0 DMG (2026-12-07):
 *
 *  - The rail icons are a touch larger (38 pt buttons,
 *    18 pt glyphs, a 64 pt rail (62 through v0.90.0; the v0.90.1 redesign gave the gold selected pill room to breathe)) — big enough to hit
 *    and read at a glance.
 *  - Hovering a rail entry turns the pointer into the
 *    pointing hand — pushed and popped by the same
 *    hover bookkeeping that drives the bubbles. (The
 *    hand itself moved to GusCursor.swift in v0.90.2
 *    and went navy-and-gold circuit-laced; its design
 *    is pinned in mac-cyborg-cursor-v0902.test.ts.)
 *  - ⌘J jumps to Chat and ⌘K opens the conversation
 *    list, via invisible catcher buttons in the main
 *    window; both shortcuts are named in the bubbles
 *    that advertise them (Chat's and Search's).
 *  - Clicking the rail's Chat entry pops out the
 *    conversation list, not just the section.
 *  - The rail's bottom is the hamburger alone: the
 *    duplicate Check-for-updates button and the
 *    Settings gear are gone, and the menu itself is
 *    down to Check for updates + Settings (New chat
 *    keeps its own rail button; the setup guide lives
 *    in Settings → General).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const rootView = read("hosts/mac-app/Sources/GusApp/RootView.swift");
const gusCursor = read("hosts/mac-app/Sources/GusApp/GusCursor.swift");

/** One named section of a Swift file, sliced from its
 * declaration to the next section's declaration. */
function section(src: string, startMarker: string, endMarker: string): string {
  const start = src.indexOf(startMarker);
  assert.notEqual(start, -1, `section start not found: ${startMarker}`);
  const end = src.indexOf(endMarker, start + startMarker.length);
  assert.notEqual(end, -1, `section end not found: ${endMarker}`);
  return src.slice(start, end);
}

test("the rail icons stepped up a size", () => {
  const rail = section(rootView, "private func railButton(", "\n}\n");
  assert.ok(rail.includes(".font(.system(size: 18))"), "rail glyphs are 18 pt");
  assert.ok(rail.includes(".frame(width: 38, height: 38)"), "rail buttons are 38 pt");
  assert.ok(rootView.includes(".frame(width: 64)"), "the rail itself is 64 pt wide (62 through v0.90.0; v0.90.1 gave the gold selected pill room)");
  assert.ok(
    rootView.includes(".offset(x: 19 + 8 + 115)"),
    "the hover bubble's offset follows the bigger button (half of 38, a gap, half the bubble)",
  );
});

test("the Shield spear rides the rail hover", () => {
  assert.ok(gusCursor.includes("enum GusHandCursor"), "the cursor is its own type (GusCursor.swift since v0.90.2)");
  assert.ok(
    gusCursor.includes("knight's shield"),
    "the spear carries the knight's shield at its tail (v0.90.3)",
  );
  assert.ok(
    !gusCursor.includes("hand.point.up.fill"),
    "the circuit-laced hand is gone — too much for the old iMac",
  );
  const hover = section(rootView, "private func hoverChanged(", "\n}\n");
  assert.ok(hover.includes("GusHandCursor.push()"), "entering an entry pushes the spear");
  assert.ok(hover.includes("GusHandCursor.pop()"), "leaving pops it");
});

test("⌘J and ⌘K are real shortcuts, and the bubbles say so", () => {
  assert.ok(rootView.includes('.keyboardShortcut("j", modifiers: .command)'), "⌘J is registered");
  assert.ok(rootView.includes('.keyboardShortcut("k", modifiers: .command)'), "⌘K is registered");
  assert.ok(
    rootView.includes('Button("") { model.section = .chat }'),
    "⌘J jumps to Chat",
  );
  assert.ok(
    rootView.includes('Button("") { model.chatsPanelPresented = true }'),
    "⌘K opens the conversation list",
  );
  assert.ok(rootView.includes("⌘J jumps here from anywhere in the window"), "Chat's bubble names ⌘J");
  assert.ok(rootView.includes("⌘K opens the conversation list today"), "Search's bubble names ⌘K");
});

test("clicking rail Chat pops out the conversation list", () => {
  const chat = section(rootView, 'railButton(symbol: "bubble.left.and.bubble.right"', 'label: "Search"');
  assert.ok(chat.includes("model.section = .chat"), "Chat still selects the chat section");
  assert.ok(
    chat.includes("model.chatsPanelPresented = true"),
    "and it presents the chats slide-over — the history pop-out the operator asked for",
  );
});

test("the rail bottom is the hamburger alone", () => {
  assert.ok(
    !rootView.includes('railButton(symbol: "arrow.down.circle"'),
    "the duplicate Check-for-updates rail button is gone",
  );
  assert.ok(
    !rootView.includes('railButton(symbol: "gearshape", label: "Settings"'),
    "the duplicate Settings gear is gone",
  );
  const menu = section(rootView, "Menu {", "} label: {");
  assert.ok(menu.includes('Button("Check for updates")'), "the menu keeps Check for updates");
  assert.ok(menu.includes('Button("Settings")'), "the menu keeps Settings");
  assert.ok(!menu.includes('Button("New chat")'), "New chat is out of the menu (its rail button remains)");
  assert.ok(!menu.includes('Button("Setup guide")'), "the setup guide is out of the menu (Settings → General keeps it)");
});
