/**
 * v0.52.1: the call screen OWNS its top inset.
 *
 * Glenn's field report (2026-11-28 21:25 ET, screenshot):
 * on the start-in-call path a Core call still rendered
 * the Speaker/Mute/End capsule centered on the status
 * bar — Speaker's icon cut off at the top edge with the
 * clock over its label, Mute hidden behind the Dynamic
 * Island, End under the battery — and End, the one
 * control that must never be hunted for, was untappable
 * in a call that starts itself on every launch. That is
 * the same symptom v0.50.1 was built to fix; its fix
 * (hide the navigation bar; the capsule as callContent's
 * first element with a fixed .padding(.top, 8), relying
 * on the container's safe area to supply the rest) did
 * NOT hold on the start-in-call fullScreenCover path:
 * the container's inset is never applied to this
 * content there, so the capsule sat at the physical top
 * of the screen.
 *
 * The construction now (all in CallView.swift):
 *  - body wraps the content in a GeometryReader and
 *    reads proxy.safeAreaInsets.top EXPLICITLY; the
 *    first element's clearance is
 *    max(reportedInset, 59) + 8 — the 59pt floor is the
 *    Dynamic Island phones' inset, so even a path that
 *    reports 0 still clears the bar by construction.
 *  - The content ignores the container's top safe area
 *    (.ignoresSafeArea(edges: .top)): the negotiated
 *    inset is neither double-counted on a healthy path
 *    nor silently absent on the broken one.
 *  - callContent takes the clearance and hands it to
 *    BOTH first-slot rows — topControlsRow (in call) and
 *    donePillRow (pre-call) — and each pads its top by
 *    exactly that value. No fixed top padding remains.
 *  - The capsule is still callContent's first element,
 *    and Live Vision swaps only headerSection beneath
 *    it — so the same first slot, and the same
 *    clearance, serves the Live Vision layout too.
 *  - Everything else from v0.50.0/v0.50.1 stands: no
 *    navigation bar or "Call" title, the capsule's
 *    FloatingCapsuleBackground look, End's action
 *    (call.endCall(); dismiss()) unchanged.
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

const content = section(
  "private func callContent",
  "private var headerSection",
);
const header = section("private var headerSection", "private var statusBlock");
const top = section("private func topControlsRow", "private func donePillRow");
const pill = section("private func donePillRow", "private var speakerControl");

test("the inset is read explicitly, floored at 59, and handed to the content", () => {
  assert.ok(
    callView.includes("GeometryReader { proxy in"),
    "body reads the geometry itself — no container negotiation is trusted",
  );
  assert.ok(
    callView.includes("max(proxy.safeAreaInsets.top, 59) + 8"),
    "the clearance is the reported top inset, floored at the Dynamic Island's 59pt, plus 8",
  );
  assert.ok(
    callView.includes("callContent(topClearance: max(proxy.safeAreaInsets.top, 59) + 8)"),
    "the computed clearance is what callContent receives",
  );
});

test("the container's top safe area does not also apply", () => {
  assert.ok(
    callView.includes(".ignoresSafeArea(edges: .top)"),
    "the negotiated top inset is ignored so it can neither double-count nor go missing",
  );
});

test("both first-slot rows pad by the clearance — no fixed top padding survives", () => {
  assert.ok(
    content.includes("topControlsRow(topClearance: topClearance)"),
    "the in-call capsule receives the clearance",
  );
  assert.ok(
    content.includes("donePillRow(topClearance: topClearance)"),
    "the pre-call Done pill receives the same clearance",
  );
  assert.ok(top.includes(".padding(.top, topClearance)"),
    "the capsule's top spacing IS the clearance");
  assert.ok(pill.includes(".padding(.top, topClearance)"),
    "the pill's top spacing IS the clearance");
  assert.ok(
    !callView.includes(".padding(.top, 8)"),
    "the v0.50.1 fixed top padding is gone from the call screen entirely",
  );
});

test("the capsule stays first in every layout — Live Vision included", () => {
  // One first slot in callContent, above the header, in
  // both call states.
  const topAt = content.indexOf("topControlsRow(topClearance:");
  const pillAt = content.indexOf("donePillRow(topClearance:");
  const headerAt = content.indexOf("\n            headerSection");
  assert.ok(topAt >= 0 && pillAt >= 0, "callContent renders both first-slot rows");
  assert.ok(topAt < headerAt && pillAt < headerAt,
    "both rows render BEFORE the header");
  // Live Vision is a headerSection branch — it swaps
  // what sits BENEATH the capsule, never the capsule:
  // the first slot (and its clearance) is the Live
  // Vision layout's top too.
  assert.ok(
    header.includes("call.watchOn || call.screenSharing"),
    "the Live Vision layout lives in headerSection, beneath the first slot",
  );
  // The capsule's look and End's action are unchanged.
  assert.ok(top.includes("FloatingCapsuleBackground()"),
    "the capsule keeps its floating material");
  assert.ok(pill.includes("FloatingCapsuleBackground()"),
    "the pill keeps the same floating material");
  assert.ok(top.includes("{ call.endCall(); dismiss() }"),
    "End still hangs up and dismisses, exactly as before");
});

test("no navigation title returns to the call screen", () => {
  assert.ok(
    callView.includes(".toolbar(.hidden, for: .navigationBar)"),
    "the navigation bar stays hidden",
  );
  assert.ok(
    !callView.includes('.navigationTitle("Call")'),
    "the inline Call title does not exist (the Audio devices sheet keeps its own)",
  );
});
