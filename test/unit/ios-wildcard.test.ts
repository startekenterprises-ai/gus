/**
 * v0.64.0: the Wildcard pins, and the Shield activity
 * no-alert rider.
 *
 * What is pinned here:
 *  - The Wildcard takes the FRONT slot of the persona
 *    picker strip (the cell General held through
 *    v0.63.x): an SF Symbol dice treatment, no face, and
 *    a tap that deals the preview card — never a pick.
 *  - General is retired: no General cell anywhere, the
 *    editor's delete fallback lands on Gus, Settings'
 *    reset door names Gus, and the launch settle
 *    (Wildcard orphan sweep, then settleDefaultPersona)
 *    lands an unsettled install on Gus.
 *  - The dice are curated: the archetype list carries
 *    the safe fictional roles and NONE of the excluded
 *    professional / authority / medical / legal roles —
 *    the exclusion is structural (the words are not in
 *    the list), not a filter over generated text.
 *  - Every composed prompt opens with the FROZEN layer,
 *    byte-identical across rolls, and the composition is
 *    frozen + ingredients + call shape.
 *  - Every roll writes its receipt at roll time
 *    (WildcardTrail, the VisionTrail pattern): rolled,
 *    then met / kept when those happen — a discarded
 *    character still leaves its line.
 *  - Keep-this-one saves through the ordinary
 *    custom-persona machinery (CustomPersonaStore
 *    .create with the roll's name, words, voice, face).
 *  - A met roll rides allPersonas while it is on, and an
 *    on-device call with a roll on opens with the roll's
 *    own greeting line through the canned-turn path.
 *  - The Shield activity feed never raises a modal for a
 *    failed fetch: no alert, a plain-words inline note,
 *    and the jobs already on screen are never cleared by
 *    a failure.
 *  - v0.67.0: the deal is presented as a slot machine
 *    settling — the face carousels through the roll's own
 *    gender-matched pool with decelerating swaps, lands
 *    on the rolled face with a bounce and one light
 *    haptic, the words reveal at the settle, and the
 *    doors stay disabled while it turns. Reduce Motion
 *    deals the card face-up at once, as v0.64.0 did. The
 *    roll itself is untouched: computed instantly, trailed
 *    at roll time — the spin is presentation only.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const wildcard = read("apps/ios/Shared/Wildcard.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const preview = read("apps/ios/App/WildcardPreviewView.swift");
const editor = read("apps/ios/App/PersonaEditorView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const gusApp = read("apps/ios/App/GUSApp.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const activity = read("apps/ios/App/ActivityView.swift");

/** The archetype list literal, sliced out of the Swift
 *  source so the exclusion pins read the list itself,
 *  not lookalike words elsewhere in the file (the frozen
 *  layer legitimately NAMES medical/legal advice while
 *  refusing it — the exclusion is about the dice). */
function archetypeNames(): string[] {
  const start = wildcard.indexOf("static let archetypes");
  assert.ok(start >= 0, "archetypes list not found in Wildcard.swift");
  const end = wildcard.indexOf("\n    ]", start);
  assert.ok(end > start, "archetypes list end not found");
  const block = wildcard.slice(start, end);
  return [...block.matchAll(/name: "([^"]+)"/g)].map((m) => m[1]);
}

test("wildcard: the front cell — dice, no face, a tap that deals the card", () => {
  const stripStart = picker.indexOf("private var strip");
  const stripEnd = picker.indexOf("private func cell(", stripStart);
  const strip = picker.slice(stripStart, stripEnd);
  const wildcardAt = strip.indexOf("wildcardCell");
  // v0.69.0: the strip's shelf cells ride PersonaShelf's
  // arranged shelf; the Wildcard still stands before them.
  const startersAt = strip.indexOf("ForEach(Array(personaShelf.visibleShelf.enumerated())");
  assert.ok(wildcardAt >= 0, "the strip carries the wildcard cell");
  assert.ok(startersAt > wildcardAt, "the wildcard cell is the FRONT cell, before the starters");
  // The treatment: an SF Symbol, the name, the blurb on
  // the accessibility label — and no portrait.
  assert.ok(picker.includes('Image(systemName: "dice.fill")'));
  assert.ok(picker.includes('Text("Wildcard")'));
  assert.ok(picker.includes("Wildcard — a new character every time, roll the dice"));
  assert.ok(!picker.includes('cell(name: "General"'), "the General cell is gone");
  // The tap deals the preview card as a sheet.
  assert.ok(picker.includes(".sheet(isPresented: $wildcardOpen)"));
  assert.ok(picker.includes("WildcardPreviewView("));
});

