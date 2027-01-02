/**
 * v0.100.39 watch voice/chirp/avatar (Glenn .35:
 * tones during Speaking, bleeps then no words,
 * avatar small hooded crop).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const store = read("apps/ios/App/CustomAvatarStore.swift");

test("chirps only call start/stop, voice kills chirp", () => {
  assert.ok(model.includes("private func stopChirp()"));
  // playChirp call sites: startCall + test sound only
  assert.equal(model.split("playChirp()").length - 1, 3); // def + 2 calls
  assert.ok(model.includes("playCloseTone() }"));
  const reply = model.slice(model.indexOf("func playNextAudioIfReady"));
  assert.ok(reply.indexOf("stopChirp()") < reply.indexOf("AVAudioPlayer(contentsOf"));
  const speak = model.slice(model.indexOf("private func speak"));
  assert.ok(speak.indexOf("stopChirp()") < speak.indexOf("synthesizer.speak"));
});

test("offline peak guard, instant watch-voice fallback", () => {
  assert.ok(model.includes("func wavPeak"));
  assert.ok(model.includes("audio-offline peak="));
  assert.ok(model.includes("filePeak < 0.02"));
  assert.ok(model.includes("audio-file-silent peak="));
  assert.ok(model.includes("audio-no-progress"));
  assert.ok(model.includes("meterPeak < -40"));
  assert.ok(handler.includes("kokoro-silent peak="));
  assert.ok(handler.includes("synthPeak >= 0.01"));
});

test("avatar square head+shoulders crop, fill width", () => {
  assert.ok(store.includes("cropSide"));
  assert.ok(store.includes("cropping(to: pixelRect)"));
  assert.ok(!store.includes("let scale = min(side / image.size.width"));
  assert.ok(view.includes("aspectRatio(contentMode: .fill)"));
});

test("version 0.100.46 build 113 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.60"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.60;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 137;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.60"').length - 1, 2);
});
