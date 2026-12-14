/**
 * v0.71.0: the Wildcard Mac port pins.
 *
 * What is pinned here:
 *  - The data parity: the Mac dice (hosts/mac-app
 *    Wildcard.swift) carry the SAME ingredient lists as
 *    the iPhone's (apps/ios/Shared/Wildcard.swift) —
 *    archetypes (names, identities, greetings), quirks,
 *    speech styles, name pools, gendered face pools —
 *    compared whole, so a seed dealt on either device
 *    means the same character on both. The exclusions
 *    stay structural on the Mac too: no professional /
 *    authority / medical / legal role is in the deck.
 *  - The frozen layer and the composition are the same
 *    words in both apps, and the dice arithmetic is the
 *    same SplitMix64, constant for constant.
 *  - The face catalog parity: the Mac's borrow table is
 *    keyed by the iPhone catalog's names and carries the
 *    same crop windows, over the Mac's own portrait
 *    names (DefaultAvatar / DefaultAvatarGirl /
 *    Persona*), in the iPhone catalog's choice order.
 *  - The mechanism: every roll trails its receipt at
 *    roll time (rolled / met / kept, the state-dir
 *    trail), the live roll and kept rolls resolve
 *    through MacPersona.allStarters, the launch sweep
 *    clears a leftover roll's pick before the pick
 *    loads, and keep saves through the created-persona
 *    store under the same defaults key the iPhone uses.
 *  - The surfaces: the Wildcard cell is pinned at the
 *    strip's front (before General and the shelf), its
 *    tap deals the preview card as a sheet, the card
 *    carries the iPhone's copy and doors, and the deal
 *    spins with the same decelerating settle (Reduce
 *    Motion dealt face-up at once).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const ios = read("apps/ios/Shared/Wildcard.swift");
const iosBrain = read("apps/ios/Shared/LocalBrain.swift");
const iosCustom = read("apps/ios/Shared/CustomPersonas.swift");
const mac = read("hosts/mac-app/Sources/GusApp/Wildcard.swift");
const macPreview = read("hosts/mac-app/Sources/GusApp/WildcardPreviewView.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const macViews = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");

/** Whitespace-normalized text of a Swift multiline
 * literal's contents — the words, comparable across
 * files that indent differently (the roster parity
 * test's helper, same discipline). */
function normalizeLiteral(raw: string): string {
  return raw.replace(/\\\n/g, " ").replace(/\s+/g, " ").trim();
}

/** The string list literal after a marker, sliced out of
 * a Swift source: from the marker to the array's closing
 * bracket at four-space indent. */
function stringList(source: string, marker: string): string[] {
  const start = source.indexOf(marker);
  assert.ok(start >= 0, `list not found: ${marker}`);
  const end = source.indexOf("\n    ]", start);
  assert.ok(end > start, `list end not found: ${marker}`);
  return [...source.slice(start, end).matchAll(/"([^"]*)"/g)].map((m) => m[1]);
}

/** The archetype triples of a Wildcard source, in deck
 * order: name, identity phrase, greeting template. */
function archetypes(source: string): [string, string, string][] {
  const start = source.indexOf("static let archetypes");
  assert.ok(start >= 0, "archetypes list not found");
  const end = source.indexOf("\n    ]", start);
  assert.ok(end > start, "archetypes list end not found");
  const block = source.slice(start, end);
  return [...block.matchAll(/name: "([^"]+)",\s*identity: "([^"]+)",\s*greeting: "([^"]+)"/g)].map(
    (m) => [m[1], m[2], m[3]] as [string, string, string],
  );
}

