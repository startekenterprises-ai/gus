import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// v0.100.19 (Glenn field report): iPhone call menus split —
// vision menu had Look/Listen/Auto/Pin, no Quick/Balanced/
// Detailed; Show-avatar menu had quality, no vision modes.
// One unified component in both views, same order/labels.
const call = readFileSync("apps/ios/App/CallView.swift", "utf8");

test("one unified menu carries vision modes then quality, in order", () => {
  const start = call.indexOf("private var unifiedCallControlsMenu");
  assert.ok(start > 0);
  const body = call.slice(start, start + 400);
  assert.ok(body.indexOf("visionModeRow") < body.indexOf("watchQualityRow"));
});

test("both views use the unified menu; quality is not gated away", () => {
  const uses = call.match(/unifiedCallControlsMenu/g) ?? [];
  // definition + control bar + avatar-fullscreen menu
  assert.ok(uses.length >= 3, `expected >=3 mentions, got ${uses.length}`);
  assert.doesNotMatch(call, /if call\.callMode == \.onDevice \{\s+watchQualityRow\s+\}/);
  const avatar = call.slice(call.indexOf("private var avatarOnlyExpandedControls"));
  assert.match(avatar.slice(0, 3000), /unifiedCallControlsMenu/);
  // glasses/avatar recovery stays in that menu, above unified
  assert.ok(avatar.indexOf("showAvatarToggle") < avatar.indexOf("unifiedCallControlsMenu"));
});

test("compact captions keep expanded menu on-screen; Flip/Torch untouched", () => {
  assert.match(call, /Look narrates · Listen answers · Auto picks · Pin stays on a task\./);
  assert.match(call, /title: "Flip"/);
  assert.match(call, /title: "Torch"/);
});

test("avatar fullscreen framing actually frames; labels short; Kokoro bounded", () => {
  assert.match(call, /avatarOnlyFramingScale/);
  assert.match(call, /case "face": return 0\.72/);
  assert.match(call, /default: return 0\.58/);
  assert.doesNotMatch(call, /proxy\.size\.height \* 0\.96/);
  assert.match(call, /Toggle\("Glasses",/);
  assert.match(call, /Voice loading — app voice meanwhile/);
  const kokoro = readFileSync("apps/ios/Shared/KokoroTTS.swift", "utf8");
  assert.match(kokoro, /addingTimeInterval\(45\)/);
  assert.doesNotMatch(kokoro, /addingTimeInterval\(180\)/);
});
