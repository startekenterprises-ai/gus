/**
 * v0.91.5: Spoken hang-up — "hang up" / "goodbye Gus"
 * ends a GUS call politely (brief goodbye, then the End
 * Call button's own ending), exact-match only so the TV
 * in the room can't end a call, and no bare "bye".
 * Core voice channel + iOS on-device mirror, lists kept
 * identical by this pin.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const phrasesTs = read("packages/channels/voice/src/phrases.ts");
const hangUpSwift = read("apps/ios/Shared/SpokenHangUp.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const voiceChannel = read("packages/channels/voice/src/voice-channel.ts");
const session = read("packages/channels/voice/src/session.ts");
const help = read("packages/panel/src/help.ts");

function quotedList(src: string, from: string, to: string): string[] {
  const start = src.indexOf(from) + from.length;
  const slice = src.slice(start, src.indexOf(to, start));
  return [...slice.matchAll(/"([a-z ]+)"/g)].map((m) => m[1]);
}

test("core and iOS phrase lists are identical, no bare bye", () => {
  const core = quotedList(phrasesTs, "END_CALL_PHRASES = [", "] as const");
  const ios = quotedList(hangUpSwift, "static let phrases: [String] = [", "]");
  assert.deepEqual(ios, core);
  assert.ok(core.includes("hang up") && core.includes("goodbye gus"));
  assert.ok(!core.includes("bye") && !core.includes("goodbye"),
    "bare farewells are room sound, never a hang-up");
});

test("core: end-call is its own speech act, goodbye then spoken-request ending", () => {
  assert.match(phrasesTs, /\| \{ kind: "end-call" \}/);
  assert.match(voiceChannel, /kind: "ended"/);
  assert.match(voiceChannel, /replyText: "Goodbye\."/);
  assert.match(voiceChannel, /ended by spoken request/);
  assert.match(session, /\| "spoken-request"/);
  assert.match(session, /armPendingEnd\(/);
  // The goodbye is fetched before the session finishes.
  assert.match(session, /session\.pendingEnd && !session\.segments\.some/);
});

test("iOS: local goodbye ends through endCall; dog session needs Gus named", () => {
  assert.match(callSession, /SpokenHangUp\.isHangUp\(text\)/);
  assert.match(callSession, /speakCannedLocalTurn\(transcript: text, canned: "Goodbye\."\)/);
  assert.match(callSession, /endAfterGoodbyeTurnID = localTurnCounter/);
  assert.match(callSession, /if self\.endAfterGoodbyeTurnID == turnID \{\s*\n\s*self\.endAfterGoodbyeTurnID = nil\s*\n\s*self\.endCall\(\)/);
  // Unattended dog session: bare hang-up is room sound.
  assert.match(callSession, /dogSessionActive, SpokenHangUp\.isHangUp\(text\),\s*\n\s*!SpokenHangUp\.isAddressedHangUp\(text\) \{\s*\n\s*noteDogHeard\(text\)/);
  // endCall delivers the dog report on every path.
  assert.match(callSession, /func endCall\(\) \{\s*\n\s*guard phase == \.live \|\| phase == \.connecting else \{ return \}[\s\S]{0,200}finishDogSession\(\)/);
});

test("help documents the phrases and the bare-bye exclusion", () => {
  assert.match(help, /goodbye Gus/);
  assert.match(help, /bare .*bye.* never ends a call/);
  assert.match(help, /Dog Companion session only the Gus-named farewells count/);
});