test("data parity: the Mac deck is the iPhone's deck, entry for entry", () => {
  const iosDeck = archetypes(ios);
  const macDeck = archetypes(mac);
  assert.equal(macDeck.length, 12, "twelve archetypes");
  assert.deepEqual(macDeck, iosDeck);
  assert.deepEqual(stringList(mac, "static let quirks"), stringList(ios, "static let quirks"));
  assert.equal(stringList(mac, "static let quirks").length, 12, "twelve quirks");
  assert.deepEqual(
    stringList(mac, "static let speechStyles"),
    stringList(ios, "static let speechStyles"),
  );
  assert.equal(stringList(mac, "static let speechStyles").length, 10, "ten speech styles");
  assert.deepEqual(stringList(mac, "static let maleNames"), stringList(ios, "static let maleNames"));
  assert.deepEqual(
    stringList(mac, "static let femaleNames"),
    stringList(ios, "static let femaleNames"),
  );
  // The gendered face pools: the same catalog names in
  // both apps (order inside a Set literal is not
  // meaningful — compare sorted).
  const sorted = (xs: string[]) => [...xs].sort();
  assert.deepEqual(
    sorted(stringList(mac, "static let maleFaceNames")),
    sorted(stringList(ios, "static let maleFaceNames")),
  );
  assert.deepEqual(
    sorted(stringList(mac, "static let femaleFaceNames")),
    sorted(stringList(ios, "static let femaleFaceNames")),
  );
});

test("data parity: the exclusions stay structural on the Mac", () => {
  const names = archetypes(mac).map(([name]) => name);
  for (const excluded of [
    "Doctor", "Therapist", "Priest", "Lawyer", "Attorney", "Judge",
    "Police Officer", "Soldier", "Professor", "Teacher", "Nurse",
    "Surgeon", "Dentist", "Accountant", "Banker", "Politician",
    "Counselor", "Clergy",
  ]) {
    assert.ok(!names.includes(excluded), `${excluded} must never be dealt`);
  }
});

test("data parity: the frozen layer and marker are the same words", () => {
  const literal = (source: string) => {
    const m = source.match(/static let frozenLayer = """([\s\S]*?)"""/);
    assert.ok(m, "frozenLayer literal not found");
    return normalizeLiteral(m[1]);
  };
  assert.equal(literal(mac), literal(ios));
  assert.ok(mac.includes("static let promptMarker"));
  assert.ok(
    mac.includes(
      'promptMarker = "You are playing a fictional character in a light-hearted voice-chat game."',
    ),
  );
  assert.ok(mac.includes("prompt.hasPrefix(promptMarker)"));
});

test("data parity: the composition is frozen + ingredients + call shape", () => {
  const composeAt = mac.indexOf("static func composePrompt");
  assert.ok(composeAt >= 0);
  const compose = mac.slice(composeAt, composeAt + 900);
  assert.ok(compose.includes("\\(frozenLayer)"), "the frozen layer is the prompt's first block");
  assert.ok(compose.includes("Your character: You are \\(name), \\(archetype.identity)"));
  assert.ok(compose.includes("Your quirk: \\(quirk)"));
  assert.ok(compose.includes("How you talk: \\(speechStyle)"));
  assert.ok(mac.includes("MacWildcard.composePrompt("), "the dice compose through it");
});

test("data parity: the face catalog — same windows, Mac portrait names, iPhone order", () => {
  // The iPhone's catalog choices: the stock pair, then
  // the starters' faces in roster order, deduped.
  const iosFaces = new Map<string, [string, string, string]>();
  const iosOrder: string[] = [];
  for (const m of iosBrain.matchAll(
    /imageName: "([^"]+)",\s*cropOriginX: ([\d.]+), cropOriginY: ([\d.]+), cropSide: ([\d.]+)/g,
  )) {
    if (!iosFaces.has(m[1])) {
      iosFaces.set(m[1], [m[2], m[3], m[4]]);
      iosOrder.push(m[1]);
    }
  }
  const macChoices = [
    ...mac.matchAll(
      /catalogName: "([^"]+)",\s*face: MacPersonaFace\(\s*imageName: "([^"]+)",\s*cropOriginX: ([\d.]+), cropOriginY: ([\d.]+), cropSide: ([\d.]+)\)/g,
    ),
  ].map((m) => ({ catalog: m[1], image: m[2], crop: [m[3], m[4], m[5]] }));
  assert.deepEqual(macChoices.map((c) => c.catalog), iosOrder);
  for (const choice of macChoices) {
    assert.deepEqual(choice.crop, iosFaces.get(choice.catalog), `${choice.catalog} window`);
    // The Mac portrait that wears the same art: the
    // stock pair are the bundled defaults; every other
    // catalog name maps to its Persona* master.
    const expected =
      choice.catalog === "Avatar"
        ? "DefaultAvatar"
        : choice.catalog === "AvatarGirl"
          ? "DefaultAvatarGirl"
          : "Persona" + choice.catalog.slice("Avatar".length);
    assert.equal(choice.image, expected, `${choice.catalog} wears ${expected}`);
  }
});