test("wildcard: the preview card — the roll on paper before any voice", () => {
  // Face, name, identity, archetype/quirk, voice name.
  // v0.67.0: the avatar shows the carousel's face, which
  // is the rolled face once the spin settles.
  assert.ok(preview.includes("PersonaAvatarView(face: displayFace"));
  assert.ok(preview.includes("Text(roll.name)"));
  assert.ok(preview.includes("roll.identityLine"));
  assert.ok(preview.includes("roll.archetype.name"));
  assert.ok(preview.includes("roll.quirk"));
  assert.ok(preview.includes('Text("Voice: \\(voiceName)")'));
  // The card's blurb and its three doors.
  assert.ok(preview.includes("A new character every time — roll the dice."));
  assert.ok(preview.includes('Text("Meet \\(roll.name)")'));
  assert.ok(preview.includes('Text("Roll again")'));
  assert.ok(preview.includes('Text("Keep this one")'));
  // Rolling again deals a fresh roll from the dice.
  assert.ok(preview.includes("roll = WildcardDice.roll()"));
  assert.ok(preview.includes("let dealt = WildcardDice.roll()"));
  assert.ok(preview.includes("_roll = State(initialValue: dealt)"));
});

test("wildcard: the deal spins like a slot machine settling (v0.67.0)", () => {
  // The carousel draws from the roll's own gender-matched
  // pool — the same borrow the dice made.
  assert.ok(preview.includes("PersonaFaceCatalog.choices.filter"));
  assert.ok(preview.includes("WildcardIngredients.maleFaceNames"));
  assert.ok(preview.includes("WildcardIngredients.femaleFaceNames"));
  // Decelerating swaps: the gap grows a step at a time
  // over a ~1.25-second run, then the rolled face lands.
  assert.ok(preview.includes("gap *= 1.16"), "the swaps decelerate");
  assert.ok(preview.includes("while elapsed < 1.25"), "a ~1.25s spin");
  assert.ok(preview.includes("displayFace = target"), "the spin lands on the rolled face");
  // One light haptic and a small bounce at the settle.
  assert.ok(preview.includes("UIImpactFeedbackGenerator(style: .light).impactOccurred()"));
  assert.ok(preview.includes("settleScale = 1.14"));
  assert.ok(preview.includes(".spring(response: 0.35, dampingFraction: 0.5)"));
  // The words reveal at the settle, not during the spin,
  // and the doors stay shut while the carousel turns.
  assert.ok(preview.includes(".opacity(spinning ? 0 : 1)"));
  assert.ok(preview.includes(".disabled(spinning)"));
  // The spin runs on the card's appearance and on every
  // re-roll; leaving the card stops it.
  assert.ok(preview.includes(".onAppear { startSpin() }"));
  assert.ok(preview.includes(".onDisappear { spinTask?.cancel() }"));
  const rollAgainAt = preview.indexOf('Text("Roll again")');
  const reroll = preview.slice(Math.max(0, rollAgainAt - 200), rollAgainAt);
  assert.ok(reroll.includes("roll = WildcardDice.roll()"));
  assert.ok(reroll.includes("startSpin()"), "Roll again spins the new deal");
});

