// GUS v0.82.0 — vision modes: Look / Listen / Pin a
// task (Glenn's 2026-12-10 direction). The quality
// pick says how carefully GUS looks; the mode says
// what the looking is for. Look narrates, Listen
// grounds answers silently, Pinned steers looks and
// turns to a custom task with a spoken read-back.
// iPhone and Mac ship together (Glenn's no-drift
// ruling): the shared logic is VisionModes.swift,
// mirrored byte-for-byte between the apps because
// they share no Swift target — this test pins the
// copies equal so the mirror cannot drift silently.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const iosModes = read("apps/ios/Shared/VisionModes.swift");
const macModes = read("hosts/mac-app/Sources/GusApp/VisionModes.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");

test("the shared logic is mirrored byte-for-byte, no drift", () => {
  assert.equal(macModes, iosModes,
    "VisionModes.swift must be identical on iPhone and Mac");
});

test("four modes, persisted, Listen the default", () => {
  assert.match(iosModes, /enum VisionMode: String, CaseIterable, Identifiable/);
  assert.match(iosModes, /case look/);
  assert.match(iosModes, /case listen/);
  assert.match(iosModes, /case auto/);
  assert.match(iosModes, /case pinned/);
  assert.match(iosModes, /static let defaultsKey = "gus\.vision\.mode"/);
  assert.match(iosModes, /static let pinnedTaskKey = "gus\.vision\.pinnedTask"/);
  assert.match(iosModes, /\?\? \.listen/);
  assert.match(iosModes, /case \.look: return "Look"/);
  assert.match(iosModes, /case \.listen: return "Listen"/);
  assert.match(iosModes, /case \.auto: return "Auto"/);
  assert.match(iosModes, /case \.pinned: return "Pin a task"/);
});

test("Listen and Auto have no blanket speak; Look and Pinned speak; Pinned has a silence word", () => {
  assert.match(iosModes, /var speaksObservations: Bool \{ self == \.look \|\| self == \.pinned \}/);
  assert.match(iosModes, /reply with exactly: NOTHING/);
  // The look loop stores every observation for
  // grounding and speaks only where the mode speaks.
  assert.match(callSession, /latestWatchObservation = observed/);
  assert.match(callSession, /if self\.visionMode\.speaksObservations/);
  assert.match(callSession, /text != "NOTHING"/);
});

test("the pinned task steers looks and turns, transcript stays clean", () => {
  assert.match(callSession, /visionMode\.observationPrompt\(/);
  assert.match(callSession, /visionMode\.steeringInstruction\(/);
  assert.match(iosModes, /Pinned task: \\\(task\)\. Stay on that task/);
  // v0.86.0: the pin rides prompt composition; the
  // turn steering carries only the observation.
  assert.match(iosModes, /static func pinInstruction/);
  // Steering rides the brain's input; the recorded
  // transcript is the operator's words alone.
  assert.match(callSession, /transcript: text\)/);
  // Core calls carry the steering in persona context.
  assert.match(callSession, /let steering = visionMode\.steeringInstruction\(/);
});

test("voice pin with required spoken read-back; unpin by voice", () => {
  assert.match(iosModes, /static func pinRequest\(in text: String\) -> String\?/);
  assert.match(iosModes, /"pin a task"/);
  assert.match(iosModes, /static func readBackLine\(task: String\) -> String/);
  assert.match(iosModes, /Pinned\. I'll \\\(task\)/);
  assert.match(callSession, /VisionMode\.pinCommand\(in: text\)/);
  assert.match(callSession, /VisionMode\.readBackLine\(task: task\)/);
  assert.match(iosModes, /static func isUnpinRequest/);
});

test("the call screen: mode buttons, pin sheet, long-press to pin", () => {
  assert.match(callView, /private var visionModeRow: some View/);
  assert.match(callView, /Picker\("Vision mode"/);
  assert.match(callView, /ForEach\(VisionMode\.allCases\)/);
  assert.match(callView, /private var pinSheet: some View/);
  assert.match(callView, /ForEach\(VisionMode\.pinExamples/);
  assert.match(callView, /Label\("Pin to a watch task", systemImage: "pin\.fill"\)/);
});

test("the Mac carries the same modes, pin, and steering", () => {
  assert.match(macChat, /VisionMode\.allCases/);
  assert.match(macChat, /Pin to a watch task/);
  assert.match(macModel, /func pinVisionTask/);
  assert.match(macModel, /VisionMode\.readBackLine/);
  assert.match(macModel, /steeringInstruction\(/);
});