test("the dice: same SplitMix64, same gender-matched draws", () => {
  for (const constant of ["0x9E3779B97F4A7C15", "0xBF58476D1CE4E5B9", "0x94D049BB133111EB"]) {
    assert.ok(mac.includes(constant), `SplitMix64 constant ${constant}`);
    assert.ok(ios.includes(constant), `iPhone SplitMix64 constant ${constant}`);
  }
  assert.ok(mac.includes("struct MacSplitMix64: RandomNumberGenerator"));
  assert.ok(mac.includes("MacSplitMix64(seed: seed)"));
  // The voice draw is gender-filtered over the shared
  // catalog, with the same fallbacks as the iPhone's.
  assert.ok(mac.includes("MacKokoroVoices.all.filter"));
  assert.ok(mac.includes('$0.id.hasPrefix("af") || $0.id.hasPrefix("bf")'));
  assert.ok(mac.includes('$0.id.hasPrefix("am") || $0.id.hasPrefix("bm")'));
  assert.ok(mac.includes('gender == .female ? "af_heart" : "am_michael"'));
  // The face draw is gender-filtered over the catalog
  // mirror, with the stock pair as fallbacks.
  assert.ok(mac.includes("MacWildcardFaces.choices.filter"));
  assert.ok(mac.includes("MacWildcardFaces.girl"));
  assert.ok(mac.includes("MacWildcardFaces.boy"));
  // The roll's id and starter shape.
  assert.ok(mac.includes('var id: String { "wildcard-\\(seed)" }'));
  assert.ok(mac.includes("blurb: identityLine"));
  assert.ok(mac.includes('previewLine: "Hi, I\'m \\(name). This is my voice."'));
});

test("the trail: every roll leaves its receipt, kept or not", () => {
  assert.ok(mac.includes("enum MacWildcardTrail"));
  assert.ok(mac.includes('"/.gus/state/wildcard-trail.txt"'));
  // Rolled is written by the dice at roll time — before
  // any meet/keep/discard decision exists.
  assert.ok(mac.includes('MacWildcardTrail.note(roll, stage: "rolled")'));
  // The line carries the ingredients and the seed.
  assert.ok(mac.includes('seed \\(roll.seed) \\(stage)'));
  assert.ok(mac.includes("roll.archetype.name"));
  // Met is noted at adoption; kept where the keep lands.
  assert.ok(mac.includes('MacWildcardTrail.note(roll, stage: "met")'));
  assert.ok(macViews.includes('MacWildcardTrail.note(roll, stage: "kept")'));
});

test("resolution: the live roll and kept rolls ride MacPersona.allStarters", () => {
  const poolAt = macPersona.indexOf("static var allStarters");
  assert.ok(poolAt >= 0);
  const pool = macPersona.slice(poolAt, poolAt + 400);
  assert.ok(pool.includes("personaStarters"));
  assert.ok(pool.includes("MacCustomPersonaStore.shared.starters"));
  assert.ok(pool.includes("MacWildcardSession.shared.currentStarters"));
  const activeAt = macPersona.indexOf("static func activeStarter");
  const active = macPersona.slice(activeAt, activeAt + 300);
  assert.ok(active.includes("allStarters.first"), "the pick resolves across the whole pool");
  assert.ok(mac.includes("final class MacWildcardSession: ObservableObject"));
  assert.ok(mac.includes("var currentStarters: [MacPersonaStarter]"));
});

