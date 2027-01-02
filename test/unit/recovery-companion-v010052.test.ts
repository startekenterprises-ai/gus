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

test("recovery locked persona: buttons, levels, PIN, exit", () => {
  const r = read("apps/ios/App/RecoveryView.swift");
  for (const words of [
    "Talk with AI companion", "Check in now",
    "I need staff — call", "I feel unsafe",
    "Call/text", "Entertainment",
    "Staff setup / Exit Recovery Companion Mode",
    "CaretakerPINEntryView", "minimumDuration: 10",
    "gus.recovery.controlLevel", "isPermissive", "isFullControl",
  ]) assert.ok(r.includes(words), words);
  assert.ok(read("apps/ios/App/RootView.swift").includes("RecoveryView()"));
  assert.ok(read("apps/ios/App/SettingsView.swift")
    .includes("RecoverySettingsSection()"));
});

test("safety: staff now / 911, no diagnosis or med advice", () => {
  const r = read("apps/ios/App/RecoveryView.swift");
  for (const words of [
    "get staff right now", "call 911", "Chest pain, a seizure",
    "severe shaking or sweating", "hurting yourself",
    "never diagnose", "no detox or medical advice",
    "no secrets from the care team",
    "Staff may see check-ins", "no HIPAA claim",
    "needsStaffNow", "CONCERN — staff now",
  ]) assert.ok(r.includes(words), words);
  const brain = read("apps/ios/Shared/LocalBrain.swift");
  assert.ok(brain.includes('id: "recovery-companion"'));
  assert.ok(brain.includes("do not argue and do not agree"));
  assert.ok(brain.includes("Never offer reassurance that delays staff"));
});

test("check-in questions + schedule + staff-only program type", () => {
  const r = read("apps/ios/App/RecoveryView.swift");
  for (const id of ["feeling", "sleep", "ate", "meds",
    "cravings", "discomfort", "distress", "want", "safety"])
    assert.ok(r.includes(`("${id}"`), id);
  assert.ok(r.includes("medicine staff gave you"));
  assert.ok(r.includes("morning, afternoon and evening"));
  assert.ok(r.includes("Program type (staff only, never shown to patient)"));
  assert.ok(r.includes("saved on this device"));
  // Patient home never labels by diagnosis.
  assert.ok(!r.includes("schizophren"));
});

test("trainer intake + relay not regressed", () => {
  assert.ok(read("apps/ios/App/TrainerView.swift")
    .includes("Trainer intake — tell me about you"));
  assert.ok(read("packages/control-plane/src/cloud-relay.ts")
    .includes("cloud relay"));
  assert.ok(read("packages/panel/src/help.ts")
    .includes("Recovery Companion"));
});

test("mac roster uses MacPersonaStarter, never iOS PersonaStarter", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/Persona.swift");
  assert.ok(!/(^|\s)PersonaStarter\(/.test(mac));
  assert.ok(mac.includes('MacPersonaStarter(\n            id: "recovery-companion"'));
});
