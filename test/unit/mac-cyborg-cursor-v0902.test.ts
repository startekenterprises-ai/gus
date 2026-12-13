/**
 * v0.90.3: the Shield spear cursor. The v0.90.2
 * circuit-laced hand was too much — visually, and
 * for an older patched iMac mid-build, where it
 * blipped. Hovering a clickable now turns the arrow
 * into a slim Agent-Shield jousting spear: navy
 * spearhead at the hot spot, gold shaft, a small
 * knight's shield at the tail.
 *
 * What is pinned here:
 *  - Drawn once into a cached bitmap singleton:
 *    no drawing handler, no symbol tinting, no
 *    masking composite, no offset outline rings.
 *  - Push/pop is depth-counted, so moving between
 *    adjacent/nested clickables never blips through
 *    the arrow; hover tracks inside-ness in a
 *    reference box, never toggling @State.
 *  - It rides the same surfaces the hand did: rail,
 *    top-bar pills, persona cells, composer,
 *    sidebar tabs, Shield disclosure, pin bar.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const cursor = read("hosts/mac-app/Sources/GusApp/GusCursor.swift");
const rootView = read("hosts/mac-app/Sources/GusApp/RootView.swift");
const chatView = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const personaViews = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
const sidebarView = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");

test("the spear is navy and gold, knight's shield at the tail", () => {
  assert.ok(cursor.includes("enum GusHandCursor"), "the cursor is its own type");
  assert.ok(cursor.includes("jousting spear"), "a spear, not a hand");
  assert.ok(cursor.includes("knight's shield"), "the shield rides the tail");
  assert.ok(
    cursor.includes("0x14 / 255") && cursor.includes("0x4A / 255"),
    "spearhead and shield wear the brand navy",
  );
  assert.ok(
    cursor.includes("0xD4 / 255") && cursor.includes("0xAF / 255"),
    "shaft, edge, border and cross wear cursor-bright gold",
  );
  assert.ok(cursor.includes("NSBezierPath"), "drawn in code with beziers");
  assert.ok(!cursor.includes("hand.point.up.fill"), "the hand symbol is gone");
  assert.ok(!cursor.includes("circuitLacing"), "the circuit lacing is gone");
});

test("drawn once, cached, never redrawn per hover", () => {
  assert.ok(
    cursor.includes("private static let cursor: NSCursor = make()"),
    "one cached singleton cursor",
  );
  assert.ok(cursor.includes("image.lockFocus()"), "pre-rendered into a bitmap once");
  assert.ok(cursor.includes("scale.scale(by: 2)"), "drawn at 2x for Retina");
  assert.ok(
    !cursor.includes("flipped: false"),
    "no drawing handler re-running on hover",
  );
  assert.ok(
    !cursor.includes("destinationIn"),
    "no masking composite",
  );
  assert.ok(!cursor.includes("ringOffsets"), "no offset outline rings");
  assert.ok(
    cursor.includes("NSCursor(image: image, hotSpot:"),
    "custom cursor image, tip hot spot",
  );
});

test("depth-counted push/pop — no blip between clickables", () => {
  assert.ok(cursor.includes("private static var depth = 0"), "depth counter");
  assert.ok(cursor.includes("if depth == 1 { cursor.push() }"), "only the outermost enter pushes");
  assert.ok(cursor.includes("if depth == 0 { NSCursor.pop() }"), "only the outermost leave pops");
  assert.ok(cursor.includes("guard depth > 0"), "pop never underflows");
});

test("hover costs no re-render and never strands the spear", () => {
  assert.ok(cursor.includes("func gusHandCursor()"), "one modifier door");
  assert.ok(cursor.includes(".onHover"), "hover drives it");
  assert.ok(cursor.includes("GusHoverBox"), "inside-ness lives in a reference box");
  assert.ok(
    !cursor.includes("@State private var inside"),
    "hover never toggles @State — no view re-render under the pointer",
  );
  assert.ok(cursor.includes(".onDisappear"), "a view vanishing mid-hover pops too");
  assert.ok(cursor.includes("GusHandCursor.push()"), "hover-in pushes");
  assert.ok(cursor.includes("GusHandCursor.pop()"), "hover-out pops");
});

test("the spear rides the clickable surfaces", () => {
  assert.ok(rootView.includes("GusHandCursor.push()"), "rail entries push the spear");
  assert.ok(rootView.includes("GusHandCursor.pop()"), "rail entries pop it");
  assert.ok(
    (rootView.match(/\.gusHandCursor\(\)/g) ?? []).length >= 6,
    "Chats/Protection/Invite pills and slide-over rows wear the spear",
  );
  assert.ok(personaViews.includes(".gusHandCursor()"), "persona cells wear the spear");
  assert.ok(sidebarView.includes(".gusHandCursor()"), "sidebar tabs wear the spear");
  assert.ok(
    (chatView.match(/\.gusHandCursor\(\)/g) ?? []).length >= 18,
    "chat clickables wear the spear (Call, composer, disclosure, pin, approvals, stage)",
  );
});
