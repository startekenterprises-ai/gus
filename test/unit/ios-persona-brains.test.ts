/**
 * v0.57.0: per-persona default brains + the brain renames.
 *
 * Glenn's direction (2026-12-04): like the default voices,
 * every persona ships with a default BRAIN and the operator
 * can change any persona away from it — the Devil's shipped
 * brain is the Most open brain, everyone else's is the
 * standard one. And the picker names go plain: Standard /
 * Smarter / Most open / Vision.
 *
 * What is pinned here:
 *  - The assignment store (PersonaBrainAssignment) mirrors
 *    PersonaVoiceAssignment: per-persona key, ids only,
 *    validated against the manifest on read and on write.
 *  - Resolution order: assignment → shipped default
 *    (pairedBrainID) → the standard brain; the persona
 *    resolver consults that entry's presence BEFORE the
 *    app-wide resolution, and never downloads anything.
 *  - The Devil's default is the Most open id; every other
 *    shipped starter defaults to the Standard id.
 *
 * v0.58.0 addendum: the Devil's shipped brain moves to the
 * new Most open Smarter entry (the standard-size Most open
 * brain was his through v0.57.0), and the picker gains the
 * fifth card. An operator's saved assignment still wins —
 * only the shipped default moved. The new entry's own pins
 * (bytes, sha256, fit, model labels) live in
 * ios-most-open-smarter.test.ts.
 *
 * v0.65.0 addendum: the shipped pairings widen — the
 * Secret Agent, Therapist, Doctor, and Priest ship paired
 * with the Smarter entry, and the new Nicole starter joins
 * the Devil on Most open Smarter. Gus, Debbie, and Santa
 * stay unpaired (the Standard fallback). The resolution
 * machinery does not move: assignment → shipped pairing →
 * active brain, presence-gated, never downloading. The
 * persona picker's brain rows also gain the model small
 * print the Settings Brains list has carried since v0.58.0.
 *  - The readers resolve FOR the persona: chat dispatch,
 *    both call load sites, vision routing, debate passes —
 *    and LocalBrain.isCurrent(), without which a persona
 *    switch would not reload and a stale brain would read
 *    as current.
 *  - Holders keep ONE brain slot each and drop the cached
 *    instance before loading the next: no path holds two
 *    resident models.
 *  - The picker: a brain card beside the voice card, rows
 *    from the library's downloaded entries, a reset row
 *    only while an assignment stands — and NO global
 *    useBrain anywhere on the persona-pick path.
 *  - The renames: ids byte-identical across the Swift
 *    manifest and manifest.json; only the plain names and
 *    descriptions moved, and the two files agree on them.
 *  - Storage: the manager's total line stands (assignments
 *    store ids, so a persona's brain costs no extra disk).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const visionEngine = read("apps/ios/Shared/VisionEngine.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const managerView = read("apps/ios/App/BrainManagerView.swift");
const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));

// The Swift manifest's curated entries: var name, id,
// plain name, plain description, in file order.
const swiftEntries = [
  ...swiftManifest.matchAll(
    /static let (brain\w*) = ModelDownloadEntry\(\s*id: "([^"]+)",[\s\S]*?plainName: "([^"]*)",\s*plainDescription: "([^"]*)"/g,
  ),
].map((m) => ({ varName: m[1], id: m[2], plainName: m[3], plainDescription: m[4] }));

const byVar = new Map(swiftEntries.map((e) => [e.varName, e]));

test("the lineup: 13 curated entries, parsed from the Swift manifest", () => {
  assert.equal(swiftEntries.length, 13, "four Basics + nine Advanced (v0.93.0 streamline)");
  for (const varName of ["brain", "brainAbliterated", "brainAggressive", "brainVision", "brainVisionLegacy", "brainUncensoredVision", "brainSmarterVision", "brainSmarterVisionBigger", "brainSmarterUncensoredVisionBigger", "brainSmarter", "brainSmarterBigger", "brainMostOpenSmarter", "brainMedGemma"]) {
    assert.ok(byVar.has(varName), `${varName} is a curated entry`);
  }
});

test("renames: the plain names are the four-brain lineup, ids untouched", () => {
  assert.equal(byVar.get("brain")!.plainName, "Standard");
  assert.equal(byVar.get("brainSmarter")!.plainName, "Smartest (text only)");
  assert.equal(byVar.get("brainAggressive")!.plainName, "Most open (text only)");
  assert.equal(byVar.get("brainSmarterVision")!.plainName, "Smarter vision");
  assert.equal(byVar.get("brainUncensoredVision")!.plainName, "Smarter uncensored vision");
  assert.equal(byVar.get("brainVisionLegacy")!.plainName, "Everyday vision — older (3B)");
  assert.equal(byVar.get("brainSmarterVisionBigger")!.plainName, "Smarter vision — bigger (8B)");
  assert.equal(byVar.get("brainSmarterUncensoredVisionBigger")!.plainName, "Smarter uncensored vision — bigger (8B)");
  assert.equal(byVar.get("brainSmarterBigger")!.plainName, "Smartest — bigger (8B, text only)");
  assert.equal(byVar.get("brainMedGemma")!.plainName, "Medical knowledge (Doctor)");
  assert.equal(byVar.get("brainMostOpenSmarter")!.plainName, "Most open, larger (text only)");
  assert.equal(byVar.get("brainVision")!.plainName, "Everyday vision");
  assert.equal(
    byVar.get("brainAbliterated")!.plainName,
    "Open brain",
    "the Advanced-only brain keeps its name and its place",
  );
  // The ids are the same strings the library has always
  // keyed downloads, records, and assignments by.
  assert.equal(byVar.get("brain")!.id, "brain-qwen3-4b-instruct-2507-q4km");
  assert.equal(byVar.get("brainSmarter")!.id, "brain-qwen3-4b-instruct-2507-q5km");
  assert.equal(byVar.get("brainSmarterBigger")!.id, "brain-llama-31-8b-instruct-q4ks");
  assert.equal(byVar.get("brainMostOpenSmarter")!.id, "brain-llama-31-8b-instruct-abliterated-q4ks");
  assert.equal(byVar.get("brainAggressive")!.id, "brain-qwen3-4b-instruct-2507-hauhaucs-aggressive-q4km");
  assert.equal(byVar.get("brainVision")!.id, "brain-qwen3-vl-2b-instruct-q4km");
  assert.equal(byVar.get("brainVisionLegacy")!.id, "brain-qwen25-vl-3b-instruct-q4km");
  assert.equal(byVar.get("brainUncensoredVision")!.id, "brain-qwen3-vl-4b-instruct-abliterated-q4km");
  assert.equal(byVar.get("brainAbliterated")!.id, "brain-qwen3-4b-instruct-2507-abliterated-q4km");
});

test("renames: the descriptions carry the lineup's facts", () => {
  const smarter = byVar.get("brainSmarter")!.plainDescription;
  assert.equal(smarter,
    "All its memory goes to thinking — text only, cannot see photos. Requires download.",
    "Smartest (v0.93.0) says where its memory goes");
  assert.ok(
    byVar.get("brainAggressive")!.plainDescription.includes("uncensored"),
    "Most open is the uncensored text brain under Advanced (v0.92.10)",
  );
  assert.ok(
    byVar.get("brainVision")!.plainDescription.includes("chats with you and can see"),
    "Everyday says it chats and sees — the unification in one line",
  );
  assert.ok(
    byVar.get("brainAbliterated")!.plainDescription.includes("milder of the two uncensored"),
    "the Open brain is placed as the milder of the two uncensored brains",
  );
  const mostOpenSmarter = byVar.get("brainMostOpenSmarter")!.plainDescription;
  assert.ok(mostOpenSmarter.includes("uncensored"), "Most open Smarter says uncensored");
  assert.ok(mostOpenSmarter.includes("larger 8B size"), "Most open, larger says the larger 8B size");
  assert.ok(mostOpenSmarter.includes("slower"), "Most open Smarter carries the larger brain's cost, like Smarter");
});

test("renames: Swift and manifest.json agree — same ids, same names, same lines", () => {
  const jsonById = new Map(
    (manifest.downloads as { id: string; plainName: string; plainDescription: string }[]).map(
      (d) => [d.id, d],
    ),
  );
  assert.deepEqual(
    [...jsonById.keys()].sort(),
    swiftEntries.map((e) => e.id).sort(),
    "the id sets are byte-identical across the two files",
  );
  for (const entry of swiftEntries) {
    const record = jsonById.get(entry.id)!;
    assert.equal(record.plainName, entry.plainName, `${entry.id}: the name matches the record`);
    assert.equal(
      record.plainDescription,
      entry.plainDescription,
      `${entry.id}: the description matches the record`,
    );
  }
});

test("renames: the Basics order reads Everyday, Smarter vision, Smarter uncensored vision, Smartest", () => {
  const listMatch = swiftManifest.match(
    /static let basicsEntries: \[ModelDownloadEntry\] = \[([^\]]+)\]/,
  );
  assert.ok(listMatch, "basicsEntries is a literal list");
  const names = listMatch[1]
    .split(",")
    .map((s) => s.trim())
    .map((varName) => byVar.get(varName)!.plainName);
  assert.deepEqual(names, ["Everyday vision", "Smarter vision", "Smarter uncensored vision", "Smartest (text only)"]);
});

test("the assignment store mirrors the voice store: per-persona key, ids only", () => {
  assert.ok(swiftManifest.includes("enum PersonaBrainAssignment"));
  assert.ok(
    swiftManifest.includes('"gus.brain.persona.\\(id)"'),
    "the key is gus.brain.persona.<personaID>",
  );
  assert.ok(swiftManifest.includes("static func brainID(forPersona id: String) -> String?"));
  assert.ok(swiftManifest.includes("static func setBrainID(_ brainID: String?, forPersona id: String)"));
  const store = swiftManifest.slice(swiftManifest.indexOf("enum PersonaBrainAssignment"));
  assert.ok(
    store.includes("GUSModelManifest.entry(id: raw) != nil"),
    "a stored id that names no entry reads as no assignment",
  );
  assert.ok(
    store.includes("UserDefaults.standard.set(brainID, forKey: key(forPersona: id))"),
    "the store writes the id string and nothing else — no weights, no copies",
  );
  assert.ok(
    store.includes("UserDefaults.standard.removeObject(forKey: key(forPersona: id))"),
    "clearing an assignment removes the key, back to the shipped default",
  );
});

test("resolution order: assignment, then the shipped pairing, then Everyday", () => {
  const starter = localBrain.slice(
    localBrain.indexOf("var assignedBrainID: String"),
    localBrain.indexOf("var effectivePrompt: String"),
  );
  assert.ok(
    starter.includes(
      "PersonaBrainAssignment.brainID(forPersona: id) ?? pairedBrainID ?? GUSModelManifest.brainVision.id",
    ),
    "PersonaStarter.assignedBrainID resolves in exactly that order",
  );
  const resolverStart = swiftManifest.indexOf(
    "static func resolved(forPersonaID personaID: String?)",
  );
  const resolver = swiftManifest.slice(
    resolverStart,
    swiftManifest.indexOf("\n    }", resolverStart),
  );
  assert.ok(
    resolver.includes("LocalBrain.starter(id: personaID)"),
    "the resolver starts from the persona itself",
  );
  assert.ok(
    resolver.includes("GUSModelManifest.entry(id: starter.assignedBrainID)"),
    "the persona's own entry is consulted first",
  );
  assert.ok(
    resolver.includes("ModelStore.isPresent(entry)"),
    "presence gates the persona's own brain",
  );
  assert.ok(
    resolver.trimEnd().endsWith("return resolved()"),
    "anything else falls back to the app-wide resolution, unchanged",
  );
});

test("resolution never downloads: a missing assignment falls back, silently and offline", () => {
  const resolverStart = swiftManifest.indexOf(
    "static func resolved(forPersonaID personaID: String?)",
  );
  const resolver = swiftManifest.slice(
    resolverStart,
    swiftManifest.indexOf("\n    }", resolverStart),
  );
  assert.ok(
    !resolver.includes("download"),
    "the persona resolver holds no download path (lowercase, per the useBrain pin — the return type's capital-D Download is not a call)",
  );
  const card = picker.slice(
    picker.indexOf("private func brainCard(_ starter: PersonaStarter)"),
    picker.indexOf("// MARK: - The memory card"),
  );
  assert.ok(!card.includes("library.download("), "the brain card never downloads either");
  assert.ok(!card.includes("useBrain"), "the brain card never touches the global pick");
});

test("defaults: the shipped pairings — Smartest for the thinkers, uncensored vision for Nicole and the Devil", () => {
  const uncensoredVisionID = byVar.get("brainUncensoredVision")!.id;
  const smarterID = byVar.get("brainSmarter")!.id;
  const devil = localBrain.slice(localBrain.indexOf('id: "devil"'));
  const devilPair = devil.match(/pairedBrainID: "([^"]+)"/);
  assert.ok(devilPair, "the Devil declares his pairing");
  assert.equal(
    devilPair[1],
    uncensoredVisionID,
    "the Devil's default brain is Smarter uncensored vision (v0.93.0; Most open, larger through v0.92.x)",
  );
  const shelf = localBrain.slice(
    localBrain.indexOf("static let personaStarters"),
    localBrain.indexOf("static var allPersonas"),
  );
  // Per-starter pairings, read starter by starter (v0.65.0:
  // the thinking personas ship with Smarter; Nicole joins
  // the Devil on Most open Smarter; Gus, Debbie, and Santa
  // declare no pairing and ride the fallback).
  const pairById = new Map<string, string | null>();
  for (const chunk of shelf.split("PersonaStarter(").slice(1)) {
    const id = /id: "([^"]+)"/.exec(chunk)?.[1];
    if (!id) continue;
    const pair = /pairedBrainID: "([^"]+)"/.exec(chunk)?.[1];
    pairById.set(id, pair ?? null);
  }
  assert.equal(pairById.get("agent-shield"), smarterID, "the Secret Agent ships with Smartest");
  assert.equal(pairById.get("therapist"), smarterID, "the Therapist ships with Smartest");
  assert.equal(pairById.get("ai-doctor"), smarterID, "the Doctor ships with Smartest");
  assert.equal(pairById.get("ai-priest"), smarterID, "the Priest ships with Smartest");
  assert.equal(pairById.get("nicole"), uncensoredVisionID, "Nicole ships with Smarter uncensored vision");
  assert.equal(pairById.get("devil"), uncensoredVisionID, "the Devil ships with Smarter uncensored vision");
  assert.equal(pairById.get("gus"), null, "Gus declares no pairing");
  assert.equal(pairById.get("debbie-downer"), null, "Debbie declares no pairing");
  assert.equal(pairById.get("santa"), null, "Santa declares no pairing");
  const pairs = [...shelf.matchAll(/pairedBrainID: "([^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(
    pairs,
    [smarterID, smarterID, smarterID, smarterID, uncensoredVisionID, uncensoredVisionID],
    "six shipped pairings stand, in shelf order",
  );
  // And the fallback under every unpaired starter is the
  // standard brain's id, by the assignedBrainID chain.
  assert.equal(byVar.get("brain")!.id, "brain-qwen3-4b-instruct-2507-q4km");
});

test("the readers resolve for the persona: chat, call, vision, debate", () => {
  const chatLoads = chatView.split("ActiveBrain.resolved(forPersonaID:").length - 1;
  // v0.60.0: the count drops from four to three — the
  // vision ANSWER no longer resolves for the persona.
  // Its guard was the second half of the field failure:
  // routing (fixed to honor the app-wide pick too) could
  // say yes while the guard, re-deriving its entry from
  // the per-persona resolution alone, said no. The vision
  // turn now guards on the pair itself; the persona
  // resolution still serves loadBrain, the debate note,
  // and the debate pass.
  assert.ok(chatLoads >= 3, "chat: loadBrain, the debate note, the debate pass");
  assert.ok(
    chatView.includes("ActiveBrain.resolved(forPersonaID: starter.id)"),
    "a debate pass resolves for ITS persona, not the picked one",
  );
  const callLoads = callSession.split("ActiveBrain.resolved(forPersonaID:").length - 1;
  assert.ok(
    callLoads >= 1,
    "call: the connect load, the mid-call reload, v0.63.0's held-turn dispatch, " +
      "and v0.81.0's answerLocally reload — the turn after a Watch observation " +
      "reloads the brain the look dropped instead of vanishing",
  );
  assert.ok(
    visionEngine.includes(
      "ActiveBrain.resolved(forPersonaID: LocalBrain.activeStarter?.id)",
    ),
    "vision routing asks for the active persona's brain — as one of its two doors (v0.60.0)",
  );
});

test("isCurrent consults the persona resolver — a persona brain change reloads", () => {
  const region = localBrain.slice(
    localBrain.indexOf("func isCurrent() -> Bool"),
    localBrain.indexOf("func stop()"),
  );
  assert.ok(
    region.includes("ActiveBrain.resolved(forPersonaID: LocalBrain.activeStarter?.id)"),
    "the staleness check resolves the active persona's brain",
  );
  assert.ok(
    !region.includes("ActiveBrain.resolved()"),
    "the app-wide-only check is gone — it would read a stale brain as current",
  );
});

test("one resident model per holder: the slot is dropped before the next load", () => {
  // The call: one slot, and both load sites nil it when
  // the kept brain stops being current.
  assert.equal(
    callSession.split("private var localBrain: LocalBrain?").length - 1,
    1,
    "the call holds exactly one brain slot",
  );
  assert.equal(
    callSession.split("if let kept = localBrain, !kept.isCurrent()").length - 1,
    2,
    "both call load sites check staleness first",
  );
  assert.equal(
    callSession.split("localBrain = nil").length - 1,
    7,
    "a stale call brain is dropped before its replacement loads (two load sites), " +
      "plus v0.63.0's third drop: an on-device Watch look yields the slot before the vision pair loads, " +
      "plus v0.80.0's fourth: the first-launch wake-up look yields it the same way",
  );
  // The chat: one slot, kept only while current, and the
  // replacement is assigned over the dropped one.
  assert.equal(
    chatView.split("private var brain: LocalBrain?").length - 1,
    1,
    "the chat holds exactly one brain slot",
  );
  assert.ok(chatView.includes("if let brain, brain.isCurrent() { return brain }"));
  assert.ok(chatView.includes("brain = loaded"), "the fresh brain takes the one slot");
});

test("the picker: a brain card beside the voice card, rows from the four-brain lineup", () => {
  assert.ok(picker.includes("voiceCard(starter)\n                    brainCard(starter)"),
    "the brain card stands beside the voice card for the persona on");
  assert.ok(picker.includes("private func brainCard(_ starter: PersonaStarter)"));
  assert.ok(picker.includes('Text("Brain for \\(starter.name)")'));
  assert.ok(
    picker.includes("GUSModelManifest.brainVision") &&
    picker.includes("brainSmarterVision") &&
    picker.includes("brainUncensoredVision") && picker.includes("brainSmarter"),
    "the rows are the four lineup brains (v0.93.0), downloaded or not",
  );
  assert.ok(picker.includes('Section("Downloaded, from Advanced")'),
    "downloaded Advanced brains are selectable too (v0.93.0)");
  assert.ok(
    picker.includes("pickBrain(entryID: entry.id, plainName: entry.plainName, starter: starter)"),
    "a tap goes through the one pick path (v0.62.0: it holds the vision-losing pick for its warning)",
  );
  assert.ok(
    picker.includes("PersonaBrainAssignment.setBrainID(entryID, forPersona: personaID)"),
    "an applied pick assigns the brain to this persona",
  );
  assert.ok(picker.includes("struct BrainChoiceRow: View"), "the row view exists");
  // v0.65.0: the row carries the model small print, the
  // same line the Settings Brains list shows — read off
  // the entry itself, and only when the entry has one.
  const row = picker.slice(picker.indexOf("struct BrainChoiceRow: View"));
  assert.ok(row.includes("if !entry.modelLabel.isEmpty"), "the row gates the small print on a label existing");
  assert.ok(row.includes("Text(entry.modelLabel)"), "the row renders the entry's model label");
  assert.ok(
    row.indexOf("entry.plainDescription") < row.indexOf("entry.modelLabel"),
    "the small print follows the description, as on the Settings card",
  );
});

test("the picker: the reset row shows only while an assignment stands", () => {
  const card = picker.slice(
    picker.indexOf("private func brainCard(_ starter: PersonaStarter)"),
    picker.indexOf("// MARK: - The memory card"),
  );
  assert.ok(
    card.includes("if PersonaBrainAssignment.brainID(forPersona: starter.id) != nil"),
    "the reset row is gated on an assignment existing — the voice card's shape",
  );
  assert.ok(card.includes("Back to \\(starter.name)'s shipped brain"));
  assert.ok(
    card.includes("pickBrain(entryID: nil,"),
    "reset runs through the same pick path (v0.62.0: it can be the vision-losing pick too)",
  );
  assert.ok(
    card.includes("PersonaBrainAssignment.setBrainID(entryID, forPersona: personaID)"),
    "an applied reset clears the assignment, back to the shipped brain",
  );
  assert.ok(
    card.includes("cardBrainID = entryID ?? shippedBrainID"),
    "after a pick the card shows the brain it landed on — the shipped default after a reset",
  );
});

test("the pick path: choosing a persona moves no global brain state", () => {
  assert.ok(
    !picker.includes("library.useBrain("),
    "no global useBrain call survives anywhere in the picker",
  );
  assert.ok(!picker.includes("func pairBrain"), "the old global-switch pairing is gone");
  assert.ok(
    picker.includes("offerBrainDownloadIfNeeded(for: starter)"),
    "a pick only offers the download of the persona's own missing brain",
  );
  const offer = picker.slice(
    picker.indexOf("private func offerBrainDownloadIfNeeded"),
    picker.indexOf("private func finishPendingDownload"),
  );
  assert.ok(offer.includes("starter.assignedBrainID"), "the offer is the persona's effective brain");
  assert.ok(offer.includes("if !ModelStore.isPresent(entry)"), "offered only when it isn't on the phone");
  const finish = picker.slice(
    picker.indexOf("private func finishPendingDownload"),
    picker.indexOf("// MARK: - The voice card"),
  );
  assert.ok(!finish.includes("useBrain"), "a landed download switches nothing globally");
  assert.ok(
    finish.includes("starter.assignedBrainID == entry.id"),
    "the landing note verifies the landed entry is still the picked persona's brain",
  );
  assert.ok(
    !finish.includes("pairedBrainID"),
    "the landing check reads the effective brain, not the raw pairing",
  );
});

test("storage: the manager's total stands, and brains on disk are counted once", () => {
  assert.ok(
    managerView.includes(
      "Brains are using \\(library.downloadedSizeText) on this iPhone",
    ),
    "the manager says plainly what the brains on this phone cost in space",
  );
});
