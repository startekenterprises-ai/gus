/**
 * v0.91.3: mid-call voice switching.
 *
 * Change the voice while talking to a persona, without
 * ending the call, and test it by actually talking.
 * iPhone: a Voice button in the always-visible top
 * capsule opens the on-device Kokoro catalog grouped
 * by source, current marked; picking persists as the
 * persona's voice (gus.voice.persona.<id>) or the
 * default, moves the live pick synthesis reads, and
 * remakes the synthesize-ahead lineup so no queued
 * sentence speaks in the old voice — while the
 * sentence already speaking finishes cleanly. Mac:
 * a Voice button beside Mute in the call strip opens
 * the speaking engine's voices grouped by source
 * (system / Kokoro on this Mac / external endpoint);
 * a Kokoro pick persists per persona and applies to
 * voice.json for the next synthesized segment, a
 * system pick persists in gus.localTtsVoiceId and is
 * read at the next utterance. Both: no call drop, no
 * persona/session reset, mic/Watching/camera
 * untouched, a spoken "How's this one?" in the new
 * voice when the call is idle (never over an answer,
 * never to the dog), and the switch noted in words.
 *
 * Swift is text-pinned (the local suite does not
 * compile Swift; the app build/archive is that gate).
 * The test-speech route's confirmation line is
 * behavior-tested in voice-test-and-scan.test.ts.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const callSession = read("apps/ios/Shared/CallSession.swift");
const speechEngine = read("apps/ios/Shared/SpeechEngine.swift");
const kokoro = read("apps/ios/Shared/KokoroTTS.swift");
const callView = read("apps/ios/App/CallView.swift");
const macDesktop = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const panelClient = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");
const controlPlane = read("packages/control-plane/src/main.ts");

/** The body of one Swift func, from its signature to
 * the next func at the same indent — for asserting
 * what a switch path does NOT do. */
function funcBody(src: string, signature: string): string {
  const start = src.indexOf(signature);
  assert.ok(start >= 0, `missing ${signature}`);
  const rest = src.slice(start + signature.length);
  const next = rest.search(/\n    (private |func |var |@Published)/);
  return next >= 0 ? rest.slice(0, next) : rest;
}

test("iPhone: Voice button in the top capsule opens the catalog grouped by source, current marked", () => {
  // Always in view, never in the collapsible bar: the
  // button sits in topControlsRow between Mute and End.
  const topRow = callView.slice(
    callView.indexOf("private func topControlsRow"),
    callView.indexOf("private func donePillRow"),
  );
  assert.match(topRow, /title: "Voice"/);
  assert.match(topRow, /showVoiceSwitcher = true/);
  assert.ok(
    topRow.indexOf('"Voice"') < topRow.indexOf('"End"'),
    "Voice sits before End in the capsule",
  );
  const bar = callView.slice(
    callView.indexOf("private var controlBar: some View"),
    callView.indexOf("private var visionModeRow"),
  );
  assert.doesNotMatch(bar, /showVoiceSwitcher/, "not buried in the collapsible bar");
  // The sheet: one source group, every catalog voice,
  // current checkmarked via the shared row, badged.
  assert.match(callView, /\.sheet\(isPresented: \$showVoiceSwitcher\)/);
  assert.match(callView, /Text\("On-device Kokoro · this iPhone"\)/);
  assert.match(callView, /ForEach\(KokoroVoice\.all\)/);
  assert.match(callView, /selected: current\.id == voice\.id/);
  assert.match(callView, /call\.switchVoice\(to: voice\)/);
  assert.match(callView, /"your pick" : "shipped voice"/);
  assert.match(callView, /"default voice"/);
});

