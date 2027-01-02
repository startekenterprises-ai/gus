/**
 * v0.100.39: Caretaker iPad mode pins + basics fixes (separate phone/FaceTime fields + migration, Talk with AI Caretaker rename, Call Nurse, no-scroll surface, optional PIN + failsafe).
 * Persona on both shelves, toggle reversible from
 * Settings and from inside the mode, check-in questions,
 * consent/privacy words, no auto-record/auto-answer,
 * board status shape (/post_update {id, text}), help.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const root = read("apps/ios/App/RootView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const iosBrain = read("apps/ios/Shared/LocalBrain.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const help = read("packages/panel/src/help.ts");

test("version 0.100.46 build 109 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.58"'));
  assert.ok(read("packages/shared/src/version.ts").includes('"0.100.58"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.58;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 135;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.58"').length - 1, 2);
});

test("caretaker persona on both shelves, safe prompt", () => {
  for (const src of [iosBrain, macPersona]) {
    assert.ok(src.includes('id: "caretaker"'));
    assert.ok(src.includes('name: "Caretaker"'));
    assert.ok(src.includes("never diagnosis or treatment advice"));
    assert.ok(src.includes("not an emergency service"));
    assert.ok(src.includes("call 911 or family now"));
    assert.ok(src.includes("never automatically"));
  }
});

test("mode toggle reversible: Settings home + in-mode exit + root cover", () => {
  assert.ok(settings.includes('Room(id: "caretaker", title: "Locked personas"'));
  assert.ok(settings.includes("elderly companion ipad guided access"));
  assert.ok(caretaker.includes('Toggle("Caretaker Mode (elderly companion iPad)"'));
  assert.ok(caretaker.includes("Family setup / Exit Caretaker Mode"));
  assert.ok(caretaker.includes("enabled = false"));
  assert.ok(root.includes('@AppStorage("gus.caretaker.enabled")'));
  assert.ok(root.includes("CaretakerView()"));
  // Guided Access honesty: app cannot enable it itself.
  assert.ok(caretaker.includes("GUS cannot turn Guided Access on itself"));
  assert.ok(caretaker.includes("Accessibility → Guided Access"));
});

test("caretaker surface: big buttons, locked persona, call reuse", () => {
  for (const label of ["I'm OK", "Daily check-in", "Talk with AI Caretaker", "Call Nurse",
                       "Call \\(familyLabel)", "Text \\(familyLabel)", "I need help"]) {
    assert.ok(caretaker.includes(label), label);
  }
  assert.ok(caretaker.includes('LocalBrain.starter(id: "caretaker")'));
  assert.ok(caretaker.includes("caretakerLocked: !CaretakerLock.isFullControl"));
  assert.ok(caretaker.includes("minHeight: compact ? 62 : 82"));
  // Home one full screen, no scrolling; grid + compact
  // sizing. ScrollView exists only inside check-in /
  // follow-up steps so landscape answers stay reachable.
  assert.ok(caretaker.includes("ScrollView"));
  assert.ok(caretaker.includes("GeometryReader"));
  assert.ok(caretaker.includes("LazyVGrid"));
  assert.ok(!caretaker.includes('"Talk with Caretaker"'));
  assert.ok(!help.includes("Talk with Caretaker,"));
});

test("daily check-in questions + would-like-contact flag", () => {
  for (const q of ["Did you take your medicines?", "Did you eat today?",
                   "Did you go to the bathroom?", "Did you shower or wash up?",
                   "Did you change your bandage, if you have one?",
                   "How are you feeling?",
                   "Would you like family to say hi today?"]) {
    assert.ok(caretaker.includes(q), q);
  }
  assert.ok(caretaker.includes("wouldLikeContact"));
  assert.ok(caretaker.includes("Would like family contact today."));
});

test("board status shape: local save always, post_update only when configured", () => {
  assert.ok(caretaker.includes('"/post_update"'));
  assert.ok(caretaker.includes('body: ["id": boardRowID, "text": summary]'));
  assert.ok(caretaker.includes("boardRowID > 0, BoardSettings.isConnected"));
  assert.ok(caretaker.includes("saved on this iPad"));
  assert.ok(caretaker.includes("save(checkIn)"));
});

test("consent/privacy: no auto-record, no auto-answer, delete on demand", () => {
  assert.ok(caretaker.includes("never auto-answers and never auto-records"));
  assert.ok(caretaker.includes("shared only with the family cloud account and family board you set up"));
  assert.ok(caretaker.includes("Nothing is sold"));
  assert.ok(caretaker.includes("Delete check-ins on this device"));
  assert.ok(caretaker.includes("facetime://"));
  assert.ok(caretaker.includes("sms:"));
  assert.ok(caretaker.includes("tel:911"));
  assert.ok(!caretaker.toLowerCase().includes("hipaa"));
  assert.ok(caretaker.includes("lawyer should check health-data handling"));
});

test("help entry", () => {
  assert.ok(help.includes('id: "caretaker"'));
  assert.ok(help.includes("Caretaker Mode — elderly companion iPad"));
  assert.ok(help.includes("Thirteen people live on the shelf"));
});

test("basics: separate family phone vs FaceTime fields + migration", () => {
  for (const k of ["gus.caretaker.familyPhone", "gus.caretaker.familyFaceTime",
                   "gus.caretaker.nurseName", "gus.caretaker.nursePhone",
                   "gus.caretaker.nurseFaceTime", "gus.caretaker.pinHash"]) {
    assert.ok(caretaker.includes(k), k);
  }
  assert.ok(caretaker.includes("migrateLegacyContact"));
  assert.ok(caretaker.includes('legacy.contains("@")'));
  assert.ok(caretaker.includes("Family phone number (for calls and texts)"));
  assert.ok(caretaker.includes("Family FaceTime email (optional, Apple ID)"));
  assert.ok(caretaker.includes("a FaceTime email cannot receive texts"));
  assert.ok(caretaker.includes("openCall(faceTime: familyFaceTime, phone: familyPhone"));
  assert.ok(caretaker.includes("openCall(faceTime: nurseFaceTime, phone: nursePhone"));
  assert.ok(caretaker.includes("No nurse is set up yet"));
  assert.ok(caretaker.includes("never the doctor or a real caretaker"));
});

test("basics: optional PIN hashed, gates setup+exit, 10s failsafe", () => {
  assert.ok(caretaker.includes("import CryptoKit"));
  assert.ok(caretaker.includes("SHA256.hash(data: data)"));
  assert.ok(caretaker.includes("gus.caretaker.pin.v1:"));
  assert.ok(caretaker.includes("stored hashed, never in plain text") ||
            caretaker.includes("Stored hashed, never in plain text"));
  assert.ok(caretaker.includes("setupLocked"));
  assert.ok(caretaker.includes(".disabled(setupLocked)"));
  assert.ok(caretaker.includes("CaretakerPINEntryView"));
  assert.ok(caretaker.includes("onLongPressGesture(minimumDuration: 10)"));
  assert.ok(caretaker.includes("Clear PIN and exit"));
  assert.ok(caretaker.includes("pinResetNote"));
  assert.ok(caretaker.includes("4–6 digits"));
  assert.ok(help.includes("press and hold the exit button for 10 seconds"));
  assert.ok(help.includes("Call Nurse"));
});