test("launch hygiene: the sweep runs before the pick loads", () => {
  assert.ok(mac.includes("static func sweepOrphanedPick()"));
  assert.ok(mac.includes("MacWildcard.isWildcardPrompt(prompt)"));
  assert.ok(mac.includes("MacPersona.savedPrompt = nil"));
  const sweepAt = macModel.indexOf("MacWildcardSession.sweepOrphanedPick()");
  const loadAt = macModel.indexOf("loadIdentity()");
  assert.ok(sweepAt >= 0 && loadAt > sweepAt, "sweep, then load, at launch");
});

test("keep: saves through the created-persona store, same key as the iPhone's", () => {
  assert.ok(mac.includes('static let defaultsKey = "gus.personas.custom"'));
  assert.ok(iosCustom.includes('static let defaultsKey = "gus.personas.custom"'));
  assert.ok(mac.includes("final class MacCustomPersonaStore: ObservableObject"));
  assert.ok(
    mac.includes("func create(name: String, prompt: String, voiceID: String,"),
  );
  assert.ok(mac.includes('"custom-" + UUID().uuidString.lowercased()'));
  assert.ok(mac.includes('blurb: "Your own persona."'));
  // A delete takes the persona's own state with it —
  // the store carries the iPhone's full write shape.
  assert.ok(mac.includes("MacPersonaMemoryStore.shared.removeAll(for: id)"));
  assert.ok(mac.includes("MacPersonaVoiceAssignment.setVoiceID(nil, forPersona: id)"));
});

test("the strip: Wildcard pinned at the front, kept rolls on the shelf", () => {
  const stripAt = macViews.indexOf("struct PersonaStripView");
  assert.ok(stripAt >= 0);
  const strip = macViews.slice(stripAt, macViews.indexOf("struct PersonaBlockView"));
  const wildcardAt = strip.indexOf("wildcardCell");
  const generalAt = strip.indexOf("generalCell");
  const startersAt = strip.indexOf("ForEach(orderStore.ordered(");
  assert.ok(wildcardAt >= 0, "the strip carries the wildcard cell");
  assert.ok(generalAt > wildcardAt, "the Wildcard stands before General");
  assert.ok(startersAt > generalAt, "the shelf follows");
  assert.ok(strip.includes("MacPersona.personaStarters + customStore.starters"), "kept rolls ride the arranged shelf (v0.91.8)");
  // The treatment: an SF Symbol, the name, the blurb on
  // the help — and no portrait.
  assert.ok(macViews.includes('Image(systemName: "dice.fill")'));
  assert.ok(macViews.includes('name: "Wildcard",'));
  assert.ok(macViews.includes("Wildcard — a new character every time, roll the dice."));
  // Ringed while a roll is the persona on.
  assert.ok(macViews.includes('model.activePersona?.id.hasPrefix("wildcard-") == true'));
  // The tap deals the preview card as a sheet, and the
  // strip owns the consequences, as the iPhone picker does.
  assert.ok(macViews.includes(".sheet(isPresented: $wildcardOpen)"));
  assert.ok(macViews.includes("MacWildcardPreviewView("));
  assert.ok(macViews.includes("MacWildcardSession.shared.adopt(roll)"));
  assert.ok(macViews.includes("model.pickPersona(roll.starter)"));
  assert.ok(macViews.includes("customStore.create("));
  assert.ok(macViews.includes("name: roll.name, prompt: roll.prompt"));
  assert.ok(macViews.includes("voiceID: roll.voiceID"));
  assert.ok(macViews.includes("faceImageName: roll.face.imageName"));
  assert.ok(macViews.includes("MacWildcardSession.shared.clear()"));
});

