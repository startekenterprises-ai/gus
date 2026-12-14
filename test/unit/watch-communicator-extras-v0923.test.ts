/**
 * v0.92.4: Watch communicator extras — streaming call,
 * persona Kokoro voice from the phone, imported avatar
 * on the wrist. Glenn: "if streaming is better lets go
 * for it; wrist voice should be persona Kokoro from the
 * phone; test with my imported avatar for now, upgrade
 * to a better license allowed version prior to dist
 * via the App Store."
 *
 * Swift is text-pinned (the local suite does not compile
 * Swift; Glenn's archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const bridge = read("apps/ios/App/WatchBridge.swift");

test("streaming call: continuous recognition, partials, silence sends", () => {
  assert.match(model, /SFSpeechRecognizer\.requestAuthorization/);
  assert.match(model, /shouldReportPartialResults = true/);
  assert.match(model, /installTap\(onBus: 0/);
  assert.match(model, /withTimeInterval: 1\.2/);
  assert.match(model, /partialTranscript/);
  assert.match(view, /model\.partialTranscript/);
  // Denied/unavailable falls back to the dictation sheet, in words.
  assert.match(model, /using dictation instead/);
  assert.match(model, /needsDictation = true/);
});

test("barge-in stops playback and resumes listening", () => {
  assert.match(model, /func bargeIn\(\)/);
  assert.match(model, /stopPlayback\(\)/);
  assert.match(view, /onTapGesture \{ model\.bargeIn\(\) \}/);
});

test("persona Kokoro audio streams sentence by sentence from phone", () => {
  assert.match(handler, /KokoroRuntime\.shared\.synthesize/);
  assert.match(handler, /assignedVoiceID/);
  assert.match(handler, /static func sentences/);
  assert.match(handler, /static func wavData/);
  assert.match(bridge, /transferReplyAudio/);
  assert.match(bridge, /session\.transferFile/);
  assert.match(model, /audioQueue\[sequence\] = url/);
  assert.match(model, /AVAudioPlayer/);
  // Shield out runs before synthesis: scan precedes sendKokoroAudio.
  assert.ok(handler.indexOf("Shield out") < handler.indexOf("sendKokoroAudio("));
});

test("Kokoro fallback is labeled, late audio ignored", () => {
  assert.match(model, /withTimeInterval: 4/);
  assert.match(model, /Watch system voice — persona voice unavailable/);
  assert.match(model, /fallbackExchangeID/);
  assert.match(model, /Persona voice from your iPhone/);
});

test("imported avatar portrait syncs at runtime, never bundled", () => {
  const store = read("apps/ios/App/CustomAvatarStore.swift");
  const stage = read("apps/ios/App/VRMFaceView.swift");
  assert.match(stage, /takeSnapshot/);
  assert.match(stage, /captureWatchPortraitIfCustom/);
  assert.match(store, /watch-portrait\.jpg/);
  assert.match(bridge, /syncCustomAvatarPortrait/);
  assert.match(view, /model\.customAvatarData/);
  assert.match(view, /persona\.id == "gus"/);
  // License note in code and copy.
  assert.match(store, /personal-use license/);
  assert.match(read("apps/ios/App/WatchFaceView.swift"), /personal-use license/);
  assert.match(view, /licensed avatar before App Store/);
});

test("jaw pulse is amplitude-driven and honestly scoped", () => {
  assert.match(model, /averagePower\(forChannel: 0\)/);
  assert.match(model, /jawLevel/);
  assert.match(view, /model\.jawLevel \* 0\.03/);
  const entry = HELP_ENTRIES.find((e) => e.id === "watch-communicator");
  assert.ok(entry);
  assert.match(entry!.body, /Kokoro voice/);
  assert.match(entry!.body, /true lip-sync needs a rigged model/);
});

test("watch usage strings for mic and speech", () => {
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbxproj.match(/INFOPLIST_KEY_NSMicrophoneUsageDescription/g) ?? []).length, 2);
  assert.equal((pbxproj.match(/INFOPLIST_KEY_NSSpeechRecognitionUsageDescription/g) ?? []).length, 2);
});

test("version 0.92.5 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.92\.5"/);
  assert.equal((read("site-facts.json").match(/0\.92\.5/g) ?? []).length, 2);
  assert.match(read("packages/shared/src/version.ts"), /GUS_VERSION = "0\.92\.5"/);
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbxproj.match(/MARKETING_VERSION = 0\.92\.5;/g) ?? []).length, 8);
  assert.doesNotMatch(pbxproj, /MARKETING_VERSION = 0\.92\.2;/);
});
