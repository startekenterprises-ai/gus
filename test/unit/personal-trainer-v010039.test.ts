/**
 * v0.100.39 build 116: Personal Trainer persona — the
 * wellness pair with the Caretaker (Glenn 2026-12-30:
 * caretaker + trainer under wellness.inc; login / intake /
 * family admin next). Persona only: no locked trainer
 * kiosk. Existing avatar/voice assets, no new binary.
 * Safety pins: no diagnosis/treatment, stop on pain /
 * chest pain / dizziness, seek medical help, consent for
 * recording/notes/sharing.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const iosBrain = read("apps/ios/Shared/LocalBrain.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const help = read("packages/panel/src/help.ts");

test("version 0.100.46 build 116 parity 8/8", () => {
  assert.ok(read("package.json").includes('"version": "0.100.57"'));
  assert.ok(read("packages/shared/src/version.ts").includes('"0.100.57"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.57;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 134;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.57"').length - 1, 2);
});

test("trainer persona on both shelves, existing assets", () => {
  for (const src of [iosBrain, macPersona]) {
    assert.ok(src.includes('id: "personal-trainer"'));
    assert.ok(src.includes('name: "Personal Trainer"'));
    assert.ok(src.includes("Workouts, check-ins, and goals"));
    assert.ok(src.includes('voiceID: "am_puck"'));
    assert.ok(src.includes("Ready to move at your pace today?"));
  }
  // Existing faces only — stock boy both shelves, no new art.
  assert.ok(iosBrain.includes("pairedBrainID: nil, face: .boy)"));
  assert.ok(macPersona.includes('imageName: "DefaultAvatar"'));
  assert.ok(!macPersona.includes("DefaultAvatarBoy"));
});

test("trainer prompt: workouts, check-ins, goals, encouragement", () => {
  for (const src of [iosBrain, macPersona]) {
    for (const words of [
      "how their body feels today",
      "what goal they are working toward",
      "warm-up first",
      "form cues",
      "cool-down",
      "Check in as you go",
      "celebrate small wins",
      "never shame a missed day",
    ]) {
      assert.ok(src.includes(words), words);
    }
  }
});

test("trainer safety: no diagnosis/treatment, stop + seek help, consent", () => {
  for (const src of [iosBrain, macPersona]) {
    for (const words of [
      "never medical diagnosis or treatment",
      "not a doctor or physical therapist",
      "pain, chest pain, dizziness, or trouble breathing",
      "stop right away and seek medical help",
      "calling 911 for chest pain",
      "never push through pain",
      "only when the person allows them, never automatically",
    ]) {
      assert.ok(src.includes(words), words);
    }
  }
});

test("settings/help wellness words, honest persona-only scope", () => {
  assert.ok(settings.includes("personal trainer workout fitness exercise wellness goals check-in"));
  assert.ok(help.includes("Thirteen people live on the shelf"));
  assert.ok(help.includes("the Caretaker, the Personal Trainer, and the Recovery Companion"));
  assert.ok(help.includes("wellness pair (v0.100.39)"));
  assert.ok(help.includes("never medical diagnosis or treatment"));
  assert.ok(help.includes("stop right away and seek medical help"));
  assert.ok(help.includes("locked Personal Trainer mode"));
  assert.ok(help.includes("Google login is live (v0.100.40)"));
});
