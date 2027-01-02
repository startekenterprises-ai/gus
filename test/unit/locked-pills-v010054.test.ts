import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.56 build 133 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.56"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.56;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 133;").length - 1, 8);
});

test("in-call pills: trainer + recovery, guided verbally", () => {
  const c = read("apps/ios/App/CallView.swift");
  for (const w of ["trainerInCallPills", "recoveryInCallPills",
    'startGuidedFlow("trainerIntake")',
    'startGuidedFlow("trainerCheckIn")',
    'startGuidedFlow("recoveryCheckIn")',
    "speakGuidedQuestion", "guidedFlowOverlay",
    "I'll walk you through it", "recoveryTalk: Bool",
    "Do it with me — count a rep", "workoutRepCount",
    "avatar does the exercise with you"])
    assert.ok(c.includes(w), w);
  assert.ok(read("apps/ios/App/RecoveryView.swift")
    .includes("recoveryTalk: true"));
  // Caretaker existing in-call check-in kept.
  assert.ok(c.includes("caretakerStartCheckInButton"));
});

test("safety pills never toggleable", () => {
  const c = read("apps/ios/App/CallView.swift");
  assert.ok(c.includes("Safety pills: never toggleable off"));
  assert.ok(c.includes('inCallPill("I feel unsafe"'));
  assert.ok(c.includes('inCallPill("I need staff"'));
  const r = read("apps/ios/App/RecoveryView.swift");
  assert.ok(!r.includes('buttonEnabled("unsafe")'));
  assert.ok(!r.includes('buttonEnabled("staff")'));
  assert.ok(r.includes("can never be hidden"));
});

test("admin toggles parity respected home + pills", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  for (const id of ["talk", "checkin", "workout", "exercises",
    "plan", "intake", "trainerContact"])
    assert.ok(t.includes(`buttonEnabled("${id}")`), id);
  for (const w of ["Show Talk button", "Show daily check-in button",
    "Show Do a workout button", "Show trainer intake button"])
    assert.ok(t.includes(w), w);
  const r = read("apps/ios/App/RecoveryView.swift");
  assert.ok(r.includes('buttonEnabled("talk")'));
  assert.ok(r.includes('buttonEnabled("checkin")'));
  const c = read("apps/ios/App/CallView.swift");
  assert.ok(c.includes('TrainerSettings.buttonEnabled("intake")'));
  assert.ok(c.includes('RecoverySettings.buttonEnabled("checkin")'));
});

test("settings locked personas collapsed pull-downs", () => {
  const s = read("apps/ios/App/SettingsView.swift");
  assert.ok(s.includes("expandedLockedPersona"));
  assert.ok(s.includes("lockedPersonaBinding"));
  assert.equal(s.split("DisclosureGroup(isExpanded: lockedPersonaBinding").length - 1, 3);
  assert.ok(s.includes("One opens at a time"));
});
