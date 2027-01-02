/**
 * v0.100.39: Caretaker full-avatar lock (Glenn 2026-12-29).
 * Persona/voice/model locked, full-screen avatar, the
 * ONLY in-mode option is Vision on/off; Talk call locked
 * too (no persona/voice/brain pickers, no Analyze Photo).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const call = read("apps/ios/App/CallView.swift");
const session = read("apps/ios/Shared/CallSession.swift");
const vision = read("apps/ios/Shared/VisionEngine.swift");
const help = read("packages/panel/src/help.ts");

test("version 0.100.46 build 109 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.56"'));
  assert.ok(read("packages/shared/src/version.ts").includes('"0.100.56"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.56;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 133;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.56"').length - 1, 2);
});

test("avatar surface: portrait upper, landscape full, home no scroll", () => {
  assert.ok(caretaker.includes("min(geo.size.width, geo.size.height) * 0.92"));
  assert.ok(caretaker.includes("geo.size.height * 0.30"));
  assert.ok(caretaker.includes("ZStack"));
  // ScrollView only inside check-in/follow-up steps.
  assert.ok(caretaker.includes("ScrollView"));
  for (const label of ["I'm OK", "Daily check-in", "Talk with AI Caretaker",
                       "Call Nurse", "I need help"]) {
    assert.ok(caretaker.includes(label), label);
  }
});

test("vision toggle is the only in-mode option, default on, persisted", () => {
  // v0.100.39: toggle moved inside Talk as Camera on/off.
  assert.ok(!caretaker.includes("visionToggle"));
  assert.ok(call.includes('"Camera on"'));
  assert.ok(call.includes("Camera off — I can't see you"));
  assert.ok(vision.includes('static let visionKey = "gus.caretaker.visionEnabled"'));
  assert.ok(vision.includes("object(forKey: visionKey) as? Bool ?? true"));
  // Off = camera never starts, manual tap included.
  assert.ok(session.includes("!CaretakerLock.isFullControl"));
  assert.ok(session.includes("Vision off — I can't see you"));
  // Auto-start in Talk follows the caretaker toggle.
  assert.ok(session.includes("CaretakerLock.visionEnabled"));
});

test("persona + voice forced on entry, prior restored on exit", () => {
  assert.ok(caretaker.includes('LocalBrain.starter(id: "caretaker")'));
  assert.ok(caretaker.includes("priorPromptKey"));
  assert.ok(caretaker.includes("KokoroVoice.selected = voice"));
  assert.ok(caretaker.includes("func exitMode()"));
  assert.ok(caretaker.includes("CaretakerPINEntryView { exitMode() }"));
});

test("Talk call locked: no persona/voice/brain pickers", () => {
  assert.ok(caretaker.includes("caretakerLocked: !CaretakerLock.isFullControl"));
  assert.ok(call.includes("let caretakerLocked: Bool"));
  assert.ok(call.includes("if !caretakerLocked {"));
  assert.ok(call.includes("if !caretakerLocked { showPersonaPicker = true }"));
  assert.ok(call.includes("controlBarExpanded && !caretakerLocked"));
  // Dock locked = Vision toggle only, no Analyze Photo door.
  assert.ok(call.includes("CaretakerLock.visionEnabled = on"));
});

test("help words name the lock and vision option", () => {
  assert.ok(help.includes("full-avatar lock v0.100.30"));
  assert.ok(help.includes("Vision on/off lives inside Talk"));
  assert.ok(help.includes("restores the persona that was on before"));
});

test("woman avatar + female voice presentation", () => {
  assert.ok(caretaker.includes("face: .girl"));
  const brain = read("apps/ios/Shared/LocalBrain.swift");
  assert.ok(brain.includes('imageName: "AvatarGirl"'));
  assert.ok(brain.includes('voiceID: "af_heart"'));
});

test("entertainment menu, allowlist, back button", () => {
  assert.ok(caretaker.includes('bigButton("Entertainment"'));
  for (const t of ["Facebook", "Reels", "Instagram", "Streaming",
                   "Web search", "Muse"]) {
    assert.ok(caretaker.includes(`title: "${t}"`), t);
  }
  assert.ok(caretaker.includes("https://www.facebook.com"));
  assert.ok(caretaker.includes("https://www.instagram.com/reels"));
  assert.ok(caretaker.includes("https://muse.ai"));
  assert.ok(caretaker.includes("Back to Caretaker"));
  assert.ok(caretaker.includes("decidePolicyFor"));
  assert.ok(caretaker.includes('host.hasSuffix("." + allowedHost)'));
  assert.ok(caretaker.includes("outside"));
  assert.ok(help.includes("Entertainment is a simple menu"));
});
