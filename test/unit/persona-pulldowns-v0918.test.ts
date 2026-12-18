/**
 * v0.91.8: persona pull-downs + lineup reorder.
 *
 * Voice and brain cards were walls of open rows. Now both
 * are pull-downs (current pick shown, tap opens the list)
 * with Hear audition preserved. The lineup rearranges:
 * hold a persona on iPhone -> Rearrange -> wiggle + drag;
 * right-click Move left/right on the Mac. Order persists
 * through the one shelf record per device; the Wildcard
 * stays pinned front, no persona pinned last.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const picker = read("apps/ios/App/PersonaPickerView.swift");
const shelf = read("apps/ios/Shared/CustomPersonas.swift");
const macViews = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
const help = read("packages/panel/src/help.ts");

test("voice pull-down: grouped by source, Hear preserved", () => {
  const card = picker.slice(
    picker.indexOf("private func voiceCard"),
    picker.indexOf("// MARK: - The brain card"));
  assert.ok(card.includes("Menu {"), "the voice card is a pull-down");
  assert.ok(card.includes('Section("On-device Kokoro · this iPhone")'),
    "voices grouped by source");
  assert.ok(card.includes('"chevron.up.chevron.down"'), "pull-down affordance");
  assert.ok(card.includes('DisclosureGroup("Hear every voice"'),
    "audition rows one disclosure away");
  assert.ok(card.includes("VoicePreviewButton(voice: currentVoice"),
    "Hear speaks the current voice without opening anything");
  assert.ok(card.includes("your pick") && card.includes("shipped voice"),
    "whose pick it is stays stated");
});

test("brain pull-down: lineup order, state per brain", () => {
  const card = picker.slice(
    picker.indexOf("private func brainCard"),
    picker.indexOf("// MARK: - The memory card"));
  assert.ok(card.includes("Menu {"), "the brain card is a pull-down");
  const order = [
    card.indexOf("brainMenuItem(GUSModelManifest.brainVision"),
    card.indexOf("brainMenuItem(GUSModelManifest.brainSmarterVision"),
    card.indexOf("brainMenuItem(GUSModelManifest.brainUncensoredVision"),
    card.indexOf("brainMenuItem(GUSModelManifest.brainSmarter,"),
  ];
  assert.ok(order.every((i) => i >= 0));
  assert.deepEqual([...order].sort((a, b) => a - b), order,
    "Everyday vision, Smarter vision, Smarter uncensored vision, Smartest");
  assert.ok(picker.includes('"Downloaded" : "Requires download"'),
    "each item states downloaded or requires-download");
  assert.ok(!card.includes("runs on the Mac today; too big for iPhone yet"),
    "Smarter vision is pickable on iPhone since v0.92.11");
  assert.ok(card.includes('Section("Downloaded, from Advanced")'),
    "downloaded Advanced brains are selectable, and an Advanced current brain keeps its checkmark (v0.93.0)");
  assert.ok(card.includes("advancedEntries.filter"),
    "the Advanced section reads the manifest's Advanced list");
});

test("reorder iPhone: hold, wiggle, drag, persisted", () => {
  assert.ok(picker.includes('Label("Rearrange personas"'),
    "hold a persona offers Rearrange");
  assert.ok(picker.includes("repeatForever(autoreverses: true)"),
    "the lineup wiggles in rearrange mode");
  assert.ok(picker.includes("DragGesture(minimumDistance: 6)"),
    "drag left or right moves a persona");
  assert.ok(picker.includes("personaShelf.moveVisible("),
    "the drag writes through PersonaShelf — the one order record");
  // v0.91.10: the v0.91.8 archive failed on wrong labels
  // (have 'from:to:', expected 'fromOffsets:toOffset:').
  // Pin the real signature at every call site.
  assert.ok(picker.includes("fromOffsets: IndexSet(integer: from)"),
    "moveVisible called with fromOffsets: label");
  assert.ok(picker.includes("toOffset: target > from ? target + 1 : target"),
    "moveVisible called with toOffset: label");
  assert.ok(!/moveVisible\(\s*from:/.test(picker),
    "the wrong 'from:' label never returns");
  assert.ok(shelf.includes('"gus.persona.order"'),
    "the order persists under the shelf key");
  assert.ok(picker.includes('Button("Done")'), "Done leaves rearrange mode");
  assert.ok(picker.includes("if !arranging { choose(starter) }"),
    "taps do not pick while rearranging");
});

test("reorder Mac: persisted order, Move left/right, strip reads it", () => {
  assert.ok(macViews.includes("final class MacPersonaOrderStore"),
    "the Mac keeps its own arrangement");
  assert.ok(macViews.includes('private let key = "gus.persona.order"'),
    "same key name as the iPhone shelf");
  assert.ok(macViews.includes("orderStore.ordered("),
    "the strip renders the arranged lineup");
  assert.ok(macViews.includes('Button("Move left")'));
  assert.ok(macViews.includes('Button("Move right")'));
  assert.ok(macViews.includes("MacPersona.personaStarters + customStore.starters"),
    "custom personas reorder with the starters");
  assert.ok(macViews.includes("Picker(\"\", selection: voiceSelection(starter))"),
    "Mac voice was already a pull-down, kept");
  assert.ok(macViews.includes('DisclosureGroup("Hear every voice")'),
    "Mac Hear audition kept");
});

test("help says pull-downs and rearrange plainly", () => {
  assert.ok(help.includes("the voice and brain cards are pull-downs"));
  assert.ok(help.includes("Rearrange personas"));
  assert.ok(help.includes("no persona is pinned last"));
});
