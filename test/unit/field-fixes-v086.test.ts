// GUS v0.86.0 — Glenn's 2026-12-11 field feedback:
// pin a task in plain chat, capture flash, Watching
// follows the selected camera, the vision-brain gate,
// the brain-reload failure, Santa's avatar model, and
// transcript clipping. iOS + Mac together.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const modes = read("apps/ios/Shared/VisionModes.swift");
const macModes = read("hosts/mac-app/Sources/GusApp/VisionModes.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");
const manifest = read("apps/ios/Shared/ModelManifest.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const vrm = read("apps/ios/App/VRMFaceView.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");

test("pin in plain chat: per persona, shared chat/call, survives trimming", () => {
  assert.equal(macModes, modes, "VisionModes mirrored byte-for-byte");
  assert.match(modes, /gus\.pin\.persona\./);
  assert.match(modes, /static func pinnedTask\(forPersona/);
  assert.match(modes, /static func pinInstruction/);
  assert.match(modes, /static func getBackInstruction/);
  // Injected at prompt composition on both apps —
  // outside history, so historyLimit cannot drop it.
  assert.match(localBrain, /VisionMode\.pinInstruction\(/);
  assert.match(macPersona, /VisionMode\.pinInstruction\(/);
  // Pin bar + sheet + long-press in iOS chat; bar on Mac.
  assert.match(chatView, /private var pinBar/);
  assert.match(chatView, /private var chatPinSheet/);
  assert.match(chatView, /Label\("Pin this task", systemImage: "pin\.fill"\)/);
  assert.match(macChat, /private var pinBar/);
  // Commands, explicit phrases only.
  for (const phrase of [
    "repin to", "revise the pin to", "change the pinned task to",
    "get back to the main task", "stay on the main task", "pin this:",
  ]) {
    assert.ok(modes.includes(phrase), `command phrase: ${phrase}`);
  }
  assert.match(modes, /enum PinCommand/);
  assert.match(chatView, /handleChatPinCommand/);
  assert.match(callSession, /VisionMode\.pinCommand\(in: text\)/);
  assert.match(macModel, /VisionMode\.pinCommand\(in: text\)/);
  // Incognito pins never persist.
  assert.match(chatView, /guard !task\.isEmpty, !incognito/);
  assert.match(callSession, /if !IncognitoMode\.shared\.isOn \{\s*\n\s*VisionMode\.setPinnedTask/);
});

test("capture flash: border pulse per snapshot, toggle default on", () => {
  assert.match(modes, /gus\.watch\.captureFlash/);
  assert.match(modes, /captureFlashEnabled/);
  assert.match(callSession, /captureFlashSeq \+= 1/);
  assert.match(callView, /captureFlashRing\(cornerRadius: 12\)/);
  assert.match(callView, /captureFlashRing\(cornerRadius: 0\)/);
  assert.match(callView, /accessibilityReduceMotion/);
  assert.match(settings, /Flash border on Watching snapshots/);
  // No dead Mac toggle: the Mac copy says where it lives.
  assert.match(macChat, /no capture-flash toggle/);
});

test("Watching follows the selected camera, front/back/both", () => {
  assert.match(callSession, /gus\.watch\.camera/);
  assert.match(callSession, /watchMode\.slots\.compactMap/);
  assert.match(callSession, /stitchSideBySide/);
  assert.match(callSession, /Watching the \\\(newMode\.label\) now/);
  assert.doesNotMatch(callSession, /if watchMode == \.both \{ watchMode = \.back \}\n\s*watchOn = true/);
});

test("vision-brain gate: one-tap offer, borrow restores, download inline", () => {
  assert.match(callSession, /struct VisionBrainOffer/);
  assert.match(callSession, /func acceptVisionBrainOffer\(keep: Bool\)/);
  assert.match(callSession, /func declineVisionBrainOffer/);
  assert.match(callSession, /temporaryVisionOverride = true/);
  assert.match(callSession, /restoreVisionBorrow\(\)/);
  assert.match(callSession, /ModelLibrary\.shared\.download\(GUSModelManifest\.brainVision\)/);
  assert.match(manifest, /static var temporaryVisionOverride/);
  assert.match(callView, /This brain can't see/);
  assert.match(callView, /Switch to Vision for this call/);
  assert.match(callView, /Keep Vision for this persona/);
  // Analyze Photo shares the gate; no Core dead-end.
  assert.doesNotMatch(callSession, /switch to Core to ask about pictures/);
  assert.match(callSession, /describePhotoLocally/);
});

test("brain reload: queued turn, retries, heard words kept", () => {
  assert.match(callSession, /reloadLocalBrainWithRetry/);
  assert.match(callSession, /for attempt in 0\.\.<4/);
  // Vision engine released before the reload.
  assert.match(callSession, /engine = nil/);
  // The old repeat-yourself line is gone as a first failure.
  assert.doesNotMatch(callSession, /couldn't reload to answer — say it once more/);
  assert.match(callSession, /Your words are kept here/);
});

test("Santa avatar: model from the persona, stage cache-busted", () => {
  assert.match(localBrain, /var avatarModelFile: String/);
  assert.match(localBrain, /assignedVoiceID\.hasPrefix\("am_"\)/);
  assert.match(callView, /activeStarter\?\.avatarModelFile/);
  assert.doesNotMatch(callView, /first\(\s*\n?\s*where: \{ \$0\.face\.imageName/);
  assert.match(vrm, /Cache-Control": "no-store"/);
  assert.match(vrm, /index\.html\?model=/);
  // Every stock persona's voice maps to its model pair.
  const starters = [...localBrain.matchAll(
    /id: "([^"]+)",\s*\n\s*name: "[^"]+",[\s\S]*?voiceID: "([ab][mf]_[a-z]+)"/g)];
  assert.ok(starters.length >= 9, `stock personas found: ${starters.length}`);
  for (const [, id, voice] of starters) {
    const male = voice.startsWith("am_") || voice.startsWith("bm_");
    if (id === "santa") assert.equal(voice, "am_santa");
    assert.ok(male || voice.startsWith("af_") || voice.startsWith("bf_"),
      `${id} voice ${voice} maps to a model`);
  }
});

test("transcript top line no longer clipped", () => {
  assert.match(callView, /\.padding\(\.vertical, 8\)/);
});