test("wildcard: Reduce Motion deals the card face-up at once (v0.67.0)", () => {
  assert.ok(preview.includes("@Environment(\\.accessibilityReduceMotion) private var reduceMotion"));
  // The guard stands before any spin state is set: no
  // carousel, no bounce — the rolled face, immediately.
  const spinFn = preview.slice(preview.indexOf("private func startSpin()"));
  const guardAt = spinFn.indexOf("guard !reduceMotion else {");
  assert.ok(guardAt >= 0, "the Reduce Motion guard exists");
  const guard = spinFn.slice(guardAt, guardAt + 160);
  assert.ok(guard.includes("displayFace = roll.face"));
  assert.ok(guard.includes("spinning = false"));
  assert.ok(
    guardAt < spinFn.indexOf("spinning = true"),
    "the guard precedes the spin",
  );
});

test("general retired: the settle, the fallbacks, the launch order", () => {
  // Gus is the default: an unsettled pick settles on
  // his words at launch.
  assert.ok(localBrain.includes("static func fallBackToGus()"));
  assert.ok(localBrain.includes("static func settleDefaultPersona()"));
  assert.ok(localBrain.includes("if customPrompt == nil { fallBackToGus() }"));
  assert.ok(localBrain.includes('personaStarters.first { $0.id == "gus" }?.effectivePrompt'));
  // Launch order: a leftover roll's words are swept
  // FIRST, then the settle lands what remains on Gus.
  const sweepAt = gusApp.indexOf("WildcardSession.sweepOrphanedPick()");
  const settleAt = gusApp.indexOf("LocalBrain.settleDefaultPersona()");
  assert.ok(sweepAt >= 0 && settleAt > sweepAt, "sweep, then settle, at launch");
  // The sweep only ever touches a roll's own words —
  // the frozen layer's marker is the fingerprint.
  assert.ok(wildcard.includes("static func sweepOrphanedPick()"));
  assert.ok(wildcard.includes("Wildcard.isWildcardPrompt(prompt)"));
  // Settings' reset door names Gus now.
  assert.ok(settings.includes('Button("Use Gus instead")'));
  assert.ok(!settings.includes("Use the general assistant instead"));
  assert.ok(!settings.includes("Empty means the general assistant."));
});

test("wildcard: the dice are curated — safe roles only, exclusions structural", () => {
  const names = archetypeNames();
  assert.ok(names.length >= 10, "a real deck, not a handful");
  for (const safe of [
    "Pirate Captain", "Noir Detective", "Medieval Bard", "Space Explorer",
    "Mad Scientist", "Cowboy", "Chef", "Librarian", "Jazz Musician",
    "Lighthouse Keeper",
  ]) {
    assert.ok(names.includes(safe), `the deck carries ${safe}`);
  }
  // The panel's exclusion: no professional, authority,
  // medical, or legal role is IN the dice at all.
  for (const excluded of [
    "Doctor", "Therapist", "Priest", "Lawyer", "Attorney", "Judge",
    "Police Officer", "Soldier", "Professor", "Teacher", "Nurse",
    "Surgeon", "Dentist", "Accountant", "Banker", "Politician",
    "Therapist", "Counselor", "Clergy",
  ]) {
    assert.ok(!names.includes(excluded), `${excluded} must never be dealt`);
  }
  // The ingredient lists the roll composes from.
  assert.ok(wildcard.includes("static let quirks: [String]"));
  assert.ok(wildcard.includes("static let speechStyles: [String]"));
  assert.ok(wildcard.includes("static let maleNames: [String]"));
  assert.ok(wildcard.includes("static let femaleNames: [String]"));
});

test("wildcard: the frozen layer opens every composed prompt", () => {
  assert.ok(wildcard.includes("static let frozenLayer"));
  assert.ok(wildcard.includes("never claim real credentials, qualifications, or"));
  assert.ok(wildcard.includes("static let promptMarker"));
  assert.ok(wildcard.includes("prompt.hasPrefix(promptMarker)"));
  // Composition: frozen first, then the ingredients.
  const composeAt = wildcard.indexOf("static func composePrompt");
  const compose = wildcard.slice(composeAt, composeAt + 900);
  assert.ok(compose.includes("\\(frozenLayer)"), "the frozen layer is the prompt's first block");
  assert.ok(compose.includes("Your character: You are \\(name), \\(archetype.identity)"));
  assert.ok(compose.includes("Your quirk: \\(quirk)"));
  // The dice compose through it — no second prompt path.
  assert.ok(wildcard.includes("Wildcard.composePrompt("));
});

