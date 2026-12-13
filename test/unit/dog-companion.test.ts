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
