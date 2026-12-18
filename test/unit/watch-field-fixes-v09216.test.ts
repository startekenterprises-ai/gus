/**
 * v0.93.0: Glenn's watch field report — board pills
 * overflowed, Song mode claimed nothing playing during
 * Apple Music, wrist volume low and crown indicator
 * inverted, stale call blocked double-tap, imported
 * avatar reverted to stock; phone: dual-lens glasses
 * and a Brain pull-down.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const watchView = read("apps/ios/Watch/WatchCommunicatorView.swift");
const watchModel = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");

test("board modes swipe, full labels, no pill overflow", () => {
  for (const label of ["Message", "Captions", "Image", "Song"]) {
    assert.ok(watchView.includes(`= "${label}"`), label);
  }
  // v0.93.0: arrows/stepMode replaced by slideable pills.
  assert.doesNotMatch(watchView, /func stepMode/);
  assert.match(watchView, /ScrollView\(\.horizontal, showsIndicators: false\)/);
  assert.match(watchView, /Tap for full screen · double-tap to call/);
  assert.ok(!watchView.includes('case message = "Msg"'));
});

test("now playing: system player, state rides snapshot, live refresh", () => {
  assert.match(builder, /MPMusicPlayerController\.systemMusicPlayer/);
  assert.ok(!builder.includes("MPNowPlayingInfoCenter.default"));
  assert.match(builder, /beginGeneratingPlaybackNotifications/);
  assert.match(builder, /MPMusicPlayerControllerNowPlayingItemDidChange/);
  assert.match(builder, /"off"/); assert.match(builder, /"denied"/);
  assert.match(read("apps/ios/WatchShared/WatchSnapshot.swift"),
    /nowPlayingState/);
  assert.match(watchView, /Music access not granted/);
  assert.match(watchView, /Song is off/);
  assert.match(read("apps/ios/Info.plist"), /NSAppleMusicUsageDescription/);
});

test("volume: Kokoro WAV peak-normalized, speaker route", () => {
  const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
  assert.match(handler, /min\(2\.5, 0\.95 \/ peak\)/);
  assert.ok(!watchModel.includes("try? AVAudioSession.sharedInstance().overrideOutputAudioPort"));
});

test("crown volume direct mapping (v0.93.0 un-inverted)", () => {
  assert.match(watchView, /crownRaw/);
  assert.match(watchView, /setCallVolume\(Float\(value\)\)/);
  assert.match(watchView, /crownRaw = Double\(model\.callVolume\)/);
});

test("watch icon catalog: every Contents size has a master", () => {
  const contents = JSON.parse(read(
    "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"));
  const masters = new Set(readdirSync(join(root, "apps/ios/WatchIconMasters")));
  assert.equal(contents.images.length, 16);
  for (const img of contents.images) {
    assert.ok(masters.has(img.filename + ".b64"), img.filename);
  }
  assert.ok(contents.images.some(
    (i: any) => i.idiom === "watch-marketing" && i.size === "1024x1024"));
});

test("no X on the call screen (v0.93.7, Glenn)", () => {
  assert.doesNotMatch(watchView, /xmark/);
  assert.doesNotMatch(watchView, /closeToBoard/);
  assert.doesNotMatch(watchModel, /func resetSession\(\)/);
  assert.match(watchView,
    /press the Digital Crown — watchOS doesn't let apps quit themselves/);
});

test("imported avatar persists and re-syncs on launch", () => {
  assert.match(watchModel, /custom-avatar-portrait\.jpg/);
  assert.match(builder, /force: !forcedSyncDone/);
  assert.match(read("apps/ios/App/WatchBridge.swift"),
    /force: Bool = false/);
});

test("dual-lens glasses and Auto label", () => {
  const call = read("apps/ios/App/CallView.swift");
  const session = read("apps/ios/Shared/CallSession.swift");
  assert.match(session, /eyeReflectionBoth/);
  assert.match(session, /func eyeReflectionImage\(front: Bool\)/);
  assert.match(call, /front: !call\.eyeReflectionBoth/);
  assert.match(call, /Auto — stays in his eyes/);
});

test("brain pull-down in call bar and chat header", () => {
  const brains = read("apps/ios/App/BrainViews.swift");
  assert.match(brains, /struct BrainPullDown/);
  assert.match(brains, /PersonaBrainAssignment\.setBrainID/);
  assert.match(brains, /download in Settings → Brain/);
  assert.match(brains, /\.disabled\(!downloaded\)/);
  assert.match(read("apps/ios/App/CallView.swift"), /BrainPullDown\(\)/);
  assert.match(read("apps/ios/App/ChatView.swift"), /BrainPullDown\(\)/);
});

test("version 0.93.7 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.93\.7"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.93\.7/);
  assert.equal((read("site-facts.json").match(/0\.93\.7/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.93\.7/g) ?? []).length, 8);
});
