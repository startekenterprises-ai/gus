/**
 * v0.100.38 field fixes (Glenn screenshots 2026-12-29):
 * brain label truth, avatar fit, persona faces,
 * Watch voice timeouts/breadcrumbs.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const chat = read("apps/ios/App/ChatView.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const brain = read("apps/ios/Shared/LocalBrain.swift");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const call = read("apps/ios/App/CallView.swift");

test("chat header shows Running now truth, next labeled", () => {
  assert.ok(chat.includes("Text(ActiveBrain.runningNowLine)"));
  assert.ok(!chat.includes("entry.plainName"));
});

test("persona faces follow persona, custom avatar Gus only", () => {
  const ther = brain.slice(brain.indexOf('id: "therapist"'), brain.indexOf('id: "ai-doctor"'));
  const doc = brain.slice(brain.indexOf('id: "ai-doctor"'), brain.indexOf('id: "ai-priest"'));
  assert.ok(ther.includes('imageName: "AvatarDoctor"')); // v0.65 intentional presentation
  assert.ok(doc.includes('imageName: "AvatarTherapist"'));
  assert.ok(picker.includes('LocalBrain.activeStarter?.id == "gus"'));
  assert.ok(!picker.includes("if selected && customAvatar.isActive"));
  assert.ok(call.includes('LocalBrain.activeStarter?.id == "gus"'));
  const care = brain.slice(brain.indexOf('id: "caretaker"'));
  assert.ok(care.includes("face: .girl"));
});

test("avatar fit: thumbnail upper, watch fit, caretaker fit", () => {
  assert.ok(picker.includes('framing: "upper"'));
  assert.ok(!picker.includes('framing: "head"'));
  assert.ok(watchView.includes("aspectRatio(contentMode: .fit)"));
  assert.ok(watchView.slice(watchView.indexOf("private var avatar"), watchView.indexOf("private var buttons")).includes("aspectRatio(contentMode: .fit)"));
  assert.ok(watchView.includes("geo.size.height * 0.92")); // .36 fill width
  assert.ok(caretaker.includes("min(geo.size.width, geo.size.height) * 0.92"));
  // Approved watch controls untouched.
  assert.ok(watchView.includes("onTapGesture(count: 2)"));
});

test("watch voice fails loud under 30s with breadcrumbs", () => {
  assert.ok(watchModel.includes("armThinkingTimeout"));
  assert.ok(watchModel.includes("withTimeInterval: 25"));
  assert.ok(watchModel.includes("No reply from your iPhone in 25 seconds"));
  assert.ok(watchModel.includes("gus.watch.exchangeBreadcrumb"));
  assert.ok(handler.includes("transcribe-timeout-15s"));
  assert.ok(handler.includes("brain-timeout-25s"));
  assert.ok(handler.includes("brain.stop()"));
});

test("version parity 0.100.38 build 109", () => {
  assert.ok(read("package.json").includes('"version": "0.100.38"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.38;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 115;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.38"').length - 1, 2);
});
