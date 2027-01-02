import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.59 build 136 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.59"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.59;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 136;").length - 1, 8);
});

test("trainer intake questions + red flags + plan seed", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  for (const id of ["goal","bodyWeight","injuries","equipment",
    "daysAvailable","sessionTime","experience","redFlags","supplements"])
    assert.ok(t.includes(`("${id}"`), id);
  assert.ok(t.includes("chest pain, dizziness, or trouble breathing"));
  assert.ok(t.includes("see your doctor before training"));
  assert.ok(t.includes("seedPlan(from: saved)"));
  assert.ok(t.includes("Trainer intake — tell me about you"));
  assert.ok(t.includes("Update trainer intake"));
  assert.ok(t.includes('key: TrainerSettings.intakeKey'));
  assert.ok(t.includes("saved on this device"));
});

test("daily check-in supplements + worked out", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  assert.ok(t.includes("Did you take your supplements?"));
  assert.ok(t.includes("Did you work out today?"));
  assert.ok(t.includes('("supplements"'));
  assert.ok(t.includes('("workedOut"'));
  assert.ok(t.includes("Did you eat healthy today?"));
  assert.ok(t.includes("Strength or cardio today?"));
  assert.ok(t.includes("gusWorkoutToday"));
  assert.ok(t.includes("visibleQuestions"));
});

test("relay + locked mode not regressed", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  assert.ok(t.includes("Talk with AI Personal Trainer"));
  assert.ok(read("packages/control-plane/src/cloud-relay.ts")
    .includes("cloud relay"));
  assert.ok(read("packages/panel/src/help.ts")
    .includes("Trainer intake"));
});
