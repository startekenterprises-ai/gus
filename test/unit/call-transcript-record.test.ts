// GUS v0.84.0 — call-screen round 3 (Glenn's 2026-12-10
// 23:39 field feedback): hide transcript, voice turns
// join the text chat, edge-to-edge camera in no-avatar
// mode, and Quick/Balanced/Detailed finally in view with
// the transcript's clipped first row fixed. The Swift
// cannot be compiled on this machine, so the contract is
// pinned from source, the established pattern. The core
// half (recordVoiceTurn + session recording + incognito
// gate) is exercised for real in voice-session.test.ts
// and chat-sync-core.test.ts.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const callView = read("apps/ios/App/CallView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const gusClient = read("apps/ios/Shared/GUSClient.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macSidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");
const panelServer = read("packages/panel/src/server.ts");
const main = read("packages/control-plane/src/main.ts");

test("hide transcript: one persisted switch, three doors on iOS, two on Mac", () => {
  // iOS: Settings, control bar, panel minimize — one key.
  assert.match(callView, /@AppStorage\("gus\.transcript\.hidden"\)/);
  assert.match(callView, /Toggle\("Hide transcript — stage takes the room", isOn: \$transcriptHidden\)/);
  assert.match(callView, /accessibilityLabel\("Hide transcript"\)/);
  assert.match(callView, /transcriptHiddenRow/);
  assert.match(settings, /Toggle\("Hide transcript in calls", isOn: \$transcriptHidden\)/);
  assert.match(settings, /"gus\.transcript\.hidden"/);
  // Default shown: the switch defaults false everywhere.
  assert.match(callView, /transcriptHidden = false/);
  // Mac: Identity tab + control bar, same key and words;
  // outside a call the transcript always shows.
  assert.match(macChat, /@AppStorage\("gus\.transcript\.hidden"\)/);
  assert.match(macChat, /Toggle\("Hide transcript — stage takes the window", isOn: \$transcriptHidden\)/);
  assert.match(macChat, /model\.voiceInCall && transcriptHidden/);
  assert.match(macSidebar, /Toggle\("Hide transcript in calls", isOn: \$transcriptHidden\)/);
});

test("on-device call turns join the text chat as they settle, incognito excepted", () => {
  assert.match(callSession, /private func recordCallTurnsInChat\(includePartialReply: Bool = false\)/);
  // Local-only: a Core call's turns are recorded core-side
  // and sync back — never born twice.
  assert.match(callSession, /guard transport == \.local else \{ return \}/);
  assert.match(callSession, /ChatHistoryStore\.shared\.appendLocal\(\s+direction: "in"/);
  assert.match(callSession, /ChatHistoryStore\.shared\.appendLocal\(\s+direction: "out"/);
  assert.match(callSession, /if !IncognitoMode\.shared\.isOn/);
  // Dedup by turn index, reset with the call.
  assert.match(callSession, /chatRecordedTranscripts: Set<Int>/);
  assert.match(callSession, /chatRecordedReplies: Set<Int>/);
  // Flush points: turn open (both doors), pump close,
  // interrupt/hang-up partial, failure.
  const calls = callSession.match(/recordCallTurnsInChat\(\)/g) ?? [];
  assert.ok(calls.length >= 3, "turn-open and pump-close flushes present");
  assert.match(callSession, /recordCallTurnsInChat\(includePartialReply: true\)/);
  // The greeting (no transcript, no look) stays out.
  assert.match(callSession, /guard turn\.transcript != nil \|\| turn\.watch == true else \{ continue \}/);
});

test("core calls record core-side; the phone's incognito flag rides the start", () => {
  assert.match(gusClient, /func voiceSessionStart\(personaContext: String\? = nil,\s+incognito: Bool = false,\s+dogCompanion: Bool = false\)/);
  assert.match(gusClient, /body\["incognito"\] = true/);
  assert.match(callSession, /incognito: IncognitoMode\.shared\.isOn/);
  assert.match(panelServer, /body\.incognito === true \? true : undefined/);
  assert.match(main, /onTurnRecorded: \(direction, text, photos\) =>\s+panelChat\.recordVoiceTurn\(direction, text, photos\)/);
  // Mac renders the durable record only — no duplicate
  // live voice bubbles beside it.
  assert.doesNotMatch(macChat, /ForEach\(model\.voiceTurns\)/);
});

test("no-avatar + Watching goes edge to edge, controls floating", () => {
  assert.match(callView, /private var fullBleedCamera: Bool \{\s+stageHidden && call\.watchOn && inCall\s+\}/);
  assert.match(callView, /WatchPreviewHost\(view: call\.watchPreviewView\)\s+\.frame\(maxWidth: \.infinity, maxHeight: \.infinity\)/);
  assert.match(callView, /\.ignoresSafeArea\(\)/);
  // The Watching promise and the way back float over it.
  assert.match(callView, /if fullBleedCamera \{/);
  assert.match(callView, /onAirPill/);
  assert.match(callView, /showAvatarPill/);
  assert.match(callView, /watchControlsRow/);
  // Floating surfaces read dark over the picture in
  // either appearance.
  assert.match(callView, /fullBleedCamera \? \.dark : colorScheme/);
  // PiP mode unchanged: the draggable tile still exists.
  assert.match(callView, /private var cameraPiP: some View/);
  assert.match(callView, /DragGesture\(minimumDistance: 0\)/);
});

test("expanded bar keeps Quick/Balanced/Detailed and their description in view", () => {
  // The room comes from the stage stepping down, the
  // status compacting, and the transcript floor — not
  // from the controls.
  assert.match(callView, /if stageThumb \|\| controlBarExpanded \{ return 116 \}/);
  assert.match(callView, /if stageThumb \|\| controlBarExpanded \{ return 104 \}/);
  assert.match(callView, /inCall \? 64 : 120/);
  // The quality row and its one-line description ride
  // the expanded bar, directly under the vision modes.
  assert.match(callView, /watchQualityRow/);
  assert.match(
    callView,
    /How carefully GUS looks: Quick is faster, less detail; Detailed is slower, takes in more\./,
  );
});

test("transcript panel: first row no longer clips under the header", () => {
  // v0.86.0: vertical breathing room, first line whole.
  assert.match(callView, /\.padding\(\.vertical, 8\)\s+\.frame\(maxWidth: \.infinity, alignment: \.leading\)/);
  assert.match(callView, /\.frame\(minHeight: 0, maxHeight: \.infinity\)/);
  const panel = callView.slice(
    callView.indexOf("private var transcriptPanel"),
    callView.indexOf("private static let transcriptBottomID"),
  );
  assert.match(panel, /\.clipped\(\)/);
});
