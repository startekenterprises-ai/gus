/**
 * v0.92.6: Speech does not exist on watchOS — Glenn's
 * GUI build failed "Unable to find module dependency:
 * 'Speech'". Call mode now records on the wrist
 * (AVAudioRecorder + metering silence detection), the
 * audio file transfers to the iPhone, the phone
 * transcribes with its existing recognizer, and the
 * ordinary Shield/brain/Kokoro route answers.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const bridge = read("apps/ios/App/WatchBridge.swift");
const link = read("apps/ios/WatchShared/WatchCommunicator.swift");
const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");

test("no Speech framework anywhere in the Watch target", () => {
  for (const dir of ["apps/ios/Watch", "apps/ios/WatchShared", "apps/ios/WatchComplications"]) {
    for (const f of readdirSync(join(root, dir))) {
      if (!f.endsWith(".swift")) continue;
      const src = read(join(dir, f));
      assert.doesNotMatch(src, /import Speech/, `${dir}/${f}`);
      assert.doesNotMatch(src, /SFSpeech/, `${dir}/${f}`);
    }
  }
  // No speech usage string on Watch configs; mic stays.
  assert.doesNotMatch(pbx, /INFOPLIST_KEY_NSSpeechRecognitionUsageDescription/);
  assert.match(pbx, /INFOPLIST_KEY_NSMicrophoneUsageDescription/);
  // Segmented picker (v0.92.4) stays gone from Watch.
  assert.doesNotMatch(view, /pickerStyle\(\.segmented\)/);
});

test("wrist records, metering silence ends the segment", () => {
  assert.match(model, /final class WatchUtteranceRecorder/);
  assert.match(model, /AVAudioRecorder\(url:/);
  assert.match(model, /isMeteringEnabled = true/);
  assert.match(model, /averagePower\(forChannel: 0\)/);
  assert.match(model, /speechThreshold/);
  assert.match(model, /silenceSeconds: TimeInterval = 1\.2/);
  assert.match(model, /AVAudioApplication\.requestRecordPermission/);
  // Mic denied falls back to dictation, in plain words.
  assert.match(model, /microphone is off for GUS on this Watch — using dictation instead/);
});

test("audio transfers with exchange id; reply rides back by message", () => {
  assert.match(link, /utteranceAudioFileKind = "utteranceAudio"/);
  assert.match(link, /replyKey = "gusWatchReply"/);
  assert.match(model, /WatchLink\.utteranceAudioFileKind/);
  assert.match(model, /WatchLink\.exchangeIDKey: exchangeID/);
  assert.match(model, /session\.transferFile\(url, metadata:/);
  assert.match(bridge, /didReceive file: WCSessionFile/);
  assert.match(bridge, /WatchLink\.replyKey/);
  assert.match(model, /handleReplyMessage/);
});

test("iPhone transcribes with its existing recognizer, then Shield route", () => {
  assert.match(handler, /import Speech/);
  assert.match(handler, /SFSpeechURLRecognitionRequest\(url: fileURL\)/);
  assert.match(handler, /requiresOnDeviceRecognition = true/);
  assert.match(handler, /func answerAudio/);
  // Transcription feeds the same answer() exchange.
  assert.match(handler, /let result = await answer\(/);
  // Failure is plain words, dictation named as the way through.
  assert.match(handler, /Speech recognition isn't allowed for GUS on your iPhone/);
});

test("copy is honest: no live transcript claimed on the wrist", () => {
  assert.doesNotMatch(model, /partialTranscript/);
  assert.ok(!view.includes("Your iPhone turns this into words")); // v0.100.12 no-text first screen
  const help = HELP_ENTRIES.find((e) => e.id === "watch-communicator");
  assert.ok(help);
  assert.match(help.body, /no live transcript on the wrist/);
  assert.doesNotMatch(help.body, /Call streams/);
});

test("version 0.100.12 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.12"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.12/);
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.12;/g) ?? []).length, 8);
});
