import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.55 build 132 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.55"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.55"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.55;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 132;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.55"').length - 1, 2);
});

test("Locked personas holds Caretaker + Personal Trainer", () => {
  const settings = read("apps/ios/App/SettingsView.swift");
  assert.ok(settings.includes('title: "Locked personas"'));
  assert.ok(settings.includes("CaretakerSettingsSection()"));
  assert.ok(settings.includes("TrainerSettingsSection()"));
  const trainer = read("apps/ios/App/TrainerView.swift");
  for (const level of ['"locked"', '"permissive"', '"full"']) {
    assert.ok(trainer.includes(level), level);
  }
  // Caretaker keys untouched (migration-safe).
  const caretaker = read("apps/ios/App/CaretakerView.swift");
  assert.ok(caretaker.includes('"gus.caretaker.enabled"'));
  assert.ok(trainer.includes('"gus.trainer.enabled"'));
  assert.ok(read("apps/ios/App/RootView.swift")
    .includes("TrainerView()"));
});

test("trainer home: six buttons, no nurse/daughter", () => {
  const trainer = read("apps/ios/App/TrainerView.swift");
  for (const label of [
    "Talk with AI Personal Trainer",
    "I'm ready — daily check-in",
    "Do a workout?",
    "Show me an exercise",
    "Today's plan",
    "Call/text \\(trainerLabel)",
    "Hi, I'm your AI personal trainer.",
  ]) assert.ok(trainer.includes(label), label);
  assert.ok(!trainer.includes("Call Nurse"));
  assert.ok(!trainer.includes("Call family"));
  for (const q of ["soreness", "sleep", "energy", "pain", "ready"]) {
    assert.ok(trainer.includes(`("${q}"`), q);
  }
});

test("weekly plan defaults + board tracking honest", () => {
  const trainer = read("apps/ios/App/TrainerView.swift");
  for (const plan of ["Total body", "Back and biceps",
    "Chest and triceps", "Cardio", "Rest"]) {
    assert.ok(trainer.includes(plan), plan);
  }
  assert.ok(trainer.includes('"/post_update"'));
  assert.ok(trainer.includes("saved on this device"));
  assert.ok(trainer.includes("No board row is set up"));
});

test("top-9 exercise demos in stage, sheet and voice", () => {
  const stage = read("apps/ios/App/VRMStage/vrm-stage.js");
  const session = read("apps/ios/Shared/CallSession.swift");
  const trainer = read("apps/ios/App/TrainerView.swift");
  for (const id of ["squat", "pushUp", "sitUp", "lunge",
    "jumpingJack", "plank", "bicepCurl", "overheadPress",
    "gluteBridge"]) {
    assert.ok(stage.includes(`${id}:{dur:`), `stage ${id}`);
    assert.ok(session.includes(`action = "${id}"`), `voice ${id}`);
    assert.ok(trainer.includes(`id: "${id}"`), `catalog ${id}`);
  }
  assert.ok(trainer.includes("no dumbbell props yet"));
  // Full-body framing fits width too (half-cut fix).
  assert.ok(stage.includes("sz.x/2/(tn*n.aspect)"));
  assert.ok(!stage.includes("Math.min(sz.x,sz.y*.58)"));
});

test("workout coaching + snapshot form check honest", () => {
  const call = read("apps/ios/App/CallView.swift");
  assert.ok(call.includes("trainerWorkoutOverlay"));
  assert.ok(call.includes("snapshot check, not real-time"));
  assert.ok(call.includes("Form check (snapshot)"));
  assert.ok(call.includes("TrainerSettings.workoutStartLine"));
  const brain = read("apps/ios/Shared/LocalBrain.swift");
  assert.ok(brain.includes("motivating, encouraging"));
  assert.ok(brain.includes("not coming all the way up"));
  assert.ok(brain.includes("introduce yourself as your AI Caretaker"));
  assert.ok(brain.includes("introduce yourself as your AI personal trainer"));
});

test("caretaker check-in pill never hides End", () => {
  const call = read("apps/ios/App/CallView.swift");
  const i = call.indexOf("private var caretakerStartCheckInButton");
  const slice = call.slice(i, i + 1600);
  assert.ok(slice.includes(".padding(.bottom, 168)"));
  assert.ok(!slice.includes(".padding(.top, 96)"));
});
