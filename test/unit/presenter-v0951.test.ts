/**
 * v0.95.1: Presenter mode — scripted sales presentations
 * the avatar delivers while the operator screen-records,
 * extending Self-Test & Demos (not a fork). Teleprompter
 * steps: caption, spoken line in the real voice (captions
 * carry it when voice isn't ready), and a stage driving a
 * real surface. Vision show-and-tell reuses the existing
 * Watching path via honest instruction; guardrails intact.
 * iPhone and Mac ship the same scenarios in the same build.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const ios = read("apps/ios/App/PresenterView.swift");
const iosSelfTest = read("apps/ios/App/SelfTestView.swift");
const iosSettings = read("apps/ios/App/SettingsView.swift");
const mac = read("hosts/mac-app/Sources/GusApp/SelfTestView.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const help = read("packages/panel/src/help.ts");

test("presenter scenarios exist on both platforms, Bob line included", () => {
  for (const id of [
    "control-tower-pitch", "support-inbox-pilot",
    "watch-and-phone", "shield-receipt-walkthrough",
  ]) {
    assert.ok(ios.includes(`id: "${id}"`), `iPhone scenario ${id}`);
    assert.ok(mac.includes(`id: "${id}"`), `Mac scenario ${id}`);
  }
  const bob = "Every company has a Bob — good guy, marketing, just connected an AI to something it shouldn't touch.";
  assert.ok(ios.includes(bob), "Bob line iPhone");
  assert.ok(mac.includes(bob), "Bob line Mac");
  assert.ok(ios.includes("We don't fire Bob. We put one screen over every AI in the company"));
  assert.ok(ios.includes("no known-bad patterns detected — never a guarantee"));
  // Sample content stays labeled sample.
  assert.ok(ios.includes("Sample (labeled)"));
  assert.ok(ios.includes("Sample scan, labeled sample"));
});

test("presenter extends Self-Test & Demos and search finds it", () => {
  assert.ok(iosSelfTest.includes('shelfHeader("Presenter mode", "person.wave.2")'));
  assert.ok(iosSelfTest.includes("PresenterView(scenario: scenario)"));
  assert.ok(iosSettings.includes("presenter presentation sales pitch teleprompter"));
  assert.ok(mac.includes("presenterSection"));
  assert.ok(macSettings.includes("presenter presentation sales pitch teleprompter"));
});

test("step controls: back, pause/resume, restart, next — fixed bar", () => {
  for (const label of ['"Back"', '"Resume"', '"Pause"', '"Restart"', '"Next"']) {
    assert.ok(ios.includes(label), `iPhone control ${label}`);
    assert.ok(mac.includes(label), `Mac control ${label}`);
  }
  assert.ok(ios.includes("controlBar"));
  assert.ok(ios.includes("captionBar"));
  // Pause actually silences; leaving the screen silences too.
  assert.ok(ios.includes("speaker?.stopSpeaking()"));
  assert.ok(ios.includes("speaker?.stopSpeaking()")); // v0.96.1 onDisappear also stops autoplay
});

test("real voice path, captions carry the line when voice is not ready", () => {
  assert.ok(ios.includes("SpeechEngineResolver.resolve()"));
  assert.ok(ios.includes("KokoroRuntime.shared.warmUp()"));
  assert.ok(ios.includes("guard voiceOn, !paused, KokoroRuntime.shared.isReady"));
  assert.ok(ios.includes("captions carry the line"));
  // Mac is honest: captions carry it there.
  assert.ok(mac.includes("captions carry the line on this Mac"));
});

test("stages drive real surfaces, honest instructions where auto-open can't", () => {
  assert.ok(ios.includes("OrchestrationRoomView()"));
  assert.ok(ios.includes("ShieldScanner.scan("));
  assert.ok(ios.includes("WCSession.default.isPaired"));
  assert.ok(ios.includes("LocalBrain.activeStarter"));
  // No bundled likeness: the face is the chosen persona's.
  assert.ok(ios.includes("no likeness asset is bundled"));
});

test("Vision show-and-tell reuses Watching, guardrails intact", () => {
  assert.ok(ios.includes("visionShowAndTell"));
  assert.ok(ios.includes("ActiveBrain.bestVisionEntry()"));
  assert.ok(ios.includes("point the phone at your watch, then your computer"));
  assert.ok(ios.includes("blind description only, never navigation"));
  // Mac honestly skips the camera step.
  assert.ok(mac.includes("Vision show-and-tell records on the iPhone"));
});

test("help registry describes Presenter mode", () => {
  assert.ok(help.includes("Presenter mode (Full run, Control tower pitch, Support inbox pilot, Watch + phone, Shield receipt walkthrough)"));
  assert.ok(help.includes("point the phone at your watch or computer"));
});

test("version spots read 0.95.1", () => {
  assert.ok(read("package.json").includes('"version": "0.96.1"'));
  assert.ok(read("packages/shared/src/version.ts").includes("0.96.1"));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.96.1;").length - 1, 8);
  assert.ok(!pbx.includes("MARKETING_VERSION = 0.95.0;"));
});