test("wildcard: every roll leaves its receipt, kept or not", () => {
  assert.ok(wildcard.includes("enum WildcardTrail"));
  assert.ok(wildcard.includes('"wildcard-trail.txt"'));
  // Rolled is written by the dice at roll time — before
  // any meet/keep/discard decision exists.
  assert.ok(wildcard.includes('WildcardTrail.note(roll, stage: "rolled")'));
  // The line carries the ingredients and the seed.
  assert.ok(wildcard.includes('seed \\(roll.seed) \\(stage)'));
  assert.ok(wildcard.includes("roll.archetype.name"));
  // Met and kept are noted where they happen.
  assert.ok(wildcard.includes('WildcardTrail.note(roll, stage: "met")'));
  assert.ok(picker.includes('WildcardTrail.note(roll, stage: "kept")'));
});

test("wildcard: keep saves through the custom-persona machinery", () => {
  assert.ok(picker.includes("customStore.create("));
  assert.ok(picker.includes("name: roll.name, prompt: roll.prompt"));
  assert.ok(picker.includes("voiceID: roll.voiceID"));
  assert.ok(picker.includes("faceImageName: roll.face.imageName"));
  // Meet adopts the roll into the session, then picks it.
  assert.ok(picker.includes("WildcardSession.shared.adopt(roll)"));
  assert.ok(picker.includes("choose(roll.starter)"));
});

test("wildcard: a met roll rides the shelf and opens its own calls", () => {
  // The live roll is vended into allPersonas, the
  // CustomPersonaStore pattern — runtime state, never a
  // shipped literal (the roster pins keep seven).
  assert.ok(localBrain.includes("WildcardSession.shared.currentStarters"));
  assert.ok(wildcard.includes("final class WildcardSession: ObservableObject"));
  assert.ok(wildcard.includes("static var activeRoll: WildcardRoll?"));
  // Rolls are prompt-only: the roll's brain is the
  // operator's app-wide pick at roll time.
  assert.ok(wildcard.includes("pairedBrainID: ActiveBrain.selectedID"));
  // A call with the roll on opens with the roll's own
  // greeting line, through the canned-turn path.
  assert.ok(callSession.includes("WildcardSession.activeRoll"));
  assert.ok(
    callSession.includes("speakCannedLocalTurn(transcript: nil, canned: roll.greetingLine)"),
  );
  assert.ok(wildcard.includes("var greetingLine: String"));
});

test("activity: a failed fetch is an inline note, never a modal", () => {
  assert.ok(!activity.includes(".alert("), "no alert on the activity feed");
  assert.ok(!activity.includes('alert("Couldn'), "the old modal is never constructed");
  assert.ok(!activity.includes("errorText"), "the alert's state is gone with it");
  // The note, in plain words: the fact and the
  // reassurance, set in the failure branch.
  assert.ok(
    activity.includes(
      'loadNote = "Activity can\'t be reached right now — the core isn\'t answering. Protection on this iPhone is unaffected."',
    ),
  );
  assert.ok(activity.includes("if let loadNote"), "the note renders inside the feed's list");
  // A failure never clears what is already on screen:
  // the catch writes only the note.
  const catchAt = activity.indexOf("} catch {");
  const catchBlock = activity.slice(catchAt, catchAt + 400);
  assert.ok(catchBlock.includes("loadNote ="), "the failure branch sets the note");
  assert.ok(!catchBlock.includes("jobs ="), "the failure branch never touches the jobs");
  // And a landed load clears the note again.
  assert.ok(activity.includes("loadNote = nil"));
});
