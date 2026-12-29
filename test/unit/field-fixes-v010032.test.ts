/**
 * v0.100.34 field fixes round 2 (Glenn screenshots
 * 2026-12-29 14:16-14:22): Watch audio, brain/persona
 * sync, avatar framing, call brain load.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");
const snapshot = read("apps/ios/WatchShared/WatchSnapshot.swift");
const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");
const bridge = read("apps/ios/App/WatchBridge.swift");
const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
const brain = read("apps/ios/Shared/LocalBrain.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");
const library = read("apps/ios/App/AvatarLibrary.swift");
const stage = read("apps/ios/App/VRMStage/vrm-stage.js");

test("watch audio activates playback and fails loud", () => {
  assert.ok(watchModel.includes("activatePlayback()"));
  assert.ok(watchModel.includes("setCategory(.playback, mode: .default)"));
  assert.ok(watchModel.includes("if player.play()"));
  assert.ok(watchModel.includes("audio-play-failed"));
  assert.ok(watchModel.includes("Watch audio didn't start"));
  assert.ok(watchModel.includes("gus.watch.callVolume"));
  assert.ok(watchModel.includes('voiceLabel = "Persona voice"'));
  assert.ok(!watchModel.includes("Persona voice from your iPhone"));
  assert.ok(!watchModel.includes("persona voice unavailable"));
});

test("brain mode and persona sync both ways", () => {
  assert.ok(snapshot.includes("let brainMode: String?"));
  assert.ok(builder.includes("brainMode: brainMode.rawValue"));
  assert.ok(builder.includes("ActiveBrain.runningNowEntry()"));
  assert.ok(builder.includes("PersonaSelection.shared.$prompt"));
  assert.ok(bridge.includes("personaPickHandler"));
  assert.ok(bridge.includes("brainModeHandler"));
  assert.ok(bridge.includes("didReceiveUserInfo"));
  assert.ok(watchModel.includes("applySnapshotPersona"));
  assert.ok(watchModel.includes("sendPickToPhone"));
  assert.ok(watchModel.includes("toggleBrainMode"));
  assert.ok(watchView.includes("applySnapshotPersona(snapshot)"));
});

test("avatar library default is Gus only, framing pulled back", () => {
  assert.ok(library.includes('guard personaID == nil || personaID == "gus"'));
  assert.ok(stage.includes("c.z+.74"));
  assert.ok(stage.includes("c.z+1.04"));
  assert.ok(watchView.includes("geo.size.height * 0.84"));
  assert.ok(watchView.includes(".lineLimit(2)"));
});

test("watch brain quiet, call load retry and Core one-tap", () => {
  assert.ok(handler.includes("quietReceipt: true"));
  assert.ok(brain.includes("quietReceipt: Bool = false"));
  assert.ok(brain.includes("clearSessionFailures()"));
  assert.ok(callSession.includes("gusReleaseOtherBrains"));
  assert.ok(callSession.includes("brainLoadFailed = true"));
  assert.ok(callView.includes("Switch to Core and call"));
});

test("version parity 0.100.34 build 109", () => {
  assert.ok(read("package.json").includes('"version": "0.100.34"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.34;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 111;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.34"').length - 1, 2);
});
