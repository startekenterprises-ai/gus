/**
 * v0.92.13: watch call controls.
 *
 * Glenn, mid-call on the wrist: the crown scrolled
 * pages (avatar → messages → board → status) instead
 * of turning the volume. Now a call locks paging away
 * and the crown is the reply volume, with a pill
 * showing the level. Launch-into-call joins Watch
 * Settings (the Siri "open GUS" chest-badge route),
 * and the display board gains a Song mode: the Apple
 * Music track as text, never artwork.
 *
 * Honest limits, pinned in copy: watchOS gives apps
 * no system-volume control, so crown volume is the
 * reply player's own; iOS exposes the system music
 * player (Apple Music) and no other app's playback.
 *
 * Swift is text-pinned (the local suite does not
 * compile Swift; Glenn's archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const app = read("apps/ios/Watch/GUSWatchApp.swift");

test("crown is volume during a call: rotation bound, focused only mid-call", () => {
  assert.match(view, /@State private var crownRaw = 1\.0/);
  assert.match(view, /\.focusable\(model\.callActive\)/);
  assert.match(view, /\.digitalCrownRotation\(\s*\n\s*\$crownRaw, from: 0, through: 1, by: 0\.05/);
  assert.match(view, /if model\.callActive \{ model\.setCallVolume\(Float\(value\)\) \}/);
  assert.match(view, /crownFocused\.wrappedValue = active/); // v0.93.8: CrownVolumeModifier split
});

test("page swiping locked until the call ends; pages return after", () => {
  assert.match(app, /if communicator\.callActive \{/);
  assert.match(app, /Page lock \(v0\.92\.13/);
  // The vertical page TabView still exists outside calls.
  assert.match(app, /\.tabViewStyle\(\.verticalPage\)/);
  assert.match(app, /private var pages: some View/);
});

test("volume applies to Kokoro sentences, chirp, and fallback voice; indicator shows", () => {
  assert.match(model, /func setCallVolume\(_ volume: Float\)/);
  assert.match(model, /callVolume = min\(1, max\(0, volume\)\)/);
  assert.match(model, /audioPlayer\?\.volume = callVolume/);
  assert.match(model, /player\.volume = callVolume/);
  assert.match(model, /chirpPlayer\?\.volume = callVolume/);
  assert.match(model, /utterance\.volume = callVolume/);
  // Honest limit named: no system-volume control.
  assert.match(model, /watchOS gives apps no system-volume control/);
  // Indicator pill with percent, brief.
  assert.match(view, /speaker\.wave\.2\.fill/);
  assert.match(view, /Int\(model\.callVolume \* 100\)/);
  assert.match(model, /volumeChangedAt = Date\(\)/);
});

test("launch-into-call toggle: persisted, default off, once per launch", () => {
  assert.match(view, /Toggle\("Start call on open", isOn: \$model\.launchIntoCall\)/);
  assert.match(model, /launchIntoCall = defaults\?\.object\(forKey: WatchLink\.launchIntoCallDefaultsKey\) as\? Bool \?\? false/);
  assert.match(model, /groupDefaults\?\.set\(launchIntoCall, forKey: WatchLink\.launchIntoCallDefaultsKey\)/);
  assert.match(
    read("apps/ios/WatchShared/WatchCommunicator.swift"),
    /static let launchIntoCallDefaultsKey = "gus\.watch\.launchIntoCall"/);
  assert.match(app, /guard !launchHandled else \{ return \}/);
  assert.match(app, /if communicator\.launchIntoCall, !communicator\.callActive/);
  assert.match(view, /open GUS/);
});

test("board Song mode: Apple Music text only, honest empty state", () => {
  assert.match(view, /case nowPlaying = "Song"/);
  assert.match(view, /Nothing playing in Apple Music/);
  assert.match(view, /snapshot\?\.nowPlayingTitle/);
  assert.ok(!view.includes("artworkImage"), "no artwork anywhere on the board");
  // Snapshot fields decode-tolerant for older phones.
  const snapshot = read("apps/ios/WatchShared/WatchSnapshot.swift");
  assert.match(snapshot, /let nowPlayingTitle: String\?/);
  assert.match(snapshot, /decodeIfPresent\(String\.self, forKey: \.nowPlayingTitle\)/);
  assert.match(app, /snapshot: snapshotModel\.snapshot,\s*\n\s*startCall:/);
});

test("phone sends Now Playing only when opted in and granted; Apple Music only", () => {
  const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");
  assert.match(builder, /import MediaPlayer/);
  assert.match(builder, /MPMusicPlayerController\.systemMusicPlayer/);
  assert.match(builder, /MPMediaLibrary\.authorizationStatus\(\) == \.authorized/);
  assert.match(builder, /gus\.watch\.nowPlayingEnabled/);
  assert.match(builder, /player\.playbackState == \.playing/);
  const face = read("apps/ios/App/WatchFaceView.swift");
  assert.match(face, /Toggle\("Display board — show Apple Music song"/);
  assert.match(face, /MPMediaLibrary\.requestAuthorization/);
  assert.match(face, /iOS does not share other apps' music with GUS/);
  assert.match(read("apps/ios/Info.plist"), /NSAppleMusicUsageDescription/);
});

test("help copy matches: crown volume, launch-into-call, Song mode limits", () => {
  const entry = HELP_ENTRIES.find((e) => e.id === "watch-communicator");
  assert.ok(entry);
  assert.match(entry!.body, /Digital Crown turns the reply volume instead of paging/);
  assert.match(entry!.body, /start a call the moment GUS opens/);
  assert.match(entry!.body, /Apple Music track from your iPhone as text, no artwork/);
  assert.match(entry!.body, /iOS does not share other apps' music/);
});

test("version 0.100.16 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.16"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.16/);
  assert.equal((read("site-facts.json").match(/0\.100\.16/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.16/g) ?? []).length, 8);
});
