/**
 * v0.74.0: the call-screen field fixes from Glenn's
 * 2026-12-07 v0.73.0 test — his mid-call screenshot is
 * the evidence for each pin:
 *
 *  - The mode line names the brain doing the talking.
 *    Pre-call, Chat's header showed the model; in-call
 *    the line said only where the brain lived, so
 *    comparing brains mid-test was guesswork. On-device
 *    names the resolved brain (the same resolution Chat
 *    shows); Core names the core's brain.
 *  - The Live Vision on-air pill and the screen-sharing
 *    pill are single wrapping texts — as side-by-side
 *    texts in the narrow vision column, the promise
 *    "frames aren't saved" truncated mid-sentence, the
 *    one sentence that must never be cut. The quality
 *    row's caption wraps too, and reads shorter.
 *  - The in-call stack no longer spends the Share
 *    screen row off the bottom edge: the transcript
 *    floor steps down (170 → 120 — the floor is a
 *    guarantee against invisibility, not a size) and
 *    the share section's explainer reads one line
 *    shorter; the row and its caption carry the rest.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const callView = read("apps/ios/App/CallView.swift");

test("the mode line's declaration carries no stray attribute (the 0.74.0 archive failure)", () => {
  // The first 0.74.0 archive failed on exactly this: the
  // modeLineText insertion landed between statusBlock's
  // @ViewBuilder and statusBlock itself, so the attribute
  // attached to a String property and the file stopped
  // compiling ("function declares an opaque return type,
  // but has no return statements"). The attribute belongs
  // to statusBlock, directly above it.
  assert.ok(
    callView.includes("@ViewBuilder\n    private var statusBlock: some View {"),
    "@ViewBuilder sits directly on statusBlock",
  );
  assert.ok(
    !callView.includes("@ViewBuilder\n    /// The mode line"),
    "no attribute floats above the mode line's declaration",
  );
});

test("the mode line names the running brain, both modes", () => {
  assert.ok(callView.includes("private var modeLineText: String"), "the mode line is one computed text");
  assert.ok(
    callView.includes("ActiveBrain.resolved()?.plainName ?? GUSModelManifest.brain.plainName"),
    "on-device names the resolved brain — the same name Chat shows before the call",
  );
  assert.ok(
    callView.includes('"On-device — \\(brain) · brain and voice on this iPhone."'),
    "the on-device line carries the brain's name",
  );
  assert.ok(
    callView.includes('"Core — Muse Spark on your Mac · this iPhone is the face and voice."'),
    "the Core line names the core's brain",
  );
  assert.ok(callView.includes("Text(modeLineText)"), "the mode menu's label is the naming line");
});

test("the vision pills wrap instead of truncating", () => {
  assert.ok(
    callView.includes('Text("Watching").fontWeight(.semibold)'),
    "the on-air pill is one concatenated wrapping text",
  );
  assert.ok(
    callView.includes('Text("Sharing your screen").fontWeight(.semibold)'),
    "the sharing pill is one concatenated wrapping text",
  );
  assert.ok(
    callView.includes('Text(" — frames aren\'t saved").foregroundColor(.secondary)'),
    "the promise rides the same wrapping text — it can wrap, never truncate",
  );
  assert.ok(
    callView.includes('"How carefully GUS looks: Quick is faster, less detail; Detailed is slower, takes in more."'),
    "the quality caption reads shorter and wraps (fixedSize rides its modifier)",
  );
});

test("the in-call stack fits: transcript floor down, share explainer shorter", () => {
  assert.ok(
    callView.includes("minHeight: 120, maxHeight: .infinity"),
    "the transcript floor is 120 — a guarantee against invisibility, not a size",
  );
  assert.ok(!callView.includes("minHeight: 170"), "the old 170 floor is gone — it pushed Share screen off the edge");
  assert.ok(
    callView.includes('"GUS sees your screen only while sharing is on, and iOS shows a red indicator the whole time."'),
    "the share explainer is one line shorter; the row's caption carries how sharing stops",
  );
});
