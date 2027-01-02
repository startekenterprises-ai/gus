import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.58 build 135 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.58"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.58;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 135;").length - 1, 8);
});

test("coaching style choice: settings, intake, home + workout toggles", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  for (const w of ["gus.trainer.coachingStyle",
    "gus.trainer.coachingStyleLocked", "Pat on the back",
    "Kick in the butt", "coachingStylePicker",
    "Admin locks coaching style", "applyIntakeStyle",
    "How should I coach you"])
    assert.ok(t.includes(w), w);
  // Intake asks it; home and workout choice show the toggle.
  assert.ok(t.includes('("coachingStyle",'));
  assert.equal(t.split("coachingStylePicker(compact: compact)").length - 1, 2);
  const c = read("apps/ios/App/CallView.swift");
  assert.ok(c.includes('Button("Pat on the back")'));
  assert.ok(c.includes('Button("Kick in the butt")'));
  assert.ok(c.includes("applyIntakeStyle"));
});

test("style drives encouragement, rep cheers, prompts, persona tone", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  for (const w of ["kickEncouragement", "encouragementLine",
    "repCheer", "workoutStartLine", "workoutFinishLine",
    "checkInDoneLine", "missing-person report"])
    assert.ok(t.includes(w), w);
  const c = read("apps/ios/App/CallView.swift");
  for (const w of ["TrainerSettings.encouragementLine",
    "TrainerSettings.repCheer(workoutRepCount)",
    "TrainerSettings.restLine",
    "TrainerSettings.workoutFinishLine"])
    assert.ok(c.includes(w), w);
  const b = read("apps/ios/Shared/LocalBrain.swift");
  assert.ok(b.includes("Kick in the butt. Coach with tough love"));
  assert.ok(b.includes("Pat on the back. Coach warm"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/Persona.swift")
    .includes("pat on the back (warm encouragement) or a kick in the butt"));
});

test("kick style never abusive; safety stops unchanged", () => {
  const t = read("apps/ios/App/TrainerView.swift");
  assert.ok(t.includes("never abusive"));
  assert.ok(t.includes("safety stops are identical in both styles"));
  assert.ok(t.includes("call 911 for anything urgent"));
  const b = read("apps/ios/Shared/LocalBrain.swift");
  assert.ok(b.includes("Never insult, shame, or mock their body"));
  assert.ok(b.includes("never push through pain"));
  // Admin lock hides trainee toggles; lock wins over intake.
  assert.ok(t.includes("guard !coachingStyleLocked"));
  assert.ok(t.includes("set by your trainer"));
});