test("the preview card: the roll on paper before any voice", () => {
  assert.ok(macPreview.includes("MacFaceAvatarView(face: displayFace"));
  assert.ok(macPreview.includes("Text(roll.name)"));
  assert.ok(macPreview.includes("roll.identityLine"));
  assert.ok(macPreview.includes("roll.archetype.name"));
  assert.ok(macPreview.includes("roll.quirk"));
  assert.ok(macPreview.includes('Text("Voice: \\(voiceName)")'));
  assert.ok(macPreview.includes("MacKokoroVoices.displayName(for: roll.voiceID)"));
  // The card's blurb and its three doors, the iPhone's copy.
  assert.ok(macPreview.includes("A new character every time — roll the dice."));
  assert.ok(macPreview.includes('Text("Meet \\(roll.name)")'));
  assert.ok(macPreview.includes('Text("Roll again")'));
  assert.ok(macPreview.includes('Text("Keep this one")'));
  assert.ok(macPreview.includes('Button("Not now")'));
  // Rolling again deals a fresh roll from the dice.
  assert.ok(macPreview.includes("roll = MacWildcardDice.roll()"));
  assert.ok(macPreview.includes("let dealt = MacWildcardDice.roll()"));
  assert.ok(macPreview.includes("_roll = State(initialValue: dealt)"));
  // The footer names this Mac as the trail's home.
  assert.ok(macPreview.includes("on this Mac, kept or not."));
});

test("the deal spins like a slot machine settling, Mac edition", () => {
  // The carousel draws from the roll's own gender-matched
  // pool — the same borrow the dice made.
  assert.ok(macPreview.includes("MacWildcardFaces.choices.filter"));
  assert.ok(macPreview.includes("MacWildcardIngredients.maleFaceNames"));
  assert.ok(macPreview.includes("MacWildcardIngredients.femaleFaceNames"));
  // Decelerating swaps over a ~1.25-second run, landing
  // on the rolled face with a bounce and one haptic tap.
  assert.ok(macPreview.includes("gap *= 1.16"), "the swaps decelerate");
  assert.ok(macPreview.includes("while elapsed < 1.25"), "a ~1.25s spin");
  assert.ok(macPreview.includes("displayFace = target"), "the spin lands on the rolled face");
  assert.ok(macPreview.includes("NSHapticFeedbackManager.defaultPerformer.perform"));
  assert.ok(macPreview.includes("settleScale = 1.14"));
  assert.ok(macPreview.includes(".spring(response: 0.35, dampingFraction: 0.5)"));
  // The words reveal at the settle, and the doors stay
  // shut while the carousel turns.
  assert.ok(macPreview.includes(".opacity(spinning ? 0 : 1)"));
  assert.ok(macPreview.includes(".disabled(spinning)"));
  assert.ok(macPreview.includes(".onAppear { startSpin() }"));
  assert.ok(macPreview.includes(".onDisappear { spinTask?.cancel() }"));
  const rollAgainAt = macPreview.indexOf('Text("Roll again")');
  const reroll = macPreview.slice(Math.max(0, rollAgainAt - 200), rollAgainAt);
  assert.ok(reroll.includes("roll = MacWildcardDice.roll()"));
  assert.ok(reroll.includes("startSpin()"), "Roll again spins the new deal");
});

test("Reduce Motion deals the card face-up at once", () => {
  const spinFn = macPreview.slice(macPreview.indexOf("private func startSpin()"));
  const guardAt = spinFn.indexOf(
    "guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {",
  );
  assert.ok(guardAt >= 0, "the Reduce Motion guard exists");
  const guard = spinFn.slice(guardAt, guardAt + 200);
  assert.ok(guard.includes("displayFace = roll.face"));
  assert.ok(guard.includes("spinning = false"));
  assert.ok(guardAt < spinFn.indexOf("spinning = true"), "the guard precedes the spin");
});

test("no shelf arrangement leaks into the Mac Wildcard surfaces", () => {
  for (const surface of [mac, macPreview]) {
    assert.ok(!surface.includes("PersonaShelf"));
    assert.ok(!surface.includes("gus.persona.order"));
    assert.ok(!surface.includes("gus.persona.hidden"));
  }
});
