/**
 * v0.59.0: per-persona Advanced generation controls
 * (temperature & friends) with restore-defaults.
 *
 * Glenn's direction (2026-12-04): like the voice and the
 * brain, how a persona ANSWERS becomes a per-persona
 * choice — the sampling knobs, under an Advanced door,
 * each with a plain sentence on what it does — and a
 * person who customized too much gets two ways back:
 * Restore defaults per persona, and one Restore all
 * settings for the whole shelf.
 *
 * What is pinned here:
 *  - The store (PersonaGenerationSettings) mirrors the
 *    assignment pattern: per-persona key
 *    gus.gen.persona.<id>, a Codable record whose fields
 *    are all optional — nil means the engine default,
 *    and an all-defaults record is never persisted.
 *  - ONLY real knobs: temperature, top-p, repeat penalty
 *    — the three sampling parameters LLM.swift 3.0.3
 *    actually takes. There is NO maxTokens field: the
 *    engine's only token count is its context window,
 *    fixed at load, so a length slider would be a lie.
 *  - The defaults record is today's behavior (temp 0.7 —
 *    GUS's standing init choice; top-p 0.95 and repeat
 *    penalty 1.2 — the engine's own init defaults), and
 *    LocalBrain loads FROM the record: no literal 0.7
 *    survives in the init, so the card's "Default"
 *    labels and the engine's behavior cannot drift.
 *  - Resolution at generation time: the init is born
 *    tuned and respond re-applies the serving persona's
 *    resolved knobs every turn, assigning only what
 *    moved; a debate pass serves its own persona's
 *    knobs. The Vision engine carries none of it, and
 *    Core mode carries none of it either (the persona
 *    context stays the plain string it has always been —
 *    generation settings for the Mac's engine would be
 *    protocol work, not an additive field).
 *  - The Advanced card: beside the brain card, behind a
 *    disclosure, one explainer per knob, a per-knob
 *    Default button, and a Restore defaults row gated on
 *    an override standing.
 *  - Restore all settings: exactly the three assignment
 *    key families swept by prefix, and the Settings
 *    confirm copy names what does NOT reset — chats,
 *    persona memories, downloaded brains, custom
 *    personas.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const visionEngine = read("apps/ios/Shared/VisionEngine.swift");
const gusClient = read("apps/ios/Shared/GUSClient.swift");
const channel = read("packages/shared/src/channel.ts");

const storeAt = localBrain.indexOf("struct PersonaGenerationSettings");
const store = localBrain.slice(
  localBrain.indexOf("/// How a persona's brain ANSWERS"),
  localBrain.indexOf("enum PersonaAssignmentRestore"),
);

test("the store: per-persona key, Codable, every field optional", () => {
  assert.ok(storeAt >= 0, "PersonaGenerationSettings lives with the brain");
  assert.ok(store.includes("struct PersonaGenerationSettings: Codable, Equatable"));
  assert.ok(
    store.includes('"gus.gen.persona.\\(id)"'),
    "the key is gus.gen.persona.<personaID> — the voice/brain key shape, third verse",
  );
  for (const field of ["var temperature: Double?", "var topP: Double?", "var repeatPenalty: Double?"]) {
    assert.ok(store.includes(field), `${field} — optional, so nil can mean the engine default`);
  }
  assert.ok(
    !store.includes("maxTokens"),
    "no maxTokens field: the engine has no per-reply length cap to store",
  );
  assert.ok(
    store.includes("UserDefaults.standard.data(forKey: key(forPersona: id))"),
    "the record is read as stored data",
  );
  assert.ok(
    store.includes("JSONDecoder().decode("),
    "and decoded as the Codable record it is",
  );
  assert.ok(
    store.includes("JSONEncoder().encode(settings)"),
    "writes encode the record — the store holds the knobs, never a second copy of anything else",
  );
});

test("nil means default: an all-defaults record is never persisted", () => {
  assert.ok(
    store.includes("temperature == nil && topP == nil && repeatPenalty == nil"),
    "isAllDefaults is exactly 'no field carries an override'",
  );
  const setter = store.slice(store.indexOf("static func setSettings"));
  assert.ok(
    setter.includes("if let settings, !settings.isAllDefaults,"),
    "the write door refuses an all-defaults record",
  );
  assert.ok(
    setter.includes("UserDefaults.standard.removeObject(forKey: key(forPersona: id))"),
    "saving all-defaults (or nil) removes the key — no record IS the all-defaults record",
  );
  assert.ok(
    store.includes("guard let id,"),
    "a nil persona id reads as no record — General and Custom answer on defaults",
  );
});

test("the defaults record is today's behavior, and the init loads from it", () => {
  assert.ok(
    store.includes("temperature: 0.7, topP: 0.95, repeatPenalty: 1.2"),
    "temp 0.7 (GUS's standing choice), top-p 0.95 and repeat penalty 1.2 (LLM.swift 3.0.3's init defaults)",
  );
  for (const resolved of ["resolvedTemperature", "resolvedTopP", "resolvedRepeatPenalty"]) {
    assert.ok(store.includes(`var ${resolved}: Double`), `${resolved} falls back per field`);
  }
  assert.ok(store.includes("temperature ?? Self.engineDefaults.temperature"));
  assert.ok(store.includes("topP ?? Self.engineDefaults.topP"));
  assert.ok(store.includes("repeatPenalty ?? Self.engineDefaults.repeatPenalty"));
  const init = localBrain.slice(
    localBrain.indexOf("init?(modelURL: URL"),
    localBrain.indexOf("private func applyGenerationSettings"),
  );
  assert.ok(!init.includes("temp: 0.7"), "the literal is gone — the record is the one spelling");
  assert.ok(init.includes("topP: Float(settings.resolvedTopP)"), "born tuned: top-p rides the load");
  assert.ok(init.includes("temp: Float(settings.resolvedTemperature)"), "born tuned: temperature rides the load");
  assert.ok(
    init.includes("repeatPenalty: Float(settings.resolvedRepeatPenalty)"),
    "born tuned: the repeat penalty rides the load",
  );
  assert.ok(
    init.includes("PersonaGenerationSettings.settings(forPersona: generationPersonaID)"),
    "the load resolves for the persona this instance serves",
  );
});

test("only real knobs: no length slider anywhere in the feature", () => {
  assert.ok(
    store.includes("maxTokenCount"),
    "the store's own note names the engine's only token count — the context window — as why there is no knob",
  );
  assert.ok(!picker.includes("maxTokens"), "the picker offers no length knob");
  assert.ok(!picker.includes("Max tokens"), "and no row by that name");
  const card = picker.slice(
    picker.indexOf("private func advancedCard(_ starter: PersonaStarter)"),
    picker.indexOf("// MARK: - The memory card"),
  );
  for (const knob of ['name: "Temperature"', 'name: "Top-p"', 'name: "Repeat penalty"']) {
    assert.ok(card.includes(knob), `${knob} — one of exactly the three the engine takes`);
  }
});

test("resolution at generation time: respond re-applies the serving persona's knobs", () => {
  const respond = localBrain.slice(
    localBrain.indexOf("func respond(to input: String"),
    localBrain.indexOf("/// The streaming closure's catch-box"),
  );
  assert.ok(
    respond.includes("applyGenerationSettings()"),
    "every answer re-resolves before it generates — a Personas-tab change lands on the next answer",
  );
  const apply = localBrain.slice(
    localBrain.indexOf("private func applyGenerationSettings()"),
    localBrain.indexOf("/// True when this instance is the brain"),
  );
  assert.ok(
    apply.includes("PersonaGenerationSettings.settings(forPersona: generationPersonaID)"),
    "resolution is for the persona this instance serves",
  );
  for (const guarded of [
    "if bot.temp != temp { bot.temp = temp }",
    "if bot.topP != topP { bot.topP = topP }",
    "if bot.repeatPenalty != repeatPenalty { bot.repeatPenalty = repeatPenalty }",
  ]) {
    assert.ok(apply.includes(guarded), `${guarded} — only a moved knob is assigned (assigning rebuilds the sampler)`);
  }
  assert.ok(
    chatView.includes("generationPersonaID: starter.id"),
    "a debate pass serves its own persona's knobs, not the picked persona's",
  );
  const starter = localBrain.slice(
    localBrain.indexOf("var generationSettings: PersonaGenerationSettings"),
    localBrain.indexOf("var effectivePrompt: String"),
  );
  assert.ok(
    starter.includes("PersonaGenerationSettings.settings(forPersona: id)"),
    "PersonaStarter.generationSettings is the picker's one read",
  );
});

test("excluded engines: Vision and Core carry no generation settings", () => {
  assert.ok(
    !visionEngine.includes("PersonaGenerationSettings"),
    "the Vision engine path is untouched — its answers are not the chat brain's",
  );
  assert.ok(
    !gusClient.includes("PersonaGenerationSettings") && !gusClient.includes("generationSettings"),
    "nothing rides to the Core: the persona context stays the plain string it has always been",
  );
  assert.ok(
    channel.includes("personaContext?: string;"),
    "the shared channel's persona context is still just a string — no protocol change",
  );
  assert.ok(!channel.includes("generationSettings"), "no generation field was added to the channel");
});

test("the Advanced card: beside the brain card, behind the disclosure, one explainer per knob", () => {
  assert.ok(
    picker.includes("voiceCard(starter)\n                    brainCard(starter)\n                    advancedCard(starter)"),
    "the Advanced card stands beside the voice and brain cards for the persona on",
  );
  const card = picker.slice(
    picker.indexOf("private func advancedCard(_ starter: PersonaStarter)"),
    picker.indexOf("// MARK: - The memory card"),
  );
  assert.ok(card.includes("DisclosureGroup(isExpanded: $advancedOpen)"),
    "the knobs sit behind the Advanced disclosure, closed by default");
  assert.ok(card.includes('Text("Advanced for \\(starter.name)")'));
  for (const explainer of [
    "more surprising and creative, but less predictable",
    "lets in rarer, less obvious words",
    "avoids saying the same words again",
  ]) {
    assert.ok(card.includes(explainer), `a plain sentence per knob: "${explainer}…"`);
  }
  for (const fallback of [
    "PersonaGenerationSettings.engineDefaults.temperature",
    "PersonaGenerationSettings.engineDefaults.topP",
    "PersonaGenerationSettings.engineDefaults.repeatPenalty",
  ]) {
    assert.ok(card.includes(fallback), `${fallback} — the card's Default labels read the record, never a view literal`);
  }
  assert.ok(
    card.includes('Text(value == nil ? "Default" : String(format: "%.2f", shown))'),
    "an untuned knob reads Default; a tuned one reads its number",
  );
  assert.ok(
    card.includes('Button("Default") { onSet(nil) }'),
    "each knob has its own way back to default",
  );
});

test("the card's restore: gated on an override, clears only this persona", () => {
  const card = picker.slice(
    picker.indexOf("private func advancedCard(_ starter: PersonaStarter)"),
    picker.indexOf("// MARK: - The memory card"),
  );
  assert.ok(
    card.includes("if !cardGenSettings.isAllDefaults"),
    "the Restore defaults row shows only while an override stands — the voice/brain reset rows' shape",
  );
  assert.ok(card.includes("Restore \\(starter.name)'s defaults"));
  assert.ok(
    card.includes("PersonaGenerationSettings.setSettings(nil, forPersona: starter.id)"),
    "restore clears this persona's record and no one else's",
  );
  assert.ok(
    card.includes("cardGenSettings = PersonaGenerationSettings()"),
    "and the card's mirror returns to all-defaults in the same beat",
  );
  for (const write of [
    "cardGenSettings.temperature = newValue",
    "cardGenSettings.topP = newValue",
    "cardGenSettings.repeatPenalty = newValue",
  ]) {
    assert.ok(card.includes(write), `${write} — a knob move lands in the mirror`);
    assert.ok(
      card.includes("PersonaGenerationSettings.setSettings(cardGenSettings, forPersona: starter.id)"),
      "and writes through to the store for this persona",
    );
  }
});

test("restore all: exactly the three assignment families, swept by prefix", () => {
  const sweep = localBrain.slice(
    localBrain.indexOf("enum PersonaAssignmentRestore"),
    localBrain.indexOf("final class LocalBrain"),
  );
  for (const prefix of ['"gus.voice.persona."', '"gus.brain.persona."', '"gus.gen.persona."']) {
    assert.ok(sweep.includes(prefix), `${prefix} is one of the swept families`);
  }
  assert.ok(
    sweep.includes("keyPrefixes.contains(where: { key.hasPrefix($0) })"),
    "a key is removed only when it carries one of the three prefixes",
  );
  assert.ok(
    sweep.includes("defaults.removeObject(forKey: key)"),
    "the sweep removes matching keys and touches nothing else",
  );
  assert.ok(
    !sweep.includes("gus.brain.personaPrompt"),
    "the persona pick itself is NOT an assignment and never matches (its key has no dot after 'persona')",
  );
  assert.ok(
    !sweep.includes("removeObject(forKey: \"gus."),
    "no direct key removal outside the prefix sweep",
  );
});

test("restore all: the Settings door and its confirm copy", () => {
  const at = settingsView.indexOf('Text("Restore all settings")');
  assert.ok(at >= 0, "the row exists in Settings");
  const region = settingsView.slice(
    settingsView.indexOf('Text("Sign out")'),
    settingsView.indexOf("AboutSection()"),
  );
  assert.ok(
    region.includes('Text("Restore all settings")'),
    "it stands after Sign out and before About — About stays the form's final section",
  );
  assert.ok(region.includes('Button(role: .destructive)'), "destructive styling, like Delete chat history");
  assert.ok(region.includes('confirmationDialog(\n                    "Restore all settings?"') ||
            region.includes('"Restore all settings?"'),
    "behind a confirmation dialog");
  assert.ok(region.includes("PersonaAssignmentRestore.restoreAll()"), "the confirm runs the sweep");
  for (const kept of ["persona memories", "downloaded brains", "your own personas"]) {
    assert.ok(region.includes(kept), `the confirm copy names what does NOT reset: ${kept}`);
  }
  assert.ok(
    region.includes("Your chats, persona memories, downloaded brains, and your own personas are not touched"),
    "the does-not-reset list is stated plainly, in one sentence",
  );
  assert.ok(
    region.includes("shipped voice, brain, and answer style"),
    "and what DOES reset is stated just as plainly",
  );
});
