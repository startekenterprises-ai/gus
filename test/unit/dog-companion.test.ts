/**
 * v0.89.0: the Dog Companion persona (Glenn's
 * 2026-12-13 direction) — quiet company for a dog
 * resting in a crate while nobody is home to let it
 * out. The field failure: pinned-task attempts still
 * produced a Therapist talking to the operator about
 * the dog ("Maybe it's time for a walk or some
 * playtime soon!").
 *
 * What is pinned here:
 *  - The persona sits on both shelves (parity test
 *    carries the roster sync) with the hard rules in
 *    its words: speak only to the dog, few words,
 *    never play/walk/outside/door/leash/ball/food/
 *    treat, never promise the person, never wake a
 *    sleeping dog, report honestly when asked.
 *  - The behavior is machinery: DogCompanion.swift is
 *    mirrored byte-for-byte iPhone/Mac (the VisionModes
 *    discipline), its canned lines carry NO trigger
 *    words, sleep's quiet interval is infinite, and
 *    distress is classified before calm.
 *  - The call wiring: crate looks ask only about the
 *    dog and are logged, never narrated; room sounds
 *    are not answered as conversation (the owner
 *    breaks through by name); the end of the session
 *    writes the owner's report to the chat.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const iosDog = read("apps/ios/Shared/DogCompanion.swift");
const macDog = read("hosts/mac-app/Sources/GusApp/DogCompanion.swift");
const iosBrain = read("apps/ios/Shared/LocalBrain.swift");
const call = read("apps/ios/Shared/CallSession.swift");

test("dog companion logic is mirrored byte-for-byte", () => {
  assert.equal(
    macDog,
    iosDog,
    "DogCompanion.swift must be identical on iPhone and Mac",
  );
});

test("the persona's words carry the hard rules", () => {
  const start = iosBrain.indexOf('id: "dog-companion"');
  assert.ok(start >= 0, "dog-companion starter missing");
  const block = iosBrain.slice(start, iosBrain.indexOf('id: "devil"', start));
  for (const rule of [
    "speak only to the",
    "never to a person",
    "long silence",
    "no play,",
    "no walk, no outside, no door, no leash, no ball, no food, no",
    "never promise the person is coming",
    "Never ask questions",
    "sleeping, say nothing at all",
    "asks for a report, give a short, honest one",
  ]) {
    assert.ok(block.includes(rule), `persona prompt must carry: ${rule}`);
  }
  assert.ok(block.includes('voiceID: "af_heart"'), "soft Heart voice");
  assert.ok(
    iosBrain.includes('return "Hi. Good dog. Rest now."'),
    "preview line is itself a dog line",
  );
});

test("canned lines carry no trigger words and no questions", () => {
  const linesBlock = iosDog.slice(
    iosDog.indexOf("static func greetingLine"),
    iosDog.indexOf("static func dogName"),
  );
  const spoken = [...linesBlock.replace(/""/g, "").matchAll(/"([^"]+)"/g)]
    .map((m) => m[1].replace(/\\\([^)]*\)/g, ""))
    .filter((l) => /[A-Za-z]{3}/.test(l));
  assert.ok(spoken.length >= 8, "the line lists are present");
  const triggers = [
    "play", "walk", "outside", "door", "leash", "ball",
    "food", "treat", "come", "soon", "home", "?",
  ];
  for (const line of spoken) {
    for (const trigger of triggers) {
      assert.ok(
        !line.toLowerCase().includes(trigger),
        `canned line "${line}" must not carry "${trigger}"`,
      );
    }
  }
});

test("sleep is never interrupted; distress classifies first", () => {
  assert.ok(
    iosDog.includes("case .sleeping, .notVisible: return .infinity"),
    "sleeping (and not-visible) quiet interval is infinite",
  );
  const classify = iosDog.slice(
    iosDog.indexOf("static func classify"),
    iosDog.indexOf("static func quietSeconds"),
  );
  assert.ok(
    classify.indexOf(".distressed") < classify.indexOf(".sleeping"),
    "distress is checked before sleep",
  );
  assert.ok(
    classify.indexOf(".sleeping") < classify.indexOf(".resting"),
    "sleep is checked before resting calm",
  );
});

test("the report claims only what the looks showed", () => {
  assert.ok(iosDog.includes("Dog Companion report"));
  assert.ok(
    iosDog.includes("No camera looks ran this session"),
    "no looks means the report says so, not an invented quiet day",
  );
  assert.ok(
    iosDog.includes("none while sleeping"),
    "the report states the sleep rule held",
  );
});

test("call wiring: looks logged not narrated, room sounds unanswered, report on hang-up", () => {
  assert.ok(
    call.includes("DogCompanion.observationPrompt"),
    "crate looks ask only about the dog",
  );
  assert.ok(
    call.includes("self.noteDogObservation(text)"),
    "observations are logged for the report",
  );
  const dogBranch = call.indexOf("if self.dogSessionActive {");
  const narrate = call.indexOf("self.speakWatchObservation(text)");
  assert.ok(
    dogBranch >= 0 && dogBranch < narrate,
    "the dog branch stands before observation narration",
  );
  assert.ok(
    call.includes('lowered.contains("gus")'),
    "the owner breaks through by addressing Gus",
  );
  assert.ok(call.includes("noteDogHeard(text)"), "room sounds are logged, not answered");
  assert.ok(
    call.includes("finishDogSession()"),
    "hang-up finishes the session with the report",
  );
  assert.ok(
    call.includes("ChatHistoryStore.shared.appendLocal(\n                direction: \"out\", text: report)"),
    "the report joins the chat record",
  );
  assert.ok(
    call.includes("DogCompanion.dogNames(fromPin: pinnedTask)"),
    "the dog's names are read from the operator's pin",
  );
});

test("v0.89.1 tune: awake cadence, nickname rotation, per-persona pin examples", () => {
  assert.ok(iosDog.includes("case .awakeCalm, .unknown: return 90"));
  assert.ok(iosDog.includes("case .resting: return 240"));
  assert.ok(iosDog.includes("static func dogNames(fromPin pin: String)"));
  assert.ok(iosDog.includes("Good doggy,"));
  const modes = read("apps/ios/Shared/VisionModes.swift");
  assert.ok(modes.includes("pinExamples(forPersonaID"));
  assert.ok(modes.includes("Fred, Freddy, Frederick"));
});

test("v0.90.4 cadence modes: demo faster than medium faster than rest, sleep silent in all", () => {
  assert.ok(iosDog.includes("enum CadenceMode: String, CaseIterable, Identifiable"));
  for (const name of ['"Demo"', '"Medium"', '"Rest / Night"']) {
    assert.ok(iosDog.includes(name), `mode named ${name}`);
  }
  assert.ok(
    iosDog.includes('static let defaultsKey = "gus.dog.cadenceMode"'),
    "the pick persists",
  );
  assert.ok(iosDog.includes("?? .medium"), "Medium is the default");
  // Interval table, sliced per mode so ordering is real.
  const table = iosDog.slice(
    iosDog.indexOf("static func quietSeconds(for state: DogState,"),
    iosDog.indexOf("/// The Medium cadence"),
  );
  const demo = table.slice(table.indexOf("case .demo:"), table.indexOf("case .medium:"));
  const medium = table.slice(table.indexOf("case .medium:"), table.indexOf("case .rest:"));
  const rest = table.slice(table.indexOf("case .rest:"));
  const awake = (block: string) =>
    Number(block.match(/case \.awakeCalm, \.unknown: return (\d+)/)?.[1]);
  assert.equal(awake(demo), 15, "demo awake ~15s — demoable while he is awake");
  assert.equal(awake(medium), 90, "medium keeps the v0.89.1 cadence");
  assert.equal(awake(rest), 480, "rest awake ~8min");
  assert.ok(awake(demo) < awake(medium) && awake(medium) < awake(rest));
  assert.ok(demo.includes("case .distressed: return 10"), "demo distressed ~10s");
  assert.ok(demo.includes("case .restless: return 12"), "demo restless ~12s");
  assert.ok(demo.includes("case .resting: return 45"), "demo resting ~45s");
  assert.ok(rest.includes("case .resting: return 720"), "rest resting ~12min");
  assert.ok(rest.includes("case .restless: return 240"), "rest restless ~4min");
  assert.ok(rest.includes("case .distressed: return 120"), "rest distressed ~2min");
  for (const block of [demo, medium, rest]) {
    assert.ok(
      block.includes("case .sleeping, .notVisible: return .infinity"),
      "sleep is silence in every mode",
    );
  }
  // Timer ticks fine enough for demo, coarse for rest.
  assert.ok(iosDog.includes("case .demo: return 5"), "demo tick 5s");
  assert.ok(iosDog.includes("case .rest: return 60"), "rest tick 60s");
});

test("v0.90.4 wiring: mode-aware timer, mid-session switch, pickers both apps", () => {
  assert.ok(call.includes("dogCadenceMode.tickSeconds"), "timer ticks at the mode's pace");
  assert.ok(
    !call.includes("30_000_000_000"),
    "the fixed 30s tick is gone — it could never land a 15s demo line",
  );
  assert.ok(call.includes("func setDogCadenceMode"), "mid-session switch door");
  assert.ok(call.includes("mode: dogCadenceMode"), "cadence check reads the mode");
  const callView = read("apps/ios/App/CallView.swift");
  assert.ok(callView.includes("dogCadenceRow"), "call bar carries the pick");
  assert.ok(
    callView.includes("ForEach(DogCompanion.CadenceMode.allCases)"),
    "three segmented choices, the vision modes' shape",
  );
  const personaViews = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
  assert.ok(personaViews.includes("dogCadenceCard"), "Mac persona block mirrors the pick");
  assert.ok(
    personaViews.includes("starter.id == DogCompanion.personaID"),
    "Mac pick shows only for the Dog Companion",
  );
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes("three cadences"), "help registry names the modes");
});
