/**
 * v0.100.34 (Glenn 2026-12-29 screenshots): Locked
 * caretaker Talk bare minimum, in-call check-in
 * popups, Watch voice-call restore, no layered text.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const call = read("apps/ios/App/CallView.swift");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");

test("locked Talk is bare: full avatar, four controls only", () => {
  assert.ok(call.includes("private var caretakerBare: Bool"));
  assert.ok(call.includes("caretakerLocked && !caretakerPermissive"));
  assert.ok(call.includes("if inCall && caretakerBare"));
  assert.ok(call.includes("if !caretakerBare {\n                speakerControl"));
  assert.ok(call.includes("avatarOnly && !caretakerBare"));
  assert.ok(call.includes("if !caretakerBare && !stageThumb"));
  assert.ok(call.includes("guard !avatarOnly, !caretakerBare"));
  assert.ok(call.includes("caretakerCaptionOverlay"));
  assert.ok(call.includes("if caretakerBare { return 430 }"));
});

test("check-in popups ride Daily check-in, not plain Talk", () => {
  assert.ok(call.includes("let caretakerCheckIn: Bool"));
  assert.ok(call.includes("caretakerCheckInOverlay"));
  assert.ok(call.includes("Check-in \\(step + 1) of"));
  assert.ok(call.includes("Skip this one"));
  assert.ok(call.includes("Stop check-in"));
  assert.ok(call.includes("withCheckInVoice"));
  assert.ok(caretaker.includes("askCheckInInTalk"));
  assert.ok(caretaker.includes("callCheckIn = true"));
  assert.ok(caretaker.includes("static func record("));
  assert.ok(call.includes("CaretakerStore.record("));
});

test("watch call: fallback loader ungated, phone-call plain status", () => {
  assert.ok(!handler.includes("ActiveBrain.resolved(forPersonaID: persona?.id)"));
  assert.ok(handler.includes("quietReceipt: true"));
  assert.ok(handler.includes("phone-call-active-plain-status"));
  assert.ok(handler.includes("On a call on iPhone — captions are on your wrist"));
  assert.ok(handler.includes("exchange-start mode="));
  assert.ok(watchModel.includes("call-start reachable="));
  assert.ok(watchModel.includes("send-audio reachable="));
});

test("watch single solid status card, no layered text", () => {
  assert.ok(watchView.includes("!model.phoneCallActive,\n               model.callActive || model.errorLine != nil"));
  assert.ok(watchView.includes("Color.black.opacity(0.94)"));
  assert.ok(watchView.includes(".lineLimit(3)"));
});

test("version parity 0.100.34 build 111", () => {
  assert.ok(read("package.json").includes('"version": "0.100.34"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.34;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 111;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.34"').length - 1, 2);
});

test("watch handler key has no undefined entry (archive fix .34)", () => {
  assert.ok(!handler.includes("\\(entry.id)"));
  assert.ok(handler.includes("brainKey = key"));
});
