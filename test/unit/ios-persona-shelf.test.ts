// GUS v0.69.0 — persona shelf management: Santa takes
// the second seat in the SHIPPED order (both platforms),
// and the iPhone gains an operator arrangement layered
// over the shipped shelf — a custom order and a hidden
// list (PersonaShelf, in CustomPersonas.swift), managed
// from a "Persona order" section in Settings. The Swift
// cannot be compiled on this machine, so the contract is
// pinned from source, the established pattern.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const customs = read("apps/ios/Shared/CustomPersonas.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const macViews = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");

// The PersonaShelf slice of the customs file.
const shelfStart = customs.indexOf("final class PersonaShelf");
const shelf = customs.slice(shelfStart);
assert.ok(shelfStart >= 0, "PersonaShelf not found");

// The picker's strip slice.
const strip = picker.slice(
  picker.indexOf("private var strip"),
  picker.indexOf("private var wildcardCell"),
);
assert.ok(strip.length > 0, "strip slice not found");

test("shipped order: Santa sits at index 1 on both platforms", () => {
  const iosBlock = localBrain.slice(
    localBrain.indexOf("static let personaStarters"),
    localBrain.indexOf("static var allPersonas"),
  );
  const iosIds = [...iosBlock.matchAll(/id: "([^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(iosIds, [
    "gus",
    "santa",
    "agent-shield",
    "therapist",
    "ai-doctor",
    "ai-priest",
    "debbie-downer",
    "nicole",
    "dog-companion",
    "devil",
    "caretaker",
    "personal-trainer",
    "recovery-companion",
  ]);
  assert.equal(iosIds[1], "santa");
  const macIds = [...macPersona.matchAll(/id: "([^"]+)"/g)]
    .map((m) => m[1])
    .filter((id) => iosIds.includes(id));
  assert.deepEqual(macIds, iosIds);
  assert.equal(macIds[1], "santa");
});

test("the store: PersonaShelf persists order + hidden under gus.* keys", () => {
  assert.match(shelf, /final class PersonaShelf: ObservableObject/);
  assert.match(shelf, /static let shared = PersonaShelf\(\)/);
  assert.match(shelf, /static let orderKey = "gus\.persona\.order"/);
  assert.match(shelf, /static let hiddenKey = "gus\.persona\.hidden"/);
  assert.match(shelf, /@Published private\(set\) var customOrder: \[String\]/);
  assert.match(shelf, /@Published private\(set\) var hiddenIDs: \[String\]/);
});

test("order application: stored ids first in sequence, the rest in shelf order", () => {
  // Hidden filtering happens before ordering.
  assert.match(
    shelf,
    /let visible = shelf\.filter \{ !hidden\.contains\(\$0\.id\) \}/,
  );
  // No stored order: the visible shelf passes through.
  assert.match(shelf, /guard !customOrder\.isEmpty else \{ return visible \}/);
  // Listed ids sort by their rank in the stored list;
  // unlisted ids keep shelf order behind them.
  assert.match(shelf, /let listed = visible/);
  assert.match(shelf, /let unlisted = visible\.filter \{ rank\[\$0\.id\] == nil \}/);
  assert.match(shelf, /return listed \+ unlisted/);
});

test("the picker reads the arranged shelf; the Wildcard stays pinned at the front", () => {
  assert.match(strip, /ForEach\(Array\(personaShelf\.visibleShelf\.enumerated\(\)\)/);
  // The strip no longer iterates the raw shipped array.
  assert.ok(!strip.includes("ForEach(LocalBrain.personaStarters)"));
  // The Wildcard cell stands before the shelf cells and
  // outside the arrangement entirely.
  assert.ok(strip.indexOf("wildcardCell") < strip.indexOf("personaShelf.visibleShelf"));
  assert.match(picker, /@ObservedObject private var personaShelf = PersonaShelf\.shared/);
});

test("Gus can never be hidden — refused on write, ignored on read", () => {
  assert.match(shelf, /static let unhideableID = "gus"/);
  assert.match(shelf, /guard id != Self\.unhideableID, !hiddenIDs\.contains\(id\)/);
  // Even a hand-edited defaults can't hide him: the read
  // side subtracts him from the hidden set.
  assert.match(shelf, /Set\(hiddenIDs\)\.subtracting\(\[Self\.unhideableID\]\)/);
});

test("hiding the picked persona settles the pick on Gus", () => {
  assert.match(
    shelf,
    /if LocalBrain\.activeStarter\?\.id == id \{\s*LocalBrain\.fallBackToGus\(\)\s*\}/,
  );
});

test("restore clears order + hidden only — never the assignment keys", () => {
  const restore = shelf.slice(shelf.indexOf("func restoreDefaults()"));
  assert.match(restore, /removeObject\(forKey: Self\.orderKey\)/);
  assert.match(restore, /removeObject\(forKey: Self\.hiddenKey\)/);
  // The shelf store never touches the voice/brain/gen
  // assignment families — those are PersonaAssignmentRestore's.
  assert.ok(!shelf.includes("gus.voice.persona."));
  assert.ok(!shelf.includes("gus.brain.persona."));
  assert.ok(!shelf.includes("gus.gen.persona."));
});

test("Settings: the Persona order section — drag, swipe-to-hide, bring back, restore", () => {
  assert.match(settings, /shelfHeader\("General — persona order"/);
  assert.match(settings, /ForEach\(Array\(personaShelf\.visibleShelf\.enumerated\(\)\)/);
  // v0.93.0: no Edit mode — arrows move, eye hides.
  assert.match(settings, /moveVisible\(\s*fromOffsets: IndexSet\(integer: index\),/);
  assert.match(settings, /personaShelf\.moveVisible\(/);
  assert.match(settings, /personaShelf\.hide\(id: starter\.id\)/);
  assert.match(settings, /personaShelf\.hide\(id: starter\.id\)/);
  assert.match(settings, /Text\("Hidden"\)/);
  assert.match(settings, /Button\("Bring back"\)/);
  assert.match(settings, /personaShelf\.unhide\(id: starter\.id\)/);
  assert.match(settings, /Text\("Restore default personas"\)/);
  assert.match(settings, /personaShelf\.restoreDefaults\(\)/);
  // v0.93.0: EditButton gone, Save/Done instead.
  assert.doesNotMatch(settings, /EditButton\(\)/);
  assert.doesNotMatch(settings, /Button\("Save"\)/); // v0.93.8: X closes, no Save
  // Plain words: what the section promises.
  assert.match(settings, /arrows to arrange the shelf/);
});

test("the Mac arrangement is its own store (v0.91.8), never the iPhone shelf", () => {
  // Through v0.91.7 the Mac kept the shipped order with
  // no arrangement UI. v0.91.8 gives it MacPersonaOrderStore
  // under the same key name on its own defaults; the
  // iPhone's PersonaShelf type and hidden list stay
  // iPhone-only.
  assert.ok(macViews.includes("MacPersonaOrderStore"));
  assert.ok(macViews.includes('"gus.persona.order"'));
  for (const mac of [macPersona, macViews, macSettings]) {
    assert.ok(!mac.includes("gus.persona.hidden"));
  }
  assert.ok(!macPersona.includes("PersonaShelf"));
  assert.ok(!macSettings.includes("PersonaShelf"));
});
