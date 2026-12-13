/**
 * v0.90.2: the secure-AI hand cursor. Hovering a
 * clickable in the Mac chat window turns the arrow
 * into a pointing hand laced with gold circuit traces
 * on brand navy — Borg-tech lacing, a tiny shield on
 * the palm — instead of the plain near-black rail
 * hand v0.75.0 shipped. The direction: clickable
 * should feel like GUS, not like a web link.
 *
 * What is pinned here:
 *  - The cursor is drawn in code from the system's
 *    hand symbol: navy hand, gold traces/nodes/shield
 *    masked to the silhouette, white outline with a
 *    gold edge, fingertip hot spot, Retina drawing
 *    handler, standard pointing-hand fallback.
 *  - `.gusHandCursor()` is balanced by construction:
 *    push on hover-in, pop on hover-out AND on
 *    disappear mid-hover, so the hand never strands.
 *  - It rides the surfaces the operator sees: rail
 *    (via its hover bookkeeping), top-bar pills,
 *    persona strip cells, composer +/mic/send,
 *    sidebar tabs, the Shield receipt disclosure,
 *    and the pin bar.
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

test("the hand is navy, circuit-laced in gold, shield on the palm", () => {
  assert.ok(cursor.includes("enum GusHandCursor"), "the cursor is its own type");
  assert.ok(
    cursor.includes('NSImage(systemSymbolName: "hand.point.up.fill"'),
    "drawn from the system's pointing-hand symbol",
  );
  assert.ok(cursor.includes("pointSize: 28"), "cursor-sized, still readable as a hand");
  assert.ok(
    cursor.includes("0x14 / 255") && cursor.includes("0x4A / 255"),
    "the hand wears the brand navy",
  );
  assert.ok(
    cursor.includes("0xD4 / 255") && cursor.includes("0xAF / 255"),
    "the lacing wears cursor-bright gold",
  );
  assert.ok(cursor.includes("circuitLacing"), "gold circuit traces are drawn in code");
  assert.ok(cursor.includes("NSBezierPath"), "traces and nodes are bezier-drawn");
  assert.ok(
    cursor.includes('NSImage(systemSymbolName: "shield.fill"'),
    "the tiny shield rides the palm",
  );
  assert.ok(
    cursor.includes("operation: .destinationIn"),
    "the lacing is masked to the hand's silhouette — no stray gold on the background",
  );
  assert.ok(cursor.includes("tinted(configured, color: .white)"), "white outline for any background");
  assert.ok(cursor.includes("return .pointingHand"), "fallback is the standard pointing hand");
});

test("fingertip hot spot, Retina-crisp", () => {
  assert.ok(cursor.includes("NSCursor(image: image, hotSpot: hotSpot)"), "custom cursor image");
  assert.ok(cursor.includes("drawn.width * 0.44"), "hot spot sits on the fingertip");
  assert.ok(
    cursor.includes("NSImage(size: canvas, flipped: false)"),
    "drawing handler re-runs at backing scale — no 1x bitmap on Retina",
  );
});

test("the hover modifier is balanced, even mid-hover disappearances", () => {
  assert.ok(cursor.includes("func gusHandCursor()"), "one modifier door");
  assert.ok(cursor.includes(".onHover"), "hover drives it");
  assert.ok(cursor.includes("GusHandCursor.push()"), "hover-in pushes the hand");
  assert.ok(cursor.includes("GusHandCursor.pop()"), "hover-out pops back to the arrow underneath");
  assert.ok(cursor.includes(".onDisappear"), "a view vanishing mid-hover pops too — never stranded");
  assert.ok(cursor.includes("@State private var inside"), "the modifier remembers its push");
});

test("the hand rides the clickable surfaces", () => {
  // Rail: through its existing hover bookkeeping.
  assert.ok(rootView.includes("GusHandCursor.push()"), "rail entries push the hand");
  assert.ok(rootView.includes("GusHandCursor.pop()"), "rail entries pop it");
  // Top-bar pills + slide-over rows.
  assert.ok(
    (rootView.match(/\.gusHandCursor\(\)/g) ?? []).length >= 6,
    "Chats/Protection/Invite pills and slide-over rows wear the hand",
  );
  // Persona strip cells (one shared cell builder).
  assert.ok(personaViews.includes(".gusHandCursor()"), "persona cells wear the hand");
  // Sidebar segmented tabs (one shared tab builder).
  assert.ok(sidebarView.includes(".gusHandCursor()"), "sidebar tabs wear the hand");
  // Chat: Call, composer +/mic/send, Shield disclosure,
  // pin bar, approvals, mute, stage — broadly applied.
  assert.ok(
    (chatView.match(/\.gusHandCursor\(\)/g) ?? []).length >= 18,
    "chat clickables wear the hand (Call, composer, disclosure, pin, approvals, stage)",
  );
  assert.ok(
    chatView.indexOf(".gusHandCursor()") < chatView.indexOf('.help("Call GUS'),
    "the Call pill itself is covered",
  );
});
