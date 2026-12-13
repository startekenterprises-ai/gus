// GUS v0.81.0 — the Mac half of the call-screen
// redesign (Glenn's 2026-12-10 ruling: iPhone and Mac
// together in the same version, no platform drift).
// The Mac call screen becomes avatar-dominant — a
// large portrait stage (the OCLP iMac's WebGL verdict
// stands; the 3D stage still joins when its switch is
// on and the hardware allows), click to shrink to a
// thumbnail row, and a collapsible control bar under
// it, collapsed by default. The iPhone half is pinned
// in ios-call-stage.test.ts. Swift cannot compile on
// this machine; pinned from source, the established
// pattern.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const chatView = read("hosts/mac-app/Sources/GusApp/ChatView.swift");

test("the stage leads the call screen, above the transcript", () => {
  const stageAt = chatView.indexOf("callStage\n");
  // v0.84.0: the transcript sits in the else of the
  // hide-transcript fold — one indent deeper.
  const transcriptAt = chatView.indexOf("\n                transcript\n");
  assert.ok(stageAt >= 0 && transcriptAt > stageAt,
    "in call, the stage renders before the transcript");
  assert.match(chatView, /@State private var callStageThumbnail = false/);
  assert.match(chatView, /private var callStage: some View/);
  // Large by default; the thumbnail is the operator's
  // click, and the shape resets when the call ends.
  assert.match(chatView, /\.onChange\(of: model\.voiceInCall\)/);
  assert.match(chatView, /callStageThumbnail = false/);
});

test("the portrait stage is persona-aware, the VRM stage still joins", () => {
  assert.match(chatView, /MacPersonaAvatars\.image\(for: persona\)/);
  assert.match(chatView, /model\.displayAvatarImage/);
  assert.match(chatView, /MacVRMStageView\(model: model\)/);
  // Shrinking scales the mounted stage instead of
  // unmounting it — no page reload on enlarge.
  assert.match(chatView, /scaleEffect/);
});

test("the control bar collapses, default collapsed, honest about vision", () => {
  assert.match(chatView, /@State private var callControlsExpanded = false/);
  assert.match(chatView, /private var callControlBar: some View/);
  assert.match(chatView, /Core — this Mac · tap for call controls/);
  // v0.90.7: the Mac has a camera pipeline now — the
  // bar carries its door (MacCameraControlRow) beside
  // the shared vision modes.
  assert.match(chatView, /MacCameraControlRow\(/);
});

// v0.83.0 — no-avatar parity: same switch, same
// minimizing cycle. v0.90.7: with the camera on, the
// camera fills the stage over the hidden row.
const sidebarView = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");

test("no-avatar: settings switch, cycle to hidden, honest row back", () => {
  assert.match(chatView, /@AppStorage\("gus\.avatar\.hidden"\) private var avatarHidden = false/);
  assert.match(sidebarView, /Toggle\("Hide avatar in calls", isOn: \$avatarHidden\)/);
  // v0.90.7: avatar hidden + camera on holds the
  // stage open for the full-stage camera; camera off
  // keeps the bring-him-back row.
  assert.match(chatView, /if avatarHidden && camera\.isOn \{/);
  assert.match(chatView, /\} else if avatarHidden \{\s+callStageHiddenRow/);
  assert.match(chatView, /private var callStageHiddenRow: some View/);
  // Thumbnail click hides; hidden row brings him back.
  assert.match(chatView, /callStageThumbnail = false\s+avatarHidden = true/);
  assert.match(chatView, /avatarHidden = false\s+callStageThumbnail = false/);
  // The hidden row points at the camera door; with
  // the camera on, the overlay fills the stage.
  const row = chatView.slice(chatView.indexOf("private var callStageHiddenRow"));
  assert.match(row, /Turn the camera on in the call controls and it fills this stage/);
});
