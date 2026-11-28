/**
 * v0.50.1: the stuck-call recovery pins (roadmap item 33;
 * diagnosed 2026-11-28 from Glenn's screenshot, the repo,
 * and the iMac's voice log).
 *
 * The field failure: a Core call ended on the phone
 * without the core session being finished; the immediate
 * redial hit the core's one-call guard, and the phone
 * showed the refusal as RAW JSON ("Core answered HTTP
 * 400: {"ok":false,...}") with no way out but waiting for
 * the core's idle reaper. The core is unchanged — one
 * call at a time is by design. What is pinned here is
 * the phone side:
 *
 *  - GUSClient errors NEVER surface a raw body: an HTTP
 *    error's description is the body's plain-words
 *    `detail` when it carries one, else one generic
 *    sentence — for every endpoint.
 *  - The already-in-progress refusal is PARSED: ok:false
 *    + active:true + the live sessionId yields
 *    ClientError.alreadyInProgressSessionId.
 *  - CallSession.connect() turns that refusal into
 *    stuckSessionId + the plain-words line; the call
 *    screen offers "End that call and start mine", which
 *    ends the stuck session and retries the start once.
 *  - Prevention: a Core session id is mirrored outside
 *    the main actor (teardownSessionId), and CallSession
 *    .deinit — reached by EVERY way of leaving the call
 *    screen, both cover sites included — fires the same
 *    end POST End sends when a session was never ended.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const client = read("apps/ios/Shared/GUSClient.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");

/** One named section of a Swift file, sliced from its
 * declaration to the next section's declaration. */
function section(src: string, startMarker: string, endMarker: string): string {
  const start = src.indexOf(startMarker);
  assert.ok(start >= 0, `${startMarker} not found`);
  const end = src.indexOf(endMarker, start);
  assert.ok(end > start, `${endMarker} not found after ${startMarker}`);
  return src.slice(start, end);
}

test("client errors: a raw response body never reaches the operator", () => {
  assert.ok(!client.includes("Core answered HTTP"),
    "the raw-body error format is gone");
  assert.ok(!client.includes('return "Core answered'),
    "no error description interpolates a response body");
  assert.ok(client.includes("var bodyDetail: String?"),
    "the client parses the body's plain-words detail");
  assert.ok(client.includes('bodyObject?["detail"] as? String'),
    "the detail comes from the body's detail field");
  assert.ok(
    client.includes('bodyDetail ?? "GUS on your Mac answered with an error — try again."'),
    "a body without a detail falls back to one generic sentence",
  );
});

test("client errors: the already-in-progress refusal yields the live session id", () => {
  assert.ok(client.includes("var alreadyInProgressSessionId: String?"),
    "the refusal has a dedicated parse");
  assert.ok(client.includes('object["ok"] as? Bool == false'),
    "the parse requires the refusal's ok:false");
  assert.ok(client.includes('object["active"] as? Bool == true'),
    "the parse requires a LIVE session (active:true)");
  assert.ok(client.includes('object["sessionId"] as? String'),
    "the parse carries the live session's id");
});

test("call session: a refused start becomes a recoverable stuck call, in plain words", () => {
  assert.ok(callSession.includes("@Published private(set) var stuckSessionId: String?"),
    "the stuck session is published state for the call screen");
  const connect = section(callSession, "private func connect() async", "func endStuckCallAndStart");
  assert.ok(connect.includes("alreadyInProgressSessionId"),
    "connect() recognizes the already-in-progress refusal");
  assert.ok(
    connect.includes('fail("GUS on your Mac thinks a call is still going — it may be the one you just left.")'),
    "the refusal is explained in plain words, not the core's raw answer",
  );
  assert.ok(connect.includes("stuckSessionId = stuck"),
    "the refused start remembers which session the core holds");
});

test("call session: the recovery ends the stuck call and retries the start exactly once", () => {
  const recovery = section(callSession, "func endStuckCallAndStart()", "func syncCorePersonaContext");
  assert.ok(recovery.includes("voiceSessionEnd(sessionId: stuck)"),
    "the recovery posts the end for the stuck session");
  assert.ok(recovery.includes("startCall()"),
    "and then starts this call — one end, one retry");
  assert.ok(recovery.indexOf("voiceSessionEnd(sessionId: stuck)") < recovery.indexOf("startCall()"),
    "the end lands before the retry");
});

test("call screen: the recovery is one labeled button, shown only while a call is stuck", () => {
  assert.ok(callView.includes("call.stuckSessionId != nil"),
    "the button exists only in the stuck state");
  assert.ok(callView.includes("call.endStuckCallAndStart()"),
    "the button runs the recovery");
  assert.ok(
    callView.includes('Label("End that call and start mine", systemImage: "phone.down.fill")'),
    "the button says what it does",
  );
});

test("call session: leaving the screen by any path ends a live Core session", () => {
  // The mirrored id: written where sessionId is written,
  // readable from deinit (not main-actor isolated).
  assert.ok(callSession.includes("private nonisolated(unsafe) var teardownSessionId: String?"),
    "the session id is mirrored outside the main actor for teardown");
  const connect = section(callSession, "private func connect() async", "func endStuckCallAndStart");
  assert.ok(connect.includes("teardownSessionId = id"),
    "a started Core session mirrors its id");
  const endCall = section(callSession, "func endCall()", "private func fail(");
  assert.ok(endCall.includes("teardownSessionId = nil"),
    "a normal hang-up clears the mirror — dismissal never double-ends");

  // The safety net itself: deinit fires the same end POST
  // End sends, only for a session that was never ended.
  const deinit = section(callSession, "deinit {", "func startCall()");
  assert.ok(deinit.includes("teardownSessionId"), "deinit consults the mirrored id");
  assert.ok(deinit.includes("voiceSessionEnd(sessionId: id)"),
    "deinit posts the session end — the orphan never forms");
  assert.ok(deinit.includes("GUSClient.shared.voiceSessionEnd"),
    "the post goes through the shared client, like End's");
});