test("iPhone: switch persists as the persona's voice (existing store), live pick moves, note lands", () => {
  const body = funcBody(callSession, "func switchVoice(to voice: KokoroVoice)");
  assert.match(body, /PersonaVoiceAssignment\.setVoiceID\(\s*voice\.id, forPersona: persona\.id\)/);
  assert.match(body, /KokoroVoice\.selected = voice/);
  assert.match(body, /currentVoiceID = voice\.id/);
  assert.match(kokoro, /"gus\.voice\.persona\./);
  assert.match(kokoro, /"gus\.voice\.kokoroVoice"/);
  // Transcript + chat note, incognito-gated; status words.
  assert.match(body, /voiceSwitchNote = note/);
  assert.match(body, /appendPhotoEntry\(imageData: nil, note: note\)/);
  assert.match(body, /IncognitoMode\.shared\.isOn/);
  assert.match(body, /ChatHistoryStore\.shared\.appendLocal\(/);
  assert.match(callView, /call\.voiceSwitchNote/);
});

test("iPhone: no teardown in the switch path; lineup remade, current utterance untouched", () => {
  const body = funcBody(callSession, "func switchVoice(to voice: KokoroVoice)");
  for (const banned of [
    "endCall", "stopWatch", "setMuted", "stopHearing",
    "interruptLocalAnswer", "cutSpeech", "localBrain = nil",
    "phase = .", "dogTimerTask", "finishDogSession",
  ]) {
    assert.ok(!body.includes(banned), `switch path must not call ${banned}`);
  }
  // Stale-voice samples discarded, same sentences re-lined.
  assert.match(body, /speaker\.discardPreparedSpeech\(\)/);
  assert.match(body, /for entry in preparedLineup where !entry\.blocked \{\s*speaker\.prepare\(entry\.text\)/);
  // The engine discard touches neither generation,
  // pending finish, in-flight synthesis, nor player.
  const discard = funcBody(speechEngine, "func discardPreparedSpeech() {");
  assert.match(discard, /preparedLineup = \[\]/);
  assert.match(discard, /entry\.task\.cancel\(\)/);
  for (const banned of ["generation +=", "pendingFinish =", "synthTask?.", "player."]) {
    assert.ok(!discard.includes(banned), `discard must not touch ${banned}`);
  }
  assert.match(speechEngine, /func discardPreparedSpeech\(\)\n/);
});

test("iPhone: spoken confirmation only when idle on-device, never to the dog", () => {
  const body = funcBody(callSession, "func switchVoice(to voice: KokoroVoice)");
  assert.match(body, /speakCannedLocalTurn\(\s*transcript: nil, canned: "How's this one\?"\)/);
  assert.match(body, /transport == \.local, !dogSessionActive/);
  assert.match(body, /corePhase == "listening", !gusSpeaking/);
  assert.match(body, /localGenerationDone, localSentenceQueue\.isEmpty/);
});

test("Mac: Voice button beside Mute in the call strip; sheet groups by the speaking engine's source", () => {
  const strip = macChat.slice(
    macChat.indexOf("private var callStatusStrip"),
    macChat.indexOf("// MARK: Call stage"),
  );
  assert.match(strip, /Label\("Voice: \\\(model\.callVoiceDisplayName\)"/);
  assert.match(strip, /showVoiceSwitcher = true/);
  assert.ok(
    strip.indexOf("showVoiceSwitcher = true") < strip.indexOf("muteButton"),
    "Voice sits beside Mute in the strip",
  );
  const bar = macChat.slice(
    macChat.indexOf("private var callControlBar: some View"),
    macChat.indexOf("private var pinBar"),
  );
  assert.doesNotMatch(bar, /showVoiceSwitcher/, "not buried in the collapsible bar");
  assert.match(macChat, /\.sheet\(isPresented: \$showVoiceSwitcher\)/);
  assert.match(macChat, /"System voices — this Mac"/);
  assert.match(macChat, /"On-device Kokoro · this Mac"/);
  assert.match(macChat, /"Kokoro · external speech endpoint"/);
  assert.match(macChat, /Now: \\\(model\.callVoiceDisplayName\)/);
  // Current marked in both lists.
  assert.match(macChat, /if voice\.id == currentID \{/);
  assert.match(macChat, /if id == model\.localTtsVoiceId \{/);
  assert.match(macChat, /ForEach\(MacKokoroVoices\.all\)/);
  assert.match(macChat, /DesktopModel\.pickerVoices\(/);
});

test("Mac: Kokoro pick persists per persona and applies live; system pick persists in its store", () => {
  const kokoroSwitch = funcBody(
    macDesktop, "func switchCallVoice(kokoroVoiceID voiceID: String)");
  assert.match(kokoroSwitch, /setPersonaVoice\(voiceID, for: persona,/);
  assert.match(kokoroSwitch, /setTtsVoice\(voiceID, noticeOverride: note\)/);
  assert.match(macPersona, /"gus\.voice\.persona\./);
  const systemSwitch = funcBody(
    macDesktop, "func switchCallVoice(systemVoiceID voiceID: String)");
  assert.match(systemSwitch, /setLocalTtsVoice\(voiceID\)/);
  assert.match(macDesktop, /"gus\.localTtsVoiceId"/);
  // The switch notice survives the settings save reply.
  assert.match(macDesktop, /self\.notice = noticeOverride \?\? r\.detail/);
});

test("Mac: no teardown in either switch path; confirmation idle-only, never to the dog", () => {
  for (const sig of [
    "func switchCallVoice(kokoroVoiceID voiceID: String)",
    "func switchCallVoice(systemVoiceID voiceID: String)",
    "private func speakVoiceSwitchConfirmation(",
  ]) {
    const body = funcBody(macDesktop, sig);
    for (const banned of [
      "teardownVoice", "endVoiceCall", "toggleVoiceMute",
      "cutVoicePlayback", "stopVoiceCapture", "voiceSessionId = nil",
    ]) {
      assert.ok(!body.includes(banned), `${sig} must not call ${banned}`);
    }
  }
  const confirm = funcBody(
    macDesktop, "private func speakVoiceSwitchConfirmation(");
  assert.match(confirm, /let line = "How's this one\?"/);
  assert.match(confirm, /voicePhase == "listening"/);
  assert.match(confirm, /voiceSpeakQueue\.isEmpty/);
  assert.match(confirm, /voicePlayQueue\.isEmpty/);
  assert.match(confirm, /activePersona\?\.id != DogCompanion\.personaID/);
  // Built-in: the call's speech queue. Kokoro: test-speech
  // in the new voice, played through the call queue.
  assert.match(confirm, /voiceSpeakQueue\.append\(line\)/);
  assert.match(confirm, /text: line/);
  assert.match(confirm, /voicePlayQueue\.append\(data\)/);
  assert.match(panelClient, /text: String\? = nil/);
  // The backend bounds the caller-supplied line.
  assert.match(controlPlane, /\(text \?\? ""\)\.trim\(\)\.slice\(0, 120\)/);
});

test("help registry explains mid-call switching on both platforms", () => {
  const voice = HELP_ENTRIES.find((e) => e.id === "voice-call");
  assert.ok(voice);
  assert.match(voice.body, /v0\.91\.3 lets you change the voice mid-call/);
  assert.match(voice.body, /How's this one\?/);
  assert.match(voice.body, /Dog Companion is the one quiet exception/);
  const personas = HELP_ENTRIES.find((e) => e.id === "personas");
  assert.ok(personas);
  assert.match(personas.body, /changed during a call with that persona/);
});
