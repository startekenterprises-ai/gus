/**
 * v0.47.2: the call screen's transcript space contract.
 *
 * Glenn's report (2026-11-27): the live transcript's
 * scrolling text was no longer visible during voice
 * calls. The mechanism: transcriptPanel was the ONLY
 * flexible element in callContent's VStack — no minimum
 * height — so everything the screen gained since the
 * transcript shipped in v0.23.0 (the persona name line,
 * Camera and Watch controls, stackable status notices,
 * push-to-talk, the Share screen row) was paid for out
 * of the transcript's height, squeezing it toward
 * invisibility on shorter screens or with notices
 * stacked. And its ScrollView used a LazyVStack, whose
 * not-yet-realized bottom anchor could make
 * ScrollViewReader.scrollTo silently no-op.
 *
 * What is pinned here (all in CallView.swift):
 *  - The floor: transcriptPanel's frame declares a
 *    minHeight (170) alongside its flexible maxHeight —
 *    the panel can shrink, never vanish.
 *  - The room comes from the face: in the non-Watch
 *    header, the persona face's side is 150 while a call
 *    is live and 232 pre-call — and the live side is
 *    strictly smaller than the pre-call side.
 *  - The notices' claim is capped: each of the four
 *    statusBlock notices (speech / watch / screen /
 *    error) carries the live-call line cap
 *    `.lineLimit(inCall ? 2 : 3)`.
 *  - Auto-scroll is robust: the transcript's stack is a
 *    plain VStack, NOT a LazyVStack, and the bottom
 *    anchor id + scrollTo wiring are unchanged.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const callView = read("apps/ios/App/CallView.swift");

/** One body section of CallView.swift, sliced from its
 * declaration to the next section's declaration. */
function section(startMarker: string, endMarker: string): string {
  const start = callView.indexOf(startMarker);
  assert.ok(start >= 0, `${startMarker} not found`);
  const end = callView.indexOf(endMarker, start);
  assert.ok(end > start, `${endMarker} not found after ${startMarker}`);
  return callView.slice(start, end);
}

const header = section("private var headerSection", "private var statusBlock");
const status = section("private var statusBlock", "private var inCallSection");
const panel = section(
  "private var transcriptPanel",
  "private static let transcriptBottomID",
);

test("transcript floor: the panel's frame declares a minHeight", () => {
  // 170 through v0.73.0; v0.74.0 steps it to 120 — the
  // old floor plus every fixed element exceeded even a
  // large phone's height and pushed the Share screen
  // row off the bottom edge (Glenn's 2026-12-07 field
  // screenshot). The floor's job is a guarantee against
  // invisibility, not a size.
  // v0.84.0: the floor is conditional — 120 at rest, 56
  // under the expanded control bar, 0 over the
  // full-bleed camera — under the same flexible height.
  assert.ok(
    panel.includes(
      "minHeight: fullBleedCamera ? 0 : (controlBarExpanded ? 56 : 120)",
    ),
    "transcriptPanel keeps its resting 120pt floor, stepping down for bar and camera",
  );
});

test("the stage is dominant, the thumbnail is the operator's choice (v0.81.0)", () => {
  // Through v0.80.1 the live face stepped DOWN to 150
  // (104 while Watching) to pay for transcript room.
  // Glenn's redesign reverses the default: Gus is the
  // screen (260 in call), and the room comes back only
  // when the operator taps him down to the 104
  // thumbnail. The transcript's 120 floor above is
  // what keeps the panel visible either way.
  assert.ok(header.includes("personaFaceButton(side: stageSide)"));
  // v0.84.0: an expanded control bar steps the stage
  // down too, so Quick/Balanced/Detailed clear the fold.
  assert.ok(header.includes("if stageThumb || controlBarExpanded { return 104 }"));
  // v0.92.0: Face framing is bigger still (344);
  // Upper keeps the 260/232 the stage opened with.
  // v0.92.7: capped so composer + Vision dock stay
  // on screen in every framing.
  assert.ok(header.includes('case "face": return inCall ? 308 : 288'));
  assert.ok(header.includes("default: return inCall ? 248 : 228"));
});

test("notices are capped while a call is live", () => {
  // v0.84.0: speech/watch/screen share statusNotice, so
  // the cap expression lives twice (helper + error) and
  // tightens to 1 line under the expanded control bar.
  const caps =
    status.match(/\.lineLimit\(controlBarExpanded \? 1 : \(inCall \? 2 : 3\)\)/g) ?? [];
  assert.equal(
    caps.length,
    2,
    "the shared notice helper and the error line each carry the cap",
  );
  // The primary status line is not a notice — it keeps
  // its own 3 lines.
  // v0.84.0: the status line compacts to 2 under the
  // expanded bar / full-bleed camera, 3 at rest.
  assert.ok(status.includes(".lineLimit(controlBarExpanded || fullBleedCamera ? 2 : 3)"));
});

test("auto-scroll: the transcript stack is not lazy, the anchor is", () => {
  assert.ok(
    !panel.includes("LazyVStack"),
    "a lazy stack's unrealized bottom anchor makes scrollTo a silent no-op",
  );
  assert.ok(panel.includes("VStack(alignment: .leading, spacing: 10)"));
  assert.ok(panel.includes(".id(Self.transcriptBottomID)"));
  assert.ok(
    callView.includes("proxy.scrollTo(Self.transcriptBottomID, anchor: .bottom)"),
  );
});
