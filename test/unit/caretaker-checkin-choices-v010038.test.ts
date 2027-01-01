/**
 * v0.100.39 (Glenn 2026-12-29 field iPhone): daily
 * check-in text-or-voice choice, Start check-in inside
 * Talk, bigger landscape-safe popup buttons, questions
 * read aloud with replay, follow-ups, board status.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const call = read("apps/ios/App/CallView.swift");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const session = read("apps/ios/Shared/CallSession.swift");

test("check-in style: admin ask/text/voice, patient big choice", () => {
  assert.ok(caretaker.includes("checkInModeKey"));
  assert.ok(caretaker.includes('Picker("Daily check-in style"'));
  assert.ok(caretaker.includes('Text("Ask each time").tag("ask")'));
  assert.ok(caretaker.includes('Text("Text only").tag("text")'));
  assert.ok(caretaker.includes('Text("Voice only").tag("voice")'));
  assert.ok(caretaker.includes('"Text check-in"'));
  assert.ok(caretaker.includes('"Voice check-in"'));
  assert.ok(caretaker.includes("startTextCheckIn()"));
});

test("start daily check-in inside Talk, locked bare too", () => {
  assert.ok(call.includes("let caretakerTalk: Bool"));
  assert.ok(call.includes("caretakerStartCheckInButton"));
  assert.ok(call.includes('"Start daily check-in"'));
  assert.ok(caretaker.includes("caretakerTalk: true"));
  assert.ok(call.includes("func startCaretakerCheckIn()"));
});

test("popup buttons elderly-big, landscape scroll card", () => {
  assert.ok(call.includes("minHeight: 64"));
  assert.ok(call.includes("geo.size.height * 0.72"));
  assert.ok(call.includes("maxWidth: 560"));
  assert.ok(caretaker.includes("minHeight: 76"));
});

test("questions read aloud, replay always speaks", () => {
  assert.ok(caretaker.includes("readQuestionsKey"));
  assert.ok(caretaker.includes('Toggle("Read check-in questions aloud"'));
  assert.ok(call.includes("speakCheckInQuestion"));
  assert.ok(call.includes('"Hear it again"'));
  assert.ok(session.includes("func speakCaretakerLine"));
});

test("follow-ups why/family/meds, notes board-post", () => {
  assert.ok(caretaker.includes("enum CaretakerFollowUps"));
  assert.ok(call.includes("Not feeling great because:"));
  assert.ok(call.includes("Asked to call"));
  assert.ok(call.includes("gentle reminder about your medicines"));
  assert.ok(caretaker.includes("notes: [String] = []"));
  assert.ok(call.includes("label: \"Check-in\", notes: notes"));
  assert.ok(caretaker.includes("Family sees cloud check-ins under Settings, Cloud account, Family check-ins"));
});

test("portrait home: avatar upper, compact rounded rects", () => {
  assert.ok(caretaker.includes("let portrait = geo.size.height > geo.size.width"));
  assert.ok(caretaker.includes("geo.size.height * 0.30"));
  assert.ok(caretaker.includes(".cornerRadius(18)"));
  assert.ok(caretaker.includes("no\n        // mid-word wrap") || caretaker.includes("mid-word wrap"));
});

test("version parity 0.100.46 build 116", () => {
  assert.ok(read("package.json").includes('"version": "0.100.52"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.52;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 129;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.52"').length - 1, 2);
});
