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
  // No invented camera: the Mac has no camera pipeline,
  // and the bar says the shared vision modes are what
  // brings those controls here.
  assert.match(chatView, /no camera pipeline/);
});

// v0.83.0 — no-avatar parity: same switch, same
// minimizing cycle, honest copy (no camera here).
const sidebarView = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");

test("no-avatar: settings switch, cycle to hidden, honest row back", () => {
  assert.match(chatView, /@AppStorage\("gus\.avatar\.hidden"\) private var avatarHidden = false/);
  assert.match(sidebarView, /Toggle\("Hide avatar in calls", isOn: \$avatarHidden\)/);
  assert.match(chatView, /if avatarHidden \{\s+callStageHiddenRow/);
  assert.match(chatView, /private var callStageHiddenRow: some View/);
  // Thumbnail click hides; hidden row brings him back.
  assert.match(chatView, /callStageThumbnail = false\s+avatarHidden = true/);
  assert.match(chatView, /avatarHidden = false\s+callStageThumbnail = false/);
  // No invented camera: the hidden row says why the
  // Mac stage does not fill with a picture.
  const row = chatView.slice(chatView.indexOf("private var callStageHiddenRow"));
  assert.match(row, /no camera to fill the stage/);
});
