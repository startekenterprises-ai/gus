/**
 * v0.93.0: archive fix — MediaPlayer playback
 * notifications are Notification.Name constants
 * (MPMusicPlayerControllerNowPlayingItemDidChange /
 * ...PlaybackStateDidChange), not members of
 * MPMusicPlayerController. The invented member names
 * failed Glenn's archive at WatchSnapshotBuilder:80.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");

test("real MediaPlayer notification names, beginGenerating kept", () => {
  assert.match(builder,
    /Notification\.Name\.MPMusicPlayerControllerNowPlayingItemDidChange/);
  assert.match(builder,
    /Notification\.Name\.MPMusicPlayerControllerPlaybackStateDidChange/);
  assert.match(builder, /beginGeneratingPlaybackNotifications\(\)/);
  assert.ok(!builder.includes(
    "MPMusicPlayerController.nowPlayingItemDidChangeNotification"));
  assert.ok(!builder.includes(
    "MPMusicPlayerController.playbackStateDidChangeNotification"));
});

test("version 0.100.13 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.13"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.13/);
  assert.equal((read("site-facts.json").match(/0\.100\.13/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.13/g) ?? []).length, 8);
});
